import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:proport_app/constants/app_colors.dart';
import 'package:proport_app/main.dart';
import 'package:proport_app/screens/auth/login_screen.dart';
import 'package:proport_app/screens/settings/settings_screen.dart';
import 'package:proport_app/services/appearance_controller.dart';
import 'package:proport_app/services/auth_service.dart';
import 'package:proport_app/services/secure_token_store.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);
  tearDown(() => AppColors.use(Brightness.light));

  group('palettes keep text readable (WCAG AA 4.5:1)', () {
    for (final palette in [AppPalette.light, AppPalette.dark]) {
      final name = palette.brightness.name;
      final pairs = <String, (Color, Color)>{
        'textPrimary on surface': (palette.textPrimary, palette.surface),
        'textPrimary on background': (palette.textPrimary, palette.background),
        'textSecondary on surface': (palette.textSecondary, palette.surface),
        'textSecondary on background': (
          palette.textSecondary,
          palette.background,
        ),
        'textMuted on surface': (palette.textMuted, palette.surface),
        'textMuted on background': (palette.textMuted, palette.background),
        'textMuted on input': (palette.textMuted, palette.inputFill),
        'primary on surface': (palette.primary, palette.surface),
        'primary on background': (palette.primary, palette.background),
        'primary on primarySoft': (palette.primary, palette.primarySoft),
        'danger on surface': (palette.danger, palette.surface),
        'goldText on goldSoft': (palette.goldText, palette.goldSoft),
        'status none': (palette.statusNoneText, palette.statusNoneBg),
        'status complete': (
          palette.statusCompleteText,
          palette.statusCompleteBg,
        ),
        'status incomplete': (
          palette.statusIncompleteText,
          palette.statusIncompleteBg,
        ),
        'white on primaryFill': (Colors.white, palette.primaryFill),
        'white on dangerFill': (Colors.white, palette.dangerFill),
        'white on successFill': (Colors.white, palette.successFill),
        'white on toast bar': (Colors.white, palette.snackBackground),
      };
      for (final entry in pairs.entries) {
        test('$name: ${entry.key}', () {
          final (fg, bg) = entry.value;
          expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5));
        });
      }
    }
  });

  group('AppearanceController', () {
    test('reads the saved choice and saves a new one', () async {
      final store = _MemoryStore('dark');
      final controller = AppearanceController(store: store);
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.mode, AppearanceMode.dark);
      expect(controller.brightness, Brightness.dark);
      expect(AppColors.isDark, isTrue);

      await controller.setMode(AppearanceMode.light);
      expect(store.value, 'light');
      expect(AppColors.isDark, isFalse);
    });

    test('an unknown or unreadable value means System', () async {
      expect(AppearanceMode.parse('sepia'), AppearanceMode.system);
      expect(AppearanceMode.parse(null), AppearanceMode.system);

      final controller = AppearanceController(store: _BrokenStore());
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.mode, AppearanceMode.system);
    });
  });

  testWidgets('switching to Dark recolors screens that are already open', (
    tester,
  ) async {
    final authService = AuthService(tokenStore: _EmptyTokenStore());
    addTearDown(authService.dispose);
    final appearance = AppearanceController(initialMode: AppearanceMode.light);
    addTearDown(appearance.dispose);

    await tester.pumpWidget(
      GradPortApp(authService: authService, appearance: appearance),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    Color? hintColor() => tester
        .renderObject<RenderParagraph>(
          find.text('Use the email you registered with'),
        )
        .text
        .style
        ?.color;
    Color? scaffoldColor() => tester
        .widget<Scaffold>(
          find
              .descendant(
                of: find.byType(LoginScreen),
                matching: find.byType(Scaffold),
              )
              .first,
        )
        .backgroundColor;

    expect(scaffoldColor(), AppPalette.light.background);
    expect(hintColor(), AppPalette.light.textSecondary);

    await appearance.setMode(AppearanceMode.dark);
    await tester.pumpAndSettle();

    expect(scaffoldColor(), AppPalette.dark.background);
    expect(hintColor(), AppPalette.dark.textSecondary);
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('Settings has a Theme picker that applies the choice', (
    tester,
  ) async {
    final appearance = AppearanceController(initialMode: AppearanceMode.light);
    addTearDown(appearance.dispose);
    await tester.pumpWidget(
      AppearanceScope(
        controller: appearance,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Theme'), findsOneWidget);
    await tester.tap(find.byKey(const Key('appearance-dark')));
    await tester.pumpAndSettle();

    expect(appearance.mode, AppearanceMode.dark);
    expect(AppColors.isDark, isTrue);
    expect(find.text('Dark mode'), findsOneWidget);

    await tester.tap(find.byKey(const Key('appearance-system')));
    await tester.pumpAndSettle();
    expect(appearance.mode, AppearanceMode.system);
    expect(find.text("Follows your phone's setting"), findsOneWidget);
  });
}

class _MemoryStore implements AppearanceStore {
  _MemoryStore(this.value);
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;
}

class _BrokenStore implements AppearanceStore {
  @override
  Future<String?> read() => Future.error(StateError('keystore locked'));

  @override
  Future<void> write(String value) => Future.error(StateError('nope'));
}

class _EmptyTokenStore implements SecureTokenStore {
  @override
  Future<void> deleteRefreshToken() async {}

  @override
  Future<String?> readRefreshToken() async => null;

  @override
  Future<void> writeRefreshToken(String refreshToken) async {}
}
