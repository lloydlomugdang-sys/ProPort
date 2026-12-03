import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/material.dart';

import '../../constants/app_colors.dart';
import '../../services/scanner/classical_cv_engine.dart';
import '../../services/scanner/live_scan_controller.dart';
import '../../services/scanner/live_scan_geometry.dart';
import '../../services/scanner/scanner_camera.dart';
import 'document_scan_review_screen.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/motion.dart';

typedef ScanReviewBuilder =
    Widget Function(String path, DocumentCorners corners);

/// In-app camera scanner. Pops the accepted page paths in scan order, or null
/// when cancelled. With [maxPages] above 1 the camera reopens after each
/// accepted page until the student taps Done or the limit is reached.
class LiveDocumentScannerScreen extends StatefulWidget {
  const LiveDocumentScannerScreen({
    super.key,
    this.cameraFactory,
    this.liveController,
    this.reviewBuilder,
    this.maxPages = 1,
    this.initialAutoCapture = true,
  }) : assert(maxPages >= 1);
  final ScannerCamera Function()? cameraFactory;
  final LiveScanController? liveController;
  final ScanReviewBuilder? reviewBuilder;
  final int maxPages;
  final bool initialAutoCapture;

  /// How long the outline must stay green before auto-capture fires.
  static const autoCaptureHold = Duration(milliseconds: 1000);

  /// How far (normalized) the outline must move from the last captured page
  /// before auto-capture treats it as a new page.
  static const newPageDistance = .15;

  @override
  State<LiveDocumentScannerScreen> createState() =>
      _LiveDocumentScannerScreenState();
}

