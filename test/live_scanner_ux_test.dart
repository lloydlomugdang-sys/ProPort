import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/screens/files/live_document_scanner_screen.dart';
import 'package:proport_app/services/document_picker.dart';
import 'package:proport_app/services/scanner/classical_cv_engine.dart';
import 'package:proport_app/services/scanner/frame_quality.dart';
import 'package:proport_app/services/scanner/live_scan_controller.dart';
import 'package:proport_app/services/scanner/live_scan_geometry.dart';

import 'helpers/fake_scanner_camera.dart';
import 'helpers/scanner_fixture.dart';

const _page = DocumentDetection(
  corners: DocumentCorners(
    topLeft: Offset(.1, .1),
    topRight: Offset(.9, .1),
    bottomRight: Offset(.9, .9),
    bottomLeft: Offset(.1, .9),
  ),
  confidence: .9,
  edgeSupport: .9,
  weakestSideSupport: .9,
  areaFraction: .64,
  ambiguous: false,
);

final _gone = DocumentDetection(
  corners: DocumentCorners.fullImage(),
  confidence: 0,
  edgeSupport: 0,
  weakestSideSupport: 0,
  areaFraction: 0,
  ambiguous: true,
);

const _good = FrameQuality(brightness: 180, sharpness: 5);

/// Drives the screen with a fake camera, fake detector and fake clock.
class _Rig {
  _Rig(this.temp);
  final Directory temp;
  var now = 0;
  DocumentDetection detection = _page;
  FrameQuality quality = _good;
  late final LiveScanController live = LiveScanController(
    clock: () => now,
    detector: (_) async => detection,
    quality: (_) => quality,
  );
  late final FakeScannerCamera camera;
  int reviews = 0;
  int accepted = 0;
  List<String>? result;
  bool closed = false;
  late Uint8List photoBytes;

  Future<String> _newFile(String name) async {
    final file = File('${temp.path}/$name');
    await file.writeAsBytes(photoBytes);
    return file.path;
  }

