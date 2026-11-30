import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/widgets/grad_app_bar.dart';
import 'package:proport_app/widgets/unsaved_changes_guard.dart';

void main() {
  Future<void> openGuarded(WidgetTester tester, bool Function() dirty) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => UnsavedChangesGuard(
                  hasChanges: dirty,
                  child: const Scaffold(
                    appBar: GradBackAppBar(title: 'Editor'),
                    body: Text('editing'),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('leaves at once when there are no changes', (tester) async {
    await openGuarded(tester, () => false);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('editing'), findsNothing);
    expect(find.byKey(const Key('unsaved-changes-dialog')), findsNothing);
  });

  testWidgets('asks before discarding and respects the choice', (
    tester,
  ) async {
    await openGuarded(tester, () => true);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unsaved-changes-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('unsaved-changes-stay')));
    await tester.pumpAndSettle();
    expect(find.text('editing'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unsaved-changes-leave')));
    await tester.pumpAndSettle();
    expect(find.text('editing'), findsNothing);
  });
}
