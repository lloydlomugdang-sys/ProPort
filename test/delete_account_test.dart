import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/screens/settings/widgets/delete_account_dialog.dart';
import 'package:proport_app/services/api_client.dart';
import 'package:proport_app/services/auth_models.dart';
import 'package:proport_app/services/auth_scope.dart';
import 'package:proport_app/services/auth_service.dart';

class _Auth extends AuthService {
  final passwords = <String>[];
  bool rejectPassword = true;

  @override
  AuthUser? get user => AuthUser(
    id: 'user-1',
    email: 'student@example.com',
    firstName: 'Grad',
    lastName: 'Student',
    program: '',
    yearLevel: '',
    school: '',
    status: 'active',
    emailVerifiedAt: DateTime.utc(2030),
  );

  @override
  Future<void> deleteAccount({required String password}) async {
    passwords.add(password);
    if (rejectPassword) {
      throw const ApiException(
        message: 'Password is incorrect.',
        statusCode: 400,
        code: 'INVALID_PASSWORD',
      );
    }
  }
}

void main() {
  testWidgets('needs the password, shows a wrong password inline, '
      'and reports success only after the server deletes', (tester) async {
    final auth = _Auth();
    bool? result;
    await tester.pumpWidget(
      AuthScope(
        authService: auth,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await DeleteAccountDialog.show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('delete-account-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Enter your password to confirm.'), findsOneWidget);
    expect(auth.passwords, isEmpty);

    await tester.enterText(
      find.byKey(const Key('delete-account-password')),
      'wrong',
    );
    await tester.tap(find.byKey(const Key('delete-account-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Password is incorrect.'), findsOneWidget);
    expect(find.byKey(const Key('delete-account-dialog')), findsOneWidget);
    expect(result, isNull);

    auth.rejectPassword = false;
    await tester.enterText(
      find.byKey(const Key('delete-account-password')),
      'RightPassword9',
    );
    await tester.tap(find.byKey(const Key('delete-account-confirm')));
    await tester.pumpAndSettle();
    expect(auth.passwords, ['wrong', 'RightPassword9']);
    expect(find.byKey(const Key('delete-account-dialog')), findsNothing);
    expect(result, isTrue);
  });
}
