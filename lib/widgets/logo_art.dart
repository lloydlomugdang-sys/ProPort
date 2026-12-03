import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';

/// The little drawings the refresh can use, all taken from the logo.
enum RefreshArt { cap, diploma, folder }

/// Picks the drawing for the next pull: random, but never the same one twice
/// in a row, so each pull feels a little different.
RefreshArt nextRefreshArt(RefreshArt? last, math.Random random) {
  final options = [
    for (final art in RefreshArt.values)
      if (art != last) art,
  ];
  return options[random.nextInt(options.length)];
}

/// Draws one of the logo pieces: on the navy header (white [ink]) for pull
/// to refresh, or on a light page (navy [ink]) for loading.
class LogoArtPainter extends CustomPainter {
  LogoArtPainter({
    this.ink = Colors.white,
    this.paper = const Color(0xFFFFF8E8),
    required this.art,
    required this.pull,
    required this.loop,
    required this.updating,
    required this.done,
    required this.gold,
  });

  final RefreshArt art;

  /// Pull progress, 0 to 1.
  final double pull;

  /// Position in the updating loop, 0 to 1.
  final double loop;
  final bool updating;

  /// Done animation, 0 to 1.
  final double done;
  final Color gold;

  /// Main shapes: white on navy, navy on a light page.
  final Color ink;