class _LiveDocumentScannerScreenState extends State<LiveDocumentScannerScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final LiveScanController _live;
  late final AnimationController _autoRing;
  final List<String> _pages = [];
  late bool _auto = widget.initialAutoCapture;
  // Auto-capture fires once per page: after a capture it waits until the
  // outline is lost or moves to a clearly different place.
  bool _autoArmed = true;
  bool _hadCorners = false;
  DocumentCorners? _lastCapturedCorners;
  bool _torchOn = false;
  bool _torchAvailable = true;
  ScannerCamera? _camera;
  // All native operations (including close during init/capture) are serialized.
  Future<void> _operations = Future<void>.value();
  bool _active = true;
  bool _capturing = false;
  bool _reviewing = false;
  bool _leaving = false;
  bool _ready = false;
  int _epoch = 0;
  Object? _orientation;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _live = widget.liveController ?? LiveScanController();
    _live.addListener(_liveChanged);
    _autoRing = AnimationController(
      vsync: this,
      duration: LiveDocumentScannerScreen.autoCaptureHold,
    )..addStatusListener(_autoRingStatus);
    _enqueue(_start);
  }

  bool get _multiPage => widget.maxPages > 1;

  bool get _autoCanFire =>
      _auto &&
      _autoArmed &&
      _ready &&
      !_capturing &&
      _wantsCamera &&
      _live.stable &&
      _camera?.guidance == null &&
      _pages.length < widget.maxPages;

  void _liveChanged() {
    final corners = _live.corners;
    if (!_autoArmed && _ready && !_capturing) {
      final moved =
          corners != null &&
          _live.stable &&
          _lastCapturedCorners != null &&
          LiveScanController.cornerDistance(corners, _lastCapturedCorners!) >
              LiveDocumentScannerScreen.newPageDistance;
      if ((_hadCorners && corners == null) || moved) _autoArmed = true;
    }
    _hadCorners = corners != null;
    _syncAutoRing();
  }

  void _syncAutoRing() {
    if (!mounted) return;
    if (_autoCanFire) {
      if (!_autoRing.isAnimating && _autoRing.value == 0) {
        _autoRing.forward(from: 0);
      }
    } else if (_autoRing.value != 0 || _autoRing.isAnimating) {
      _autoRing.reset();
    }
  }

  void _autoRingStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _autoRing.reset();
    if (_autoCanFire) _capture();
  }

  void _toggleAuto() {
    setState(() {
      _auto = !_auto;
      _autoArmed = true;
    });
    _syncAutoRing();
  }

  Future<void> _toggleTorch() async {
    final camera = _camera;
    if (camera == null || !_ready) return;
    final want = !_torchOn;
    final ok = await camera.setTorch(want);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _torchOn = false;
        _torchAvailable = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        AppToast.build(
          message: 'Flash is not available on this phone.',
          kind: AppToastKind.error,
        ),
      );
      return;
    }
    setState(() => _torchOn = want);
  }

  void _enqueue(Future<void> Function() action) {
    _operations = _operations.then((_) => action()).catchError((Object _) {
      if (mounted && !_leaving) {
        setState(() {
          _ready = false;
          _error = 'Camera unavailable. Please try again.';
        });
      }
    });
  }

  bool get _wantsCamera => mounted && _active && !_reviewing && !_leaving;

  Future<void> _start() async {
    if (!_wantsCamera || _camera != null) return;
    final epoch = _epoch;
    final camera = widget.cameraFactory?.call() ?? DeviceScannerCamera();
    _camera = camera;
    try {
      await camera.initialize();
      if (!_wantsCamera || epoch != _epoch) {
        await _closeCamera();
        return;
      }
      _orientation = camera.orientationKey;
      camera.addListener(_cameraChanged);
      _live.reset();
      await camera.startFrames(
        () => _wantsCamera && !_capturing && _live.canProcess,
        (frame, geometry) {
          unawaited(_live.process(frame, geometry));
        },
      );
      if (!_wantsCamera || epoch != _epoch) {
        await _closeCamera();
        return;
      }
      // The camera restarts after each review; keep the torch as it was.
      if (_torchOn && !await camera.setTorch(true)) _torchOn = false;
      if (!_wantsCamera || epoch != _epoch) {
        await _closeCamera();
        return;
      }
      setState(() {
        _ready = true;
        _error = null;
      });
      _syncAutoRing();
    } catch (error) {
      await _closeCamera();
      if (mounted && _active && !_leaving) {
        setState(() {
          _error =
              error is CameraException && error.code.startsWith('CameraAccess')
              ? 'Camera access is required. Allow GradPort to use the camera in Settings, then retry.'
              : 'Camera unavailable. Use an Android or iOS device with a rear camera, or try again.';
        });
      }
    }
  }

  void _cameraChanged() {
    if (!mounted || !_ready || _camera == null) return;
    if (_orientation != _camera!.orientationKey) {
      _orientation = _camera!.orientationKey;
      _live.reset(enabled: !_capturing && _active);
    }
    if (_camera!.guidance != null) _live.reset(enabled: !_capturing && _active);
    setState(() {});
  }

  Future<void> _closeCamera() async {
    final camera = _camera;
    _camera = null;
    _ready = false;
    if (camera != null) {
      camera.removeListener(_cameraChanged);
      await camera.close();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) {
      _epoch++;
      _live.reset(enabled: false);
      if (mounted) {
        setState(() {
          _ready = false;
        });
      }
      _enqueue(_closeCamera);
    } else if (!_reviewing) {
      _enqueue(_start);
    }
  }

  void _capture() {
    if (!_ready || _capturing || !_wantsCamera) return;
    final epoch = _epoch;
    // Snapshot the last stable live quad (mapped to upright orientation)
    // BEFORE resetting the controller.
    final liveHint = _live.stableOrientedCorners;
    _lastCapturedCorners = _live.corners;
    _autoArmed = false;
    _autoRing.reset();
    setState(() {
      _capturing = true;
      _error = null;
    });
    _live.reset(enabled: false);
    _enqueue(() async {
      String? path;
      try {
        final camera = _camera;
        if (camera == null || epoch != _epoch) return;
        await camera.stopFrames();
        path = await camera.capture();
        await _closeCamera();
        if (!_wantsCamera || epoch != _epoch) return;
        // Refine independently from the full still (EXIF normalized, bounded
        // detection, normalized corners back to source resolution). A preview
        // frame is NEVER the OCR source or the authority for the final crop.
        final corners = await ClassicalCvEngine.detectCornersWithHintAsync(
          await File(path).readAsBytes(),
          liveHint: liveHint,
        );
        if (!mounted || !_wantsCamera || epoch != _epoch) return;
        _reviewing = true;
        final accepted = await Navigator.of(context).push<String>(
          MaterialPageRoute(
            builder: (_) =>
                widget.reviewBuilder?.call(path!, corners) ??
                DocumentScanReviewScreen(
                  imagePath: path!,
                  initialCorners: corners,
                ),
          ),
        );
        _reviewing = false;
        if (!mounted || _leaving) {
          if (accepted != null) _deleteQuietly(accepted);
          return;
        }
        if (accepted == null) {
          _autoArmed = true; // Retake: the same page may be captured again.
        } else {
          _pages.add(accepted);
          if (_pages.length >= widget.maxPages) {
            _finish();
          }
        }
      } catch (_) {
        _autoArmed = true;
        await _closeCamera();
        if (mounted && !_leaving) {
          setState(() {
            _error = 'Could not capture the document. Please try again.';
          });
          ScaffoldMessenger.of(context).showSnackBar(
            AppToast.build(
              message: 'Could not capture the document. Please try again.',
              kind: AppToastKind.error,
            ),
          );
        }
      } finally {
        // Only this session's camera-created temporary source is removed. The
        // independently written, accepted Review Scan JPEG stays available.
        if (path != null) {
          try {
            await File(path).delete();
          } catch (_) {
            /* OS cache can reclaim it. */
          }
        }
        _capturing = false;
        if (mounted && !_leaving) {
          setState(() {});
          await _start(); // Retake, or resume after interrupted capture.
        }
      }
    });
  }

  void _leave() {
    _leaving = true;
    _epoch++;
    _autoRing.reset();
    _live.reset(enabled: false);
    _enqueue(_closeCamera);
  }

  /// Returns every accepted page, in scan order.
  void _finish() {
    if (_pages.isEmpty || !mounted) return;
    _leave();
    Navigator.of(context).pop(List<String>.unmodifiable(_pages));
  }

  void _deleteQuietly(String path) {
    unawaited(File(path).delete().then<void>((_) {}, onError: (Object _) {}));
  }

  /// Asks before throwing away scanned pages. True when it is fine to leave.
  Future<bool> _confirmDiscard() async {
    if (_pages.isEmpty) return true;
    final count = _pages.length;
    final discard = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('live-scan-discard-dialog'),
        title: Text(
          count == 1
              ? 'Discard 1 scanned page?'
              : 'Discard $count scanned pages?',
        ),
        content: const Text(
          'Pages you scanned here will not be added. Tap Done to keep them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep scanning'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard != true) return false;
    for (final page in _pages) {
      _deleteQuietly(page);
    }
    _pages.clear();
    return true;
  }

  Future<void> _cancel() async {
    if (!await _confirmDiscard() || !mounted) return;
    _leave();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _leaving = true;
    _epoch++;
    WidgetsBinding.instance.removeObserver(this);
    _live.removeListener(_liveChanged);
    _live.dispose();
    _autoRing.dispose();
    _enqueue(_closeCamera);
    super.dispose();
  }

  /// Camera screens sit on black, so they reuse the app's text theme in white.
  static TextStyle _text(BuildContext context) =>
      (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
        color: AppColors.white,
      );

  ({IconData icon, Color color, String text}) _hint() {
    const white = AppColors.white;
    const amber = AppColors.scanGuideHint;
    const green = AppColors.scanGuideReady;
    if (_capturing) {
      return (
        icon: Icons.hourglass_top_rounded,
        color: white,
        text: 'Preparing scan…',
      );
    }
    final guidance = _camera?.guidance;
    if (guidance != null) {
      return (icon: Icons.info_outline_rounded, color: white, text: guidance);
    }
    if (_live.stable) {
      final text = !_auto
          ? 'Ready · Tap to capture'
          : _autoArmed
          ? 'Ready · capturing…'
          : 'Turn to the next page, or tap to capture';
      return (icon: Icons.check_rounded, color: green, text: text);
    }
    if (_live.tooDark) {
      return (
        icon: Icons.wb_sunny_outlined,
        color: amber,
        text: _torchAvailable
            ? 'Too dark · Add light or turn on flash'
            : 'Too dark · Move to a brighter spot',
      );
    }
    if (_live.blurry) {
      return (
        icon: Icons.blur_on_rounded,
        color: amber,
        text: 'Blurry · Hold the phone still',
      );
    }
    if (_live.corners != null) {
      return (
        icon: Icons.pan_tool_alt_outlined,
        color: amber,
        text: 'Hold steady…',
      );
    }
    return (
      icon: Icons.description_outlined,
      color: white,
      text: 'Point at a document',
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: _pages.isEmpty,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) {
        _leave();
      } else {
        unawaited(_cancel());
      }
    },
    child: Scaffold(
      backgroundColor: AppColors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_ready && _camera != null)
            ClipRect(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = _camera!.previewSize;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: size.width,
                          height: size.height,
                          child: _camera!.buildPreview(),
                        ),
                      ),
                      AnimatedBuilder(
                        animation: _live,
                        builder: (_, _) => CustomPaint(
                          key: const Key('live-scan-outline'),
                          painter: _ScanOutline(
                            _live.corners,
                            _live.geometry,
                            _live.stable,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            )
          else if (_error == null)
            const Center(
              child: CircularProgressIndicator(color: AppColors.white),
            ),
          SafeArea(
            child: Column(
              children: [
                _topBar(),
                const Spacer(),
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: _text(
                        context,
                      ).copyWith(fontSize: 14, color: AppColors.white),
                    ),
                  ),
                  if (!_capturing)
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _error = null;
                        });
                        _enqueue(() async {
                          await _closeCamera();
                          await _start();
                        });
                      },
                      child: const Text('Retry camera'),
                    ),
                ],
                AnimatedBuilder(
                  animation: _live,
                  builder: (_, _) => _hintPill(),
                ),
                const SizedBox(height: 16),
                _bottomBar(),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _topBar() => Container(
    color: AppColors.black.withValues(alpha: .45),
    padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
    child: Row(
      children: [
        IconButton(
          key: const Key('live-scan-close'),
          tooltip: 'Cancel scan',
          color: AppColors.white,
          onPressed: () => unawaited(_cancel()),
          icon: const Icon(Icons.close),
        ),
        Expanded(
          child: Text(
            _multiPage && _pages.isNotEmpty
                ? 'Scan Document · Page ${_pages.length + 1}'
                : 'Scan Document',
            overflow: TextOverflow.ellipsis,
            style: _text(context).copyWith(
              color: AppColors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (_ready && _torchAvailable)
          IconButton(
            key: const Key('live-scan-torch'),
            tooltip: _torchOn ? 'Turn off flash' : 'Turn on flash',
            onPressed: _toggleTorch,
            style: IconButton.styleFrom(
              backgroundColor: _torchOn ? AppColors.gold : Colors.transparent,
              foregroundColor: _torchOn
                  ? AppColors.textPrimary
                  : AppColors.white,
            ),
            icon: Icon(
              _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
            ),
          ),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          toggled: _auto,
          label: 'Auto capture',
          excludeSemantics: true,
          child: OutlinedButton(
            key: const Key('live-scan-auto'),
            onPressed: _toggleAuto,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.white,
              side: const BorderSide(color: AppColors.white, width: 1.5),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 36),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _auto
                        ? AppColors.scanGuideReady
                        : AppColors.white.withValues(alpha: .5),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _auto ? 'Auto' : 'Manual',
                  style: _text(
                    context,
                  ).copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _hintPill() {
    final hint = _hint();
    return Container(
      key: const Key('live-scan-hint'),
      margin: const EdgeInsets.symmetric(horizontal: 24),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(hint.icon, size: 18, color: hint.color),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              hint.text,
              textAlign: TextAlign.center,
              style: _text(context).copyWith(
                color: AppColors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() => Container(
    color: AppColors.black.withValues(alpha: .6),
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
    child: Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _pages.isEmpty ? const SizedBox.shrink() : _pageStack(),
          ),
        ),
        SizedBox(
          width: 88,
          height: 88,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: _autoRing,
                builder: (_, _) => CustomPaint(
                  size: const Size(88, 88),
                  painter: _AutoRing(_autoRing.value),
                ),
              ),
              IconButton.filled(
                key: const Key('live-scan-shutter'),
                tooltip: 'Capture document',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.white,
                  foregroundColor: AppColors.primary,
                  disabledBackgroundColor: AppColors.white.withValues(
                    alpha: .38,
                  ),
                  fixedSize: const Size(68, 68),
                ),
                onPressed: _ready && !_capturing ? _capture : null,
                icon: const Icon(Icons.camera_alt_outlined, size: 32),
              ),
            ],
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: _multiPage && _pages.isNotEmpty
                ? FilledButton(
                    key: const Key('live-scan-done'),
                    onPressed: _capturing ? null : _finish,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primaryFill,
                      foregroundColor: AppColors.white,
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Done (${_pages.length})',
                      style: _text(
                        context,
                      ).copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    ),
  );

  Widget _pageStack() => Semantics(
    key: const Key('live-scan-pages'),
    label: _pages.length == 1
        ? '1 page scanned'
        : '${_pages.length} pages scanned',
    excludeSemantics: true,
    child: SizedBox(
      width: 60,
      height: 76,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (_pages.length > 1)
            Positioned(
              left: 8,
              top: 0,
              child: Transform.rotate(
                angle: .1,
                child: Container(
                  width: 46,
                  height: 62,
                  decoration: BoxDecoration(
                    color: AppColors.cardBorder,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 2,
            top: 8,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: 46,
                height: 62,
                color: AppColors.white,
                child: Image.file(
                  File(_pages.last),
                  fit: BoxFit.cover,
                  cacheWidth: 120,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          Positioned(
            right: -4,
            top: -2,
            child: Container(
              constraints: const BoxConstraints(minWidth: 22),
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: AppColors.gold,
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Text(
                '${_pages.length}',
                style: _text(context).copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Gold ring that fills around the shutter while auto-capture counts down.
class _AutoRing extends CustomPainter {
  _AutoRing(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final rect = (Offset.zero & size).deflate(4);
    canvas.drawArc(
      rect,
      -1.5708,
      6.2832 * progress,
      false,
      Paint()
        ..color = AppColors.gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_AutoRing old) => old.progress != progress;
}

class _ScanOutline extends CustomPainter {
  _ScanOutline(this.corners, this.geometry, this.stable);
  final DocumentCorners? corners;
  final ScanPreviewGeometry? geometry;
  final bool stable;
  @override
  void paint(Canvas canvas, Size size) {
    if (corners == null || geometry == null) return;
    final points = corners!
        .toList()
        .map((p) => geometry!.map(p, size))
        .toList();
    final path = Path()..addPolygon(points, true);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()
        ..color = (stable ? AppColors.scanGuideReady : AppColors.scanGuideHint)
            .withValues(alpha: .12),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = stable ? AppColors.scanGuideReady : AppColors.scanGuideHint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScanOutline old) =>
      old.corners != corners ||
      old.geometry != geometry ||
      old.stable != stable;
}
