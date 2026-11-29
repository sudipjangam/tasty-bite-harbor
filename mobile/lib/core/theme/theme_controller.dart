import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists and broadcasts the active [ThemeMode].
/// Defaults to [ThemeMode.light] to match the web app default.
class ThemeController extends ChangeNotifier {
  static final ThemeController _instance = ThemeController._internal();
  factory ThemeController() => _instance;
  ThemeController._internal();

  static const _storage = FlutterSecureStorage();
  static const _storageKey = 'app_theme_mode';

  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;

  bool isDarkContext(BuildContext context) {
    if (_themeMode == ThemeMode.dark) return true;
    if (_themeMode == ThemeMode.light) return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }

  /// Loads saved theme preference from secure storage.
  Future<void> init({FlutterSecureStorage? storage}) async {
    try {
      final store = storage ?? _storage;
      final saved = await store.read(key: _storageKey);
      _themeMode = _parseMode(saved);
      notifyListeners();
    } catch (e) {
      debugPrint('[ThemeController] init note: $e');
    }
  }

  /// Updates and persists the selected [ThemeMode].
  Future<void> setThemeMode(
    ThemeMode mode, {
    FlutterSecureStorage? storage,
  }) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      final store = storage ?? _storage;
      await store.write(key: _storageKey, value: mode.name);
    } catch (e) {
      debugPrint('[ThemeController] persist note: $e');
    }
  }

  /// Toggles between Light and Dark modes (System switches to opposite of current brightness).
  Future<void> toggleDarkLight(BuildContext context) {
    final currentlyDark = Theme.of(context).brightness == Brightness.dark;
    return setThemeMode(currentlyDark ? ThemeMode.light : ThemeMode.dark);
  }

  static ThemeMode _parseMode(String? raw) {
    switch (raw) {
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      case 'light':
      default:
        return ThemeMode.light;
    }
  }
}
