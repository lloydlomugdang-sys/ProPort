import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../constants/app_colors.dart';

/// Light, dark, or follow the phone's setting.
enum AppearanceMode {
  system('System'),
  light('Light'),
  dark('Dark');

  const AppearanceMode(this.label);
  final String label;

  static AppearanceMode parse(String? value) =>
      AppearanceMode.values.firstWhere(
        (mode) => mode.name == value,
        orElse: () => AppearanceMode.system,
      );
}

/// Where the chosen [AppearanceMode] is kept between launches.
abstract interface class AppearanceStore {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureAppearanceStore implements AppearanceStore {
  SecureAppearanceStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'appearance_mode';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
}

/// Holds the appearance choice, follows the phone's light or dark setting
/// when the choice is [AppearanceMode.system], and keeps [AppColors] on the
/// matching palette.
class AppearanceController extends ChangeNotifier with WidgetsBindingObserver {
  AppearanceController({AppearanceStore? store, AppearanceMode? initialMode})
    : _store = store,
      _mode = initialMode ?? AppearanceMode.system {
    WidgetsBinding.instance.addObserver(this);
    _applyPalette();
  }

  final AppearanceStore? _store;
  AppearanceMode _mode;

  AppearanceMode get mode => _mode;

  /// The brightness the app shows right now.
  Brightness get brightness => switch (_mode) {
    AppearanceMode.light => Brightness.light,
    AppearanceMode.dark => Brightness.dark,
    AppearanceMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
  };

  /// Reads the saved choice. A missing or unreadable value means System.
  Future<void> load() async {
    final store = _store;
    if (store == null) return;
    try {
      final saved = AppearanceMode.parse(await store.read());
      if (saved != _mode) {
        _mode = saved;
        _changed();
      }
    } catch (_) {
      // Storage can be unavailable (tests, a locked keystore); keep System.
    }
  }

  Future<void> setMode(AppearanceMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    _changed();
    try {
      await _store?.write(mode.name);
    } catch (_) {
      // The choice still applies for this session.
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (_mode == AppearanceMode.system) _changed();
  }

  void _changed() {
    _applyPalette();
    notifyListeners();
  }

  void _applyPalette() => AppColors.use(brightness);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppearanceController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppearanceScope>();
    assert(scope != null, 'No AppearanceScope found above this context.');
    return scope!.notifier!;
  }

  /// The controller, or null when the screen is shown without one (tests).
  static AppearanceController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()?.notifier;
}
