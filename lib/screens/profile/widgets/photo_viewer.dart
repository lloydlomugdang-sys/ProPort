import 'dart:typed_data';

import 'package:flutter/material.dart';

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

class _PhotoViewerState extends State<_PhotoViewer> {
  double _drag = 0;

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    // The backdrop fades as the photo is dragged down.
    final fade = (1 - _drag.abs() / 300).clamp(0.3, 1.0);
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 0.92 * fade),
      body: GestureDetector(
        onTap: _close,
        onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
        onVerticalDragEnd: (d) {
          if (_drag.abs() > 110 || (d.primaryVelocity ?? 0).abs() > 900) {
            _close();
          } else {
            setState(() => _drag = 0);
          }
        },
        child: Stack(
          children: [
            Center(
              child: AnimatedContainer(
                duration: _drag == 0 ? Motion.fast : Duration.zero,
                curve: Motion.enter,
                transform: Matrix4.translationValues(0, _drag, 0),
                child: InteractiveViewer(
                  maxScale: 4,
                  child: Hero(
                    tag: profilePhotoHeroTag,
                    // In flight it is the photo itself, going from a circle
                    // to a square.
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
