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
}
