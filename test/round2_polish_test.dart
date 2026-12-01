import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/screens/auth/widgets/password_rules_checklist.dart';
import 'package:proport_app/services/form_validation.dart';
import 'package:proport_app/widgets/app_toast.dart';

void main() {
  group('displayTextError', () {
    test('blank keeps the default wording', () {
      expect(displayTextError('   ', 'Label'), isNull);
    });
    test('numbers or symbols alone are refused', () {
      expect(
        displayTextError('2026', 'Label'),
        'Label needs words, not only numbers or symbols.',
      );
      expect(displayTextError('!!! ---', 'Label'), isNotNull);
    });
    test('words with numbers are fine', () {
      expect(displayTextError('Chapter 1: Beginnings', 'Label'), isNull);
      expect(displayTextError('Ñiño', 'Label'), isNull);
    });
  });

  group('documentTitleError', () {
    test('requires a title with words', () {
      expect(documentTitleError(''), 'Title is required.');
      expect(documentTitleError('12345'), isNotNull);
      expect(documentTitleError('x' * 201), isNotNull);
      expect(documentTitleError('Cybersecurity Seminar 2026'), isNull);
    });
  });

  testWidgets('password checklist ticks rules as the student types', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PasswordRulesChecklist(controller: controller)),
      ),
    );
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);

    controller.text = 'abc';
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    controller.text = 'Abcdefg1';
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(4));
  });

  testWidgets('toasts show an icon for the kind of message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => AppToast.show(
                context,
                'Saved to Certificates.',
                kind: AppToastKind.success,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(find.text('Saved to Certificates.'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });
}
