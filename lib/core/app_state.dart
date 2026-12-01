import 'package:flutter/foundation.dart';
import 'package:quran_meeting/core/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Application-wide state: theme, locale and notification preference.
///
/// This is the only global [ChangeNotifier] in the app. Feature-specific
/// state lives inside the feature controllers (for example
/// `ScheduleController` or `MeetingController`), never here.
class AppState extends ChangeNotifier {
  AppState._();

  static final AppState instance = AppState._();

  static const String _darkKey = 'isDark';
  static const String _localeKey = 'locale';
  static const String _themeKey = 'theme';
  static const String _notificationsKey = 'notificationsEnabled';

  SharedPreferences? _prefs;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  bool _isDark = true;
  String _locale = 'en';
  String _theme = 'lightBlue';
  bool _notificationsEnabled = true;

  bool get isDark => _isDark;
  String get locale => _locale;
  String get theme => _theme;
  bool get notificationsEnabled => _notificationsEnabled;

  /// Loads persisted preferences. Called once during app startup.
  Future<void> load() async {
    final prefs = await _getPrefs();
    _isDark = prefs.getBool(_darkKey) ?? true;
    _locale = prefs.getString(_localeKey) ?? 'en';
    _theme = prefs.getString(_themeKey) ?? 'lightBlue';
    _notificationsEnabled = prefs.getBool(_notificationsKey) ?? true;
    notifyListeners();
  }

  Future<void> toggleTheme() => setDarkMode(!_isDark);

  Future<void> setDarkMode(bool isDark) async {
    if (_isDark == isDark) return;
    _isDark = isDark;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setBool(_darkKey, isDark);
  }

  Future<void> changeLanguage(String langCode) async {
    if (_locale == langCode) return;
    _locale = langCode;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString(_localeKey, langCode);
  }

  Future<void> changeTheme(String theme) async {
    if (_theme == theme) return;
    _theme = theme;
    notifyListeners();
    final prefs = await _getPrefs();
    await prefs.setString(_themeKey, theme);
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    if (_notificationsEnabled == enabled) return;
    _notificationsEnabled = enabled;
    notifyListeners();

    final prefs = await _getPrefs();
    await prefs.setBool(_notificationsKey, enabled);

    if (!enabled) {
      await NotificationService.cancelAllNotification();
    }
  }
}