  /// Diploma paper and dropped pages.
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    switch (art) {
      case RefreshArt.cap:
        _cap(canvas, c);
      case RefreshArt.diploma:
        _diploma(canvas, c);
      case RefreshArt.folder:
        _folder(canvas, c);
    }
  }

  // ── Graduation cap: rises as you pull, flips in the air while updating,
  // then lands with a small gold sparkle.
  void _cap(Canvas canvas, Offset c) {
    final wave = updating ? math.sin(loop * math.pi * 2) : 0.0;
    final lift = updating ? -4 * math.sin(loop * math.pi).abs() : 0.0;
    final flip = updating ? math.cos(loop * math.pi * 2) : 1.0;
    final rise = (1 - pull) * 12;

    if (done > 0) _sparkle(canvas, c.translate(0, 1), 17 + 5 * done, done);

    canvas.save();
    canvas.translate(c.dx, c.dy + rise + lift + 2);
    canvas.rotate(-0.35 * (1 - pull));
    canvas.scale(flip.abs() < 0.12 ? 0.12 : flip.abs(), 1);

    // Skull cap under the board.
    final base = Path()
      ..moveTo(-9, 0)
      ..lineTo(9, 0)
      ..lineTo(8, 8)
      ..quadraticBezierTo(0, 11, -8, 8)
      ..close();
    canvas.drawPath(base, Paint()..color = ink.withValues(alpha: 0.72));
    // The board.
    final board = Path()
      ..moveTo(0, -11)
      ..lineTo(17, -3)
      ..lineTo(0, 4)
      ..lineTo(-17, -3)
      ..close();
    canvas.drawPath(board, Paint()..color = ink);
    // Tassel: from the button to the right corner, then hanging down.
    final tassel = Paint()
      ..color = gold
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(0, -3.5), const Offset(14, -2.5), tassel);
    canvas.save();
    canvas.translate(14, -2.5);
    canvas.rotate(0.45 * wave + 0.25 * (1 - pull));
    canvas.drawLine(Offset.zero, const Offset(0, 9), tassel);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-2, 8, 4, 5),
        const Radius.circular(1.5),
      ),
      Paint()..color = gold,
    );
    canvas.restore();
    canvas.drawCircle(const Offset(0, -3.5), 2, Paint()..color = gold);
    canvas.restore();
  }

  // ── Diploma: unrolls as you pull, its gold seal turns while updating,
  // then a check is stamped on the seal.
  void _diploma(Canvas canvas, Offset c) {
    final half = 3 + 13 * pull;
    final sheet = Rect.fromCenter(center: c, width: half * 2, height: 20);
    canvas.drawRRect(
      RRect.fromRectAndRadius(sheet, const Radius.circular(2)),
      Paint()..color = paper,
    );
    // Faint text lines on the paper.
    final line = Paint()
      ..color = const Color(0xFF0F4C6B).withValues(alpha: 0.25)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    if (half > 8) {
      for (final dy in [-5.0, -1.0]) {
        canvas.drawLine(
          Offset(c.dx - half + 5, c.dy + dy),
          Offset(c.dx + half - 5, c.dy + dy),
          line,
        );
      }
    }
    // The two rolled ends.
    for (final x in [c.dx - half, c.dx + half]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, c.dy), width: 6, height: 24),
          const Radius.circular(3),
        ),
        Paint()..color = gold,
      );
    }
    // Seal.
    final sealIn = ((pull - 0.7) / 0.3).clamp(0.0, 1.0);
    if (sealIn <= 0) return;
    final center = Offset(c.dx, c.dy + 5);
    final r = 5.5 + 1.5 * done;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(updating ? loop * math.pi * 2 : 0);
    final star = Path();
    for (var i = 0; i < 16; i++) {
      final a = i * math.pi / 8;
      final rr = i.isEven ? r : r * 0.8;
      final p = Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    star.close();
    canvas.drawPath(star, Paint()..color = gold.withValues(alpha: sealIn));
    canvas.restore();
    if (done > 0) _check(canvas, center, 3.2, done, const Color(0xFF0F4C6B));
  }

  // ── Folder: opens as you pull, pages drop in while updating, then it
  // closes with a gold check badge.
  void _folder(Canvas canvas, Offset c) {
    final back = Rect.fromCenter(
      center: c.translate(0, 2),
      width: 32,
      height: 24,
    );
    final tab = Rect.fromLTWH(back.left, back.top - 4, 12, 6);
    final backPaint = Paint()..color = ink.withValues(alpha: 0.45);
    canvas.drawRRect(
      RRect.fromRectAndRadius(tab, const Radius.circular(2)),
      backPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(back, const Radius.circular(3)),
      backPaint,
    );

    // A page dropping in.
    if (updating) {
      final t = Motion.enter.transform((loop / 0.7).clamp(0.0, 1.0));
      final y = back.top - 14 + 16 * t;
      final page = Rect.fromCenter(
        center: Offset(c.dx + 2 - 4 * t, y),
        width: 14,
        height: 17,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(page, const Radius.circular(1.5)),
        Paint()..color = paper,
      );
      canvas.drawLine(
        Offset(page.left + 3, page.top + 5),
        Offset(page.right - 3, page.top + 5),
        Paint()
          ..color = gold
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    } else if (pull >= 1 && done == 0) {
      // Armed: a page peeks out, waiting.
      final page = Rect.fromCenter(
        center: Offset(c.dx, back.top + 1),
        width: 14,
        height: 12,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(page, const Radius.circular(1.5)),
        Paint()..color = paper,
      );
    }

    // Front panel, hinged at the bottom: shorter when open.
    final open = updating ? 0.45 : (done > 0 ? 0.45 * (1 - done) : 0.45 * pull);
    final h = 19 * (1 - open);
    final front = Rect.fromLTRB(
      back.left - 1,
      back.bottom - h,
      back.right + 1,
      back.bottom,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(front, const Radius.circular(3)),
      Paint()..color = ink,
    );

    if (done > 0) {
      final badge = Offset(back.right - 1, back.top + 1);
      canvas.drawCircle(
        badge,
        6.5 * (0.6 + 0.4 * done),
        Paint()..color = gold.withValues(alpha: done),
      );
      _check(canvas, badge, 3, done, const Color(0xFF0F4C6B));
    }
  }

  void _sparkle(Canvas canvas, Offset c, double radius, double t) {
    final paint = Paint()
      ..color = gold.withValues(alpha: t)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final a in [-2.4, -1.57, -0.74, 0.0, -3.14]) {
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + dir * radius, c + dir * (radius + 3.5 * t), paint);
    }
  }

  void _check(Canvas canvas, Offset c, double s, double t, Color color) {
    final path = Path()
      ..moveTo(c.dx - s, c.dy)
      ..lineTo(c.dx - s * 0.25, c.dy + s * 0.75)
      ..lineTo(c.dx + s, c.dy - s * 0.7);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(LogoArtPainter old) =>
      old.art != art ||
      old.pull != pull ||
      old.loop != loop ||
      old.updating != updating ||
      old.done != done ||
      old.gold != gold ||
      old.ink != ink ||
      old.paper != paper;
}
