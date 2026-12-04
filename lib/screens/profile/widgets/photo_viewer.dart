import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../widgets/motion.dart';

/// Hero tag shared by the Profile avatar and the full-size viewer.
const String profilePhotoHeroTag = 'profile-photo';

/// Opens the profile photo full size. It grows out of the small circle,
/// pinches to zoom, and closes by tapping or swiping it down.
Future<void> showProfilePhoto(BuildContext context, Uint8List bytes) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: Motion.page,
      reverseTransitionDuration: Motion.pageExit,
      pageBuilder: (_, _, _) => _PhotoViewer(bytes: bytes),
      transitionsBuilder: (context, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Motion.enter,
          reverseCurve: Curves.easeOut,
        ),
        child: child,
      ),
    ),
  );
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.bytes});

  final Uint8List bytes;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer>
    with SingleTickerProviderStateMixin {
  // Vertical drag offset. Unbounded so a spring can carry it from wherever
  // the finger let go.
  late final AnimationController _drag = AnimationController.unbounded(
    vsync: this,
  );

  // Settles back without overshooting (critically damped: no bounce).
  static final _settle = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 520,
    ratio: 1,
  );

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_drag.value.abs() > 110 || velocity.abs() > 900) {
      // Keeps moving at the speed of the flick while the viewer fades out.
      _drag.animateWith(
        FrictionSimulation(0.2, _drag.value, velocity == 0 ? 600 : velocity),
      );
      _close();
      return;
    }
    // Springs back, starting at the speed the finger had (idea 12).
    if (Motion.reduced(context)) {
      _drag.value = 0;
      return;
    }
    _drag.animateWith(SpringSimulation(_settle, _drag.value, 0, velocity));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _drag,
      builder: (context, photo) {
        // The backdrop fades as the photo is dragged down.
        final fade = (1 - _drag.value.abs() / 300).clamp(0.3, 1.0);
        return Scaffold(
          backgroundColor: Colors.black.withValues(alpha: 0.92 * fade),
          body: photo,
        );
      },
      child: GestureDetector(
        onTap: _close,
        onVerticalDragStart: (_) => _drag.stop(),
        onVerticalDragUpdate: (d) => _drag.value += d.delta.dy,
        onVerticalDragEnd: _onDragEnd,
        child: Stack(
          children: [
            Center(
              child: AnimatedBuilder(
                animation: _drag,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, _drag.value),
                  child: child,
                ),
                child: RepaintBoundary(
                  child: InteractiveViewer(
                    maxScale: 4,
                    child: Hero(
                      tag: profilePhotoHeroTag,
                      // In flight it is the photo itself, going from a
                      // circle to a square.
                      flightShuttleBuilder: (_, animation, _, _, _) =>
                          AnimatedBuilder(
                            animation: CurvedAnimation(
                              parent: animation,
                              curve: Motion.enter,
                            ),
                            builder: (context, _) => LayoutBuilder(
                              builder: (context, box) => ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  box.maxWidth / 2 * (1 - animation.value),
                                ),
                                child: Image.memory(
                                  widget.bytes,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                          ),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Image.memory(
                          widget.bytes,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: IconButton(
                  tooltip: 'Close',
                  onPressed: _close,
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