  Future<void> open(
    WidgetTester tester, {
    int maxPages = 3,
    bool torch = false,
    bool auto = true,
  }) async {
    var shots = 0;
    await tester.runAsync(() async {
      photoBytes = scannerBytes(scannerPhoto(width: 320, height: 240));
      // Review "writes" its JPEG; made up front so taps stay synchronous.
      for (var i = 0; i < 5; i++) {
        await _newFile('page_$i.jpg');
      }
    });
    camera = FakeScannerCamera(
      torchSupported: torch,
      onCapture: () => _newFile('shot_${shots++}.jpg'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<List<String>>(
                MaterialPageRoute(
                  builder: (_) => LiveDocumentScannerScreen(
                    cameraFactory: () => camera,
                    liveController: live,
                    maxPages: maxPages,
                    initialAutoCapture: auto,
                    reviewBuilder: (path, corners) {
                      reviews++;
                      return Builder(
                        builder: (reviewContext) => Scaffold(
                          body: TextButton(
                            onPressed: () => Navigator.of(
                              reviewContext,
                            ).pop('${temp.path}/page_${accepted++}.jpg'),
                            child: const Text('Use Scan'),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
              closed = true;
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  /// One live frame, then [step] of fake time.
  Future<void> frame(
    WidgetTester tester, {
    Duration step = const Duration(milliseconds: 250),
  }) async {
    await live.process(
      GrayscaleFrame(Uint8List(10000), 100, 100),
      const ScanPreviewGeometry(frameSize: Size(480, 640)),
    );
    now += 350;
    await tester.pump(step);
  }

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await frame(tester);
    }
  }
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 200 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
    }
  });
  expect(condition(), isTrue);
  // Let route transitions finish so taps land.
  await tester.pump(const Duration(milliseconds: 400));
}

String _hint(WidgetTester tester) {
  final texts = tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(const Key('live-scan-hint')),
          matching: find.byType(Text),
        ),
      )
      .map((t) => t.data)
      .toList();
  return texts.single!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('gradport_scan_ux_');
  });
  tearDown(() async {
    try {
      await temp.delete(recursive: true);
    } on FileSystemException {
      // Windows refuses to delete a file that is still open (a captured page
      // can be held by the image cache). It is only a temp folder.
    }
  });

  testWidgets('hint pill explains each state', (tester) async {
    final rig = _Rig(temp);
    await rig.open(tester, auto: false);
    expect(_hint(tester), 'Point at a document');

    rig.detection = _gone;
    rig.quality = const FrameQuality(brightness: 10, sharpness: 5);
    await rig.frames(tester, 3);
    expect(_hint(tester), 'Too dark · Add light or turn on flash');

    rig.quality = _good;
    rig.detection = _page;
    await rig.frame(tester);
    expect(_hint(tester), 'Hold steady…');

    rig.live.reset();
    await tester.pump();
    rig.quality = const FrameQuality(brightness: 180, sharpness: .05);
    // Blur needs a found page for 3 frames; stability needs 3 as well, so
    // jitter the page to keep it from turning green.
    for (var i = 0; i < 3; i++) {
      rig.detection = i.isEven ? _page : _shifted(.05);
      await rig.frame(tester);
    }
    expect(_hint(tester), 'Blurry · Hold the phone still');

    rig.quality = _good;
    rig.detection = _page;
    rig.live.reset();
    await tester.pump();
    await rig.frames(tester, 3);
    expect(_hint(tester), 'Ready · Tap to capture');
    await rig.frames(tester, 6);
    expect(rig.camera.captures, 0, reason: 'Manual mode never auto-captures');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'auto-capture fires after a steady second, once per page, and Done returns pages in order',
    (tester) async {
      final rig = _Rig(temp);
      await rig.open(tester);
      await rig.frames(tester, 3);
      expect(_hint(tester), 'Ready · capturing…');
      expect(rig.camera.captures, 0);
      await rig.frames(tester, 5); // just over 1 s of steady outline
      await _until(tester, () => rig.reviews == 1);
      expect(rig.camera.captures, 1);

      await tester.tap(find.text('Use Scan'));
      await _until(tester, () => rig.camera.starts == 2);
      expect(find.text('Done (1)'), findsOneWidget);
      expect(find.byKey(const Key('live-scan-pages')), findsOneWidget);

      // The same page is still under the camera: it must not be shot again.
      await rig.frames(tester, 8);
      expect(rig.camera.captures, 1);
      expect(_hint(tester), 'Turn to the next page, or tap to capture');

      // The page is taken away, then the next one is laid down.
      rig.detection = _gone;
      await rig.frame(tester);
      rig.detection = _page;
      await rig.frames(tester, 9);
      await _until(tester, () => rig.reviews == 2);
      expect(rig.camera.captures, 2);
      await tester.tap(find.text('Use Scan'));
      await _until(tester, () => rig.camera.starts == 3);

      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live-scan-done')));
      await _until(tester, () => rig.closed);
      expect(rig.result, [
        '${temp.path}/page_0.jpg',
        '${temp.path}/page_1.jpg',
      ]);
    },
  );

  testWidgets('a page moved far away counts as a new page', (tester) async {
    final rig = _Rig(temp);
    await rig.open(tester);
    await rig.frames(tester, 9);
    await _until(tester, () => rig.reviews == 1);
    await tester.tap(find.text('Use Scan'));
    await _until(tester, () => rig.camera.starts == 2);
    rig.detection = _shifted(.3);
    await rig.frames(tester, 9);
    await _until(tester, () => rig.reviews == 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reaching the page limit returns at once', (tester) async {
    final rig = _Rig(temp);
    await rig.open(tester, maxPages: 1);
    expect(find.byKey(const Key('live-scan-done')), findsNothing);
    await tester.tap(find.byKey(const Key('live-scan-shutter')));
    await _until(tester, () => rig.reviews == 1);
    await tester.tap(find.text('Use Scan'));
    await _until(tester, () => rig.closed);
    expect(rig.result, ['${temp.path}/page_0.jpg']);
  });

  testWidgets('closing with scanned pages asks before discarding', (
    tester,
  ) async {
    final rig = _Rig(temp);
    await rig.open(tester, auto: false);
    await tester.tap(find.byKey(const Key('live-scan-shutter')));
    await _until(tester, () => rig.reviews == 1);
    await tester.tap(find.text('Use Scan'));
    await _until(tester, () => rig.camera.starts == 2);

    await tester.tap(find.byKey(const Key('live-scan-close')));
    await tester.pumpAndSettle();
    expect(find.text('Discard 1 scanned page?'), findsOneWidget);
    await tester.tap(find.text('Keep scanning'));
    await tester.pumpAndSettle();
    expect(rig.closed, isFalse);
    expect(find.text('Done (1)'), findsOneWidget);

    // System back asks too.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard 1 scanned page?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await _until(tester, () => rig.closed);
    expect(rig.result, isNull);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await File('${temp.path}/page_0.jpg').exists(), isFalse);
    });
  });

