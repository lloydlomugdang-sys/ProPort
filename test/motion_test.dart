import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/widgets/motion.dart';

void main() {
  test('EntranceMemory says yes only the first time', () {
    final memory = EntranceMemory();
    expect(memory.firstTime('a'), isTrue);
    expect(memory.firstTime('a'), isFalse);
    expect(memory.firstTime('b'), isTrue);
  });

  test('stagger is capped so long lists never wait', () {
    expect(Motion.stagger(0), Duration.zero);
    expect(Motion.stagger(2), const Duration(milliseconds: 80));
    expect(Motion.stagger(50), Motion.stagger(6));
  });

  testWidgets('FadeSlideIn with animate false shows the child at rest', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FadeSlideIn(animate: false, child: Text('ready')),
      ),
    );
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('ready'), findsOneWidget);
  });

  testWidgets('AppRoute.fade pushes and pops a page', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('home')),
    );
    navigator.currentState!.push(AppRoute.fade(const Text('next')));
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('next'), findsNothing);
  });

  testWidgets('showAppDialog opens and closes a dialog', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final result = showAppDialog<bool>(
      context: ctx,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sure?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sure?'), findsOneWidget);
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(find.text('Sure?'), findsNothing);
  });
}
