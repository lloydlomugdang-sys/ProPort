import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/widgets/logo_art.dart';
import 'package:proport_app/widgets/pull_refresh_indicator.dart';

void main() {
  tearDown(() => NavyPullRefresh.debugArt = null);

  test('the next drawing is random but never the same twice in a row', () {
    final random = math.Random(7);
    final seen = <RefreshArt>{};
    RefreshArt? last;
    for (var i = 0; i < 60; i++) {
      final next = nextRefreshArt(last, random);
      expect(next, isNot(last));
      seen.add(next);
      last = next;
    }
    expect(seen, RefreshArt.values.toSet());
  });

  Widget page(Future<void> Function() onRefresh) => MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          NavyPullRefresh(onRefresh: onRefresh),
          SliverToBoxAdapter(
            child: Container(height: 1200, color: Colors.blueGrey),
          ),
        ],
      ),
    ),
  );

  for (final art in RefreshArt.values) {
    testWidgets('pulling down refreshes once with the ${art.name} drawing', (
      tester,
    ) async {
      NavyPullRefresh.debugArt = art;
      var calls = 0;
      await tester.pumpWidget(
        page(() async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }),
      );

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 320),
        1000,
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(calls, 1);
      expect(tester.takeException(), isNull);

      await tester.pumpAndSettle();
      expect(calls, 1);
    });
  }

  testWidgets('a short pull does not refresh', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(() async => calls++));

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 40));
    await tester.pumpAndSettle();

    expect(calls, 0);
  });
}