  testWidgets('closing with no pages leaves without asking', (tester) async {
    final rig = _Rig(temp);
    await rig.open(tester);
    await tester.tap(find.byKey(const Key('live-scan-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live-scan-discard-dialog')), findsNothing);
    expect(rig.closed, isTrue);
    expect(rig.result, isNull);
  });

  testWidgets(
    'flash turns on, survives the camera restart, and hides when missing',
    (tester) async {
      final rig = _Rig(temp);
      await rig.open(tester, torch: true, auto: false);
      await tester.tap(find.byKey(const Key('live-scan-torch')));
      await tester.pump();
      expect(rig.camera.torchCalls, [true]);
      expect(find.byTooltip('Turn off flash'), findsOneWidget);
      await tester.tap(find.byKey(const Key('live-scan-shutter')));
      await _until(tester, () => rig.reviews == 1);
      await tester.tap(find.text('Use Scan'));
      await _until(tester, () => rig.camera.starts == 2);
      expect(rig.camera.torchCalls, [true, true]);
      await tester.pumpWidget(const SizedBox());

      final none = _Rig(temp);
      await none.open(tester, torch: false);
      await tester.tap(find.byKey(const Key('live-scan-torch')));
      await tester.pump();
      expect(
        find.text('Flash is not available on this phone.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('live-scan-torch')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Auto/Manual switch stops a running countdown', (tester) async {
    final rig = _Rig(temp);
    await rig.open(tester);
    await rig.frames(tester, 4);
    await tester.tap(find.byKey(const Key('live-scan-auto')));
    await tester.pump();
    expect(find.text('Manual'), findsOneWidget);
    await rig.frames(tester, 6);
    expect(rig.camera.captures, 0);
    await tester.pumpWidget(const SizedBox());
  });

  test('picker returns every scanned page in order', () async {
    final dir = await Directory.systemTemp.createTemp('gradport_pages_');
    final a = await File('${dir.path}/a.jpg').writeAsBytes([1, 2]);
    final b = await File('${dir.path}/b.jpg').writeAsBytes([3, 4, 5]);
    int? asked;
    final picker = DeviceDocumentPicker(
      livePagesRunner: (maxPages) async {
        asked = maxPages;
        return [a.path, b.path];
      },
    );
    final pages = await picker.pickScanPages(maxPages: 4);
    expect(asked, 4);
    expect(pages!.map((p) => p.path), [a.path, b.path]);
    expect(pages.map((p) => p.sizeBytes), [2, 3]);
    expect(pages.first.name, isNot(pages.last.name));
    expect(
      await DeviceDocumentPicker(
        livePagesRunner: (_) async => null,
      ).pickScanPages(),
      isNull,
    );
    await dir.delete(recursive: true);
  });
}

DocumentDetection _shifted(double dx) => DocumentDetection(
  corners: DocumentCorners(
    topLeft: Offset(.1 + dx, .1),
    topRight: Offset(.6 + dx, .1),
    bottomRight: Offset(.6 + dx, .9),
    bottomLeft: Offset(.1 + dx, .9),
  ),
  confidence: .9,
  edgeSupport: .9,
  weakestSideSupport: .9,
  areaFraction: .4,
  ambiguous: false,
);
