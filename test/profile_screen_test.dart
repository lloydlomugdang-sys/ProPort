import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/widgets/app_skeleton.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proport_app/constants/app_colors.dart';
import 'package:proport_app/screens/profile/edit_profile_screen.dart';
import 'package:proport_app/screens/profile/profile_screen.dart';
import 'package:proport_app/screens/settings/settings_screen.dart';
import 'package:proport_app/services/api_client.dart';
import 'package:proport_app/services/auth_models.dart';
import 'package:proport_app/services/auth_scope.dart';
import 'package:proport_app/services/auth_service.dart';
import 'package:proport_app/services/secure_token_store.dart';
import 'package:proport_app/services/profile_options.dart';

void main() {
  testWidgets(
    'Profile owns editing; Settings retains security and logout, not duplicate editing',
    (tester) async {
      final auth = _FakeAuthService(user: _user());
      await tester.pumpWidget(_testApp(auth));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Save profile'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Edit profile'), findsOneWidget);
      await tester.pumpWidget(
        AuthScope(
          authService: auth,
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit Profile'), findsNothing);
      expect(find.text('Change Password'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      auth.dispose();
    },
  );
  testWidgets(
    'empty profile fields use display-only fallbacks replaced after save',
    (tester) async {
      final auth = _FakeAuthService(
        user: _user(program: '  ', yearLevel: '', school: '\t'),
      );
      await tester.pumpWidget(_testApp(auth));
      await tester.pumpAndSettle();
      expect(find.text('Program not set'), findsOneWidget);
      expect(find.text('Year level not set'), findsOneWidget);
      expect(find.text('School not set'), findsOneWidget);
      expect(find.text('student@example.com'), findsOneWidget);

      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pumpAndSettle();
      // Display fallbacks never become the editable model or request values.
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));
      expect(find.text('New Era University'), findsOneWidget);
      expect(auth.user.program, '  ');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await auth.updateCurrentUserProfile(
        firstName: 'Grad',
        lastName: 'Student',
        program: 'Information Technology',
        yearLevel: '4th Year',
        school: 'GradPort University',
      );
      await tester.pumpAndSettle();
      expect(find.text('Program not set'), findsNothing);
      expect(find.text('Year level not set'), findsNothing);
      expect(find.text('School not set'), findsNothing);
      expect(find.text('Information Technology'), findsOneWidget);
      expect(find.text('4th Year'), findsOneWidget);
      expect(find.text('GradPort University'), findsOneWidget);
      expect(auth.lastUpdate!.values, isNot(contains('Program not set')));
      auth.dispose();
    },
  );

  testWidgets('shows loading and then displays the fetched profile', (
    tester,
  ) async {
    final pending = Completer<AuthUser>();
    final auth = _FakeAuthService(user: _user(), pendingFetch: pending);

    await tester.pumpWidget(_testApp(auth));
    await tester.pump();

    expect(find.byType(ProfileDetailsSkeleton), findsOneWidget);

    pending.complete(
      _user(
        firstName: 'Mongo',
        lastName: 'Student',
        program: 'Computer Science',
        yearLevel: '4th Year',
        school: 'GradPort University',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mongo Student'), findsOneWidget);
    expect(find.text('student@example.com'), findsOneWidget);
    expect(find.text('Computer Science'), findsOneWidget);
    expect(find.text('4th Year'), findsOneWidget);
    expect(find.text('GradPort University'), findsOneWidget);
    expect(auth.fetchCalls, 1);
    auth.dispose();
  });

  testWidgets('shows a safe profile loading error with retry', (tester) async {
    final auth = _FakeAuthService(
      user: _user(),
      fetchError: const ApiException(
        code: 'AUTH_UNAVAILABLE',
        message: 'Profile service is temporarily unavailable.',
        statusCode: 503,
      ),
    );

    await tester.pumpWidget(_testApp(auth));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong on the server. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Try Again'), findsOneWidget);
    auth.dispose();
  });

  testWidgets('edits and saves supported profile fields', (tester) async {
    final auth = _FakeAuthService(user: _user(program: 'Old Program'));

    await tester.pumpWidget(_testApp(auth));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('Program')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('Bachelor of Science in Information Technology').last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('Year Level')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4th Year').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Changes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(auth.lastUpdate, {
      'firstName': 'Grad',
      'lastName': 'Student',
      'program': 'Bachelor of Science in Information Technology',
      'yearLevel': '4th Year',
      'school': 'New Era University',
    });
    expect(find.text('Profile updated successfully.'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(
      find.text('Bachelor of Science in Information Technology'),
      findsOneWidget,
    );
    auth.dispose();
  });

  testWidgets('keeps the edit screen open for a validation API error', (
    tester,
  ) async {
    final auth = _FakeAuthService(
      user: _user(program: 'Old Program'),
      updateError: const ApiException(
        code: 'VALIDATION_ERROR',
        message: 'The request is invalid.',
        statusCode: 400,
        fields: {
          'program': ['must contain at most 200 characters'],
        },
      ),
    );

    await tester.pumpWidget(_testApp(auth));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('Program')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('Bachelor of Science in Information Technology').last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save Changes'));
    await tester.pump();

    expect(find.text('Please select a supported program.'), findsOneWidget);
    expect(find.byTooltip('Save profile'), findsOneWidget);
    auth.dispose();
  });

  testWidgets('turns an authentication failure into a session-safe message', (
    tester,
  ) async {
    final auth = _FakeAuthService(
      user: _user(),
      fetchError: const ApiException(
        code: 'UNAUTHORIZED',
        message: 'Authentication is required.',
        statusCode: 401,
      ),
    );

    await tester.pumpWidget(_testApp(auth));
    await tester.pumpAndSettle();

    expect(
      find.text('Your session has expired. Please log in again.'),
      findsOneWidget,
    );
    auth.dispose();
  });

  testWidgets(
    'displays user initials in ProfileAvatar and opens action sheet on tap',
    (tester) async {
      final auth = _FakeAuthService(
        user: _user(firstName: 'John', lastName: 'Lloyd'),
      );
      await tester.pumpWidget(_testApp(auth));
      await tester.pumpAndSettle();

      expect(find.text('JL'), findsOneWidget);

      await tester.tap(find.text('JL'));
      await tester.pumpAndSettle();

      expect(find.text('Profile Photo'), findsOneWidget);
      expect(find.text('Take Photo'), findsOneWidget);
      expect(find.text('Choose from Gallery'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Remove Photo'), findsNothing);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Profile Photo'), findsNothing);

      auth.dispose();
    },
  );

  testWidgets('shows Remove Photo in action sheet when user has an avatar', (
    tester,
  ) async {
    final auth = _FakeAuthService(
      user: _user(firstName: 'John', lastName: 'Lloyd', hasAvatar: true),
    );
    await tester.pumpWidget(_testApp(auth));
    await tester.pumpAndSettle();

    await tester.tap(find.text('JL'));
    await tester.pumpAndSettle();

    expect(find.text('Profile Photo'), findsOneWidget);
    expect(find.text('Remove Photo'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    auth.dispose();
  });

  testWidgets(
    'Edit Profile control is present, visible, unique, and opens EditProfileScreen on tap',
    (tester) async {
      final auth = _FakeAuthService(user: _user());
      await tester.pumpWidget(_testApp(auth));
      await tester.pumpAndSettle();

      // 1. Exactly one Edit Profile control is present
      final editButtonFinder = find.byTooltip('Edit profile');
      expect(editButtonFinder, findsOneWidget);

      // Verify there is only one Edit Profile action on screen (no duplicates)
      expect(find.text('Edit Profile'), findsNothing);
      expect(
        find.widgetWithIcon(IconButton, Icons.edit_outlined),
        findsOneWidget,
      );

      // 2. Its visible icon is rendered and clearly visible (contrast against white background)
      final iconFinder = find.descendant(
        of: editButtonFinder,
        matching: find.byType(Icon),
      );
      expect(iconFinder, findsOneWidget);

      final icon = tester.widget<Icon>(iconFinder);
      expect(icon.icon, Icons.edit_outlined);
      expect(icon.color, isNotNull);
      expect(icon.color, isNot(Colors.white));
      expect(icon.color, AppColors.primary);

      // Verify light/background contrast ratio >= 4.5:1 against white AppBar
      final iconLuminance = icon.color!.computeLuminance();
      const bgLuminance = 1.0; // Colors.white
      final contrastRatio = (bgLuminance + 0.05) / (iconLuminance + 0.05);
      expect(contrastRatio, greaterThan(4.5));

      // 3. Tapping it opens Edit Profile screen
      await tester.tap(editButtonFinder);
      await tester.pumpAndSettle();

      expect(find.byType(EditProfileScreen), findsOneWidget);
      expect(find.byTooltip('Save profile'), findsOneWidget);

      auth.dispose();
    },
  );
}

Widget _testApp(AuthService auth) {
  return AuthScope(
    authService: auth,
    child: const MaterialApp(home: ProfileScreen()),
  );
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({
    required AuthUser user,
    this.pendingFetch,
    this.fetchError,
    this.updateError,
  }) : _currentUser = user,
       super(
         apiClient: ApiClient(
           baseUrl: 'http://example.test:3000',
           client: MockClient(
             (_) async => http.Response(
               jsonEncode({
                 'data': {},
                 'meta': {'requestId': 'unused'},
               }),
               200,
             ),
           ),
         ),
         tokenStore: _NoopTokenStore(),
       );

  AuthUser _currentUser;
  final Completer<AuthUser>? pendingFetch;
  final Object? fetchError;
  final Object? updateError;
  int fetchCalls = 0;
  Map<String, String>? lastUpdate;

  @override
  AuthUser get user => _currentUser;

  @override
  Future<ProfileOptions> fetchProfileOptions() async => const ProfileOptions(
    programs: [
      'Bachelor of Science in Information Technology',
      'Bachelor of Science in Computer Science',
    ],
    yearLevels: ['1st Year', '2nd Year', '3rd Year', '4th Year'],
    school: 'New Era University',
  );

  @override
  Future<AuthUser> fetchCurrentUser() async {
    fetchCalls++;
    final error = fetchError;
    if (error != null) throw error;
    _currentUser = pendingFetch == null
        ? _currentUser
        : await pendingFetch!.future;
    notifyListeners();
    return _currentUser;
  }

  @override
  Future<AuthUser> updateCurrentUserProfile({
    required String firstName,
    required String lastName,
    required String program,
    required String yearLevel,
    required String school,
  }) async {
    lastUpdate = {
      'firstName': firstName,
      'lastName': lastName,
      'program': program,
      'yearLevel': yearLevel,
      'school': school,
    };
    final error = updateError;
    if (error != null) throw error;
    _currentUser = _user(
      firstName: firstName,
      lastName: lastName,
      program: program,
      yearLevel: yearLevel,
      school: school,
    );
    notifyListeners();
    return _currentUser;
  }
}

class _NoopTokenStore implements SecureTokenStore {
  @override
  Future<void> deleteRefreshToken() async {}

  @override
  Future<String?> readRefreshToken() async => null;

  @override
  Future<void> writeRefreshToken(String refreshToken) async {}
}

AuthUser _user({
  String firstName = 'Grad',
  String lastName = 'Student',
  String program = 'Information Technology',
  String yearLevel = '3rd Year',
  String school = 'New Era University',
  bool hasAvatar = false,
}) {
  return AuthUser(
    id: 'user-1',
    email: 'student@example.com',
    firstName: firstName,
    lastName: lastName,
    program: program,
    yearLevel: yearLevel,
    school: school,
    status: 'active',
    emailVerifiedAt: DateTime.utc(2030),
    hasAvatar: hasAvatar,
  );
}
