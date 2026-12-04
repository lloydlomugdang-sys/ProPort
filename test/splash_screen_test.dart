import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:proport_app/screens/auth/splash_screen.dart';
import 'package:proport_app/services/auth_scope.dart';
import 'package:proport_app/services/auth_service.dart';

/// Keeps the splash on screen, as on a slow connection.
class _SlowAuth extends AuthService {
  final _never = Completer<SessionRestoreResult>();

  @override
  Future<SessionRestoreResult> restoreSession() => _never.future;
}

Widget _app({required bool reduceMotion}) => AuthScope(
  authService: _SlowAuth(),
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: const SplashScreen(),
  ),
);

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  Finder rings() => find.descendant(
    of: find.byType(SplashScreen),
    matching: find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter.runtimeType.toString() == '_RingsPainter',
    ),
  );

  /// Every circle the rings painter draws right now (center and radius).
  List<String> ringCircles(WidgetTester tester) {
    final circles = <String>[];
    expect(
      tester.renderObject(rings()),
      paints..everything((method, args) {
        if (method == #drawCircle) {
          final paint = args[2] as Paint;
          circles.add('${args[0]} ${args[1]} ${paint.color}');
        }
        return true;
      }),
    );
    return circles;
  }

  testWidgets('no school subtitle; rings keep moving during a long load', (
    tester,
  ) async {
    await tester.pumpWidget(_app(reduceMotion: false));
    await tester.pump(const Duration(seconds: 3));

    expect(find.textContaining('New Era University'), findsNothing);
    final before = ringCircles(tester);
    await tester.pump(const Duration(milliseconds: 700));
    expect(ringCircles(tester), isNot(equals(before)));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with reduced motion the rings stay still', (tester) async {
    await tester.pumpWidget(_app(reduceMotion: true));
    await tester.pump(const Duration(seconds: 3));

    final before = ringCircles(tester);
    await tester.pump(const Duration(milliseconds: 700));
    expect(before, isNotEmpty);
    expect(ringCircles(tester), equals(before));

    await tester.pumpWidget(const SizedBox());
  });
}
