import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/screens/portfolio/widgets/step_indicator.dart';
import 'package:proport_app/screens/profile/widgets/photo_viewer.dart';
import 'package:proport_app/widgets/count_up_text.dart';
import 'package:proport_app/widgets/grad_loader.dart';
import 'package:proport_app/widgets/motion.dart';
import 'package:proport_app/widgets/navy_header_page.dart';
import 'package:proport_app/widgets/success_mark.dart';
import 'package:proport_app/widgets/tab_reselect.dart';

// A 1x1 transparent PNG.
final _png = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69,
  78, 68, 174, 66, 96, 130,
]);

Future<void> _backGesture(
  WidgetTester tester,
  String method, [
  double progress = 0,
]) async {
  final args =
      method == 'startBackGesture' || method == 'updateBackGestureProgress'
      ? <String, Object?>{
          'touchOffset': <double>[4, 300],
          'progress': progress,
          'swipeEdge': 0,
        }
      : null;
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
    (_) {},
  );
}

class _Home extends StatelessWidget {
  const _Home({required this.open});

  final Route<void> Function(BuildContext card) open;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Builder(
          builder: (card) => SizedBox(
            width: 120,
            height: 80,
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(open(card)),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('a card grows into its page and shrinks back', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Home(
          open: (card) => AppRoute.grow<void>(
            from: card,
            const Scaffold(body: Text('Folder page')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Mid-grow the page sits in a box between the card and the screen.
    final box = tester.getRect(find.byType(ClipRRect).last);
    expect(box.width, greaterThan(120));
    expect(box.width, lessThan(800));
    await tester.pumpAndSettle();
    expect(find.text('Folder page'), findsOneWidget);

    Navigator.of(tester.element(find.text('Folder page'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Folder page'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('the next step slides in from the right and fills its bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Home(
          open: (_) => AppRoute.step<void>(
            const Scaffold(
              body: Column(
                children: [
                  StepIndicatorLight(currentStep: 2),
                  Text('Step two'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midX = tester.getTopLeft(find.text('Step two')).dx;
    await tester.pumpAndSettle();
    final endX = tester.getTopLeft(find.text('Step two')).dx;
    expect(midX, greaterThan(endX));
    // The step just reached ends fully filled.
    final fill = tester.widget<FractionallySizedBox>(
      find.byType(FractionallySizedBox),
    );
    expect(fill.widthFactor, 1);
  });

  testWidgets('swiping back shrinks the page, then goes back on release', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Home(
          open: (_) =>
              AppRoute.fade<void>(const Scaffold(body: Text('Second page'))),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await _backGesture(tester, 'startBackGesture');
    await _backGesture(tester, 'updateBackGestureProgress', 0.5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // The page is smaller and the page behind it is drawn.
    final scale = tester
        .widgetList<Transform>(
          find.ancestor(
            of: find.text('Second page'),
            matching: find.byType(Transform),
          ),
        )
        .map((t) => t.transform.storage[0])
        .reduce((a, b) => a < b ? a : b);
    expect(scale, lessThan(1));
    expect(find.text('Open', skipOffstage: false), findsOneWidget);

    await _backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('Second page'), findsNothing);
  });

  testWidgets('swiping back does nothing special on a page that blocks back', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Home(
          open: (_) => AppRoute.fade<void>(
            const PopScope(
              canPop: false,
              child: Scaffold(body: Text('Unsaved form')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await _backGesture(tester, 'startBackGesture');
    await _backGesture(tester, 'updateBackGestureProgress', 0.5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final transforms = tester.widgetList<Transform>(
      find.ancestor(
        of: find.text('Unsaved form'),
        matching: find.byType(Transform),
      ),
    );
    for (final t in transforms) {
      expect(t.transform.storage[0], closeTo(1, 0.0001));
    }
    await _backGesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('Unsaved form'), findsOneWidget);
  });

  testWidgets('photo viewer springs back after a short drag', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showProfilePhoto(context, _png),
            child: const Text('View'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    final photo = find.byType(AspectRatio);
    final start = tester.getCenter(photo);

    final gesture = await tester.startGesture(start);
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
    }
    expect(tester.getCenter(photo).dy, greaterThan(start.dy + 40));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(photo).dy, closeTo(start.dy, 0.5));
    expect(photo, findsOneWidget);

    // A fast flick closes it.
    await tester.flingFrom(start, const Offset(0, 200), 2000);
    await tester.pumpAndSettle();
    expect(find.byType(AspectRatio), findsNothing);
  });

  testWidgets('tapping the open tab again scrolls its page to the top', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NavyHeaderPage(
          title: 'Files',
          tabIndex: 1,
          child: Column(
            children: [
              for (var i = 0; i < 40; i++)
                SizedBox(height: 60, child: Text('Row $i')),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.text('Row 3'), const Offset(0, -900));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.pixels, greaterThan(500));

    TabReselect.fire(2); // Another tab: stays where it is.
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(500));

    TabReselect.fire(1);
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, 0);
  });

  testWidgets('counts slide to the new number', (tester) async {
    Widget count(int value) =>
        MaterialApp(home: Center(child: CountUpText(value)));
    await tester.pumpWidget(count(4));
    expect(find.text('4'), findsOneWidget);

    await tester.pumpWidget(count(10));
    await tester.pump(const Duration(milliseconds: 40));
    final mid = int.parse(tester.widget<Text>(find.byType(Text)).data!);
    expect(mid, inInclusiveRange(4, 10));
    await tester.pumpAndSettle();
    expect(find.text('10'), findsOneWidget);
  });

  testWidgets('success mark plays once and the loader rests with reduced '
      'motion', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: SuccessMark())),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Done'), findsOneWidget);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(home: Center(child: GradLoader())),
      ),
    );
    // Nothing loops with reduced motion, so the tree settles.
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
  });
}
