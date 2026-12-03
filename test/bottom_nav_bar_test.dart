import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/widgets/bottom_nav_bar.dart';

void main() {
  testWidgets('floating nav bar switches tabs and opens the add menu', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    var tab = 0;
    var adds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: GradBottomNavBar(
            currentIndex: tab,
            onTabChanged: (i) => tab = i,
            onAddTapped: () => adds++,
          ),
        ),
      ),
    );
    for (final label in ['Home', 'Files', 'Profile', 'Settings']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Add'), findsOneWidget);
    await tester.tap(find.text('Profile'));
    expect(tab, 2);
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump(const Duration(milliseconds: 300));
    expect(adds, 1);
    // Every destination is at least 48dp tall.
    expect(
      tester.getSize(find.byType(GradBottomNavBar)).height,
      greaterThan(48),
    );
    expect(tester.takeException(), isNull);
  });

  Future<void> pumpBar(WidgetTester tester, int tab, {bool reduced = false}) {
    return tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 640),
          disableAnimations: reduced,
        ),
        child: MaterialApp(
          home: Scaffold(
            bottomNavigationBar: GradBottomNavBar(
              currentIndex: tab,
              onTabChanged: (_) {},
              onAddTapped: () {},
            ),
          ),
        ),
      ),
    );
  }

  double pillCenter(WidgetTester tester) =>
      tester.getCenter(find.byKey(const Key('nav-active-pill'))).dx;
  double labelCenter(WidgetTester tester, String label) =>
      tester.getCenter(find.text(label)).dx;

  testWidgets('the active pill slides to the new tab, skipping the +', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);

    await pumpBar(tester, 0);
    expect(
      pillCenter(tester),
      moreOrLessEquals(labelCenter(tester, 'Home'), epsilon: 1),
    );

    await pumpBar(tester, 2);
    await tester.pump(const Duration(milliseconds: 60));
    // Mid-move it is stretched between the two tabs.
    final midWidth = tester
        .getSize(find.byKey(const Key('nav-active-pill')))
        .width;
    await tester.pumpAndSettle();
    final restWidth = tester
        .getSize(find.byKey(const Key('nav-active-pill')))
        .width;
    expect(midWidth, greaterThan(restWidth));
    expect(
      pillCenter(tester),
      moreOrLessEquals(labelCenter(tester, 'Profile'), epsilon: 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion the pill jumps without sliding', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);

    await pumpBar(tester, 0, reduced: true);
    await pumpBar(tester, 3, reduced: true);
    await tester.pump();
    expect(
      pillCenter(tester),
      moreOrLessEquals(labelCenter(tester, 'Settings'), epsilon: 1),
    );
  });
}
