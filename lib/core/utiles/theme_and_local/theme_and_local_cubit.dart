import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:quran_meeting/core/utiles/notification/local_notification_services.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'theme_and_local_state.dart';

class ThemeAndLocalCubit extends Cubit<ThemeAndLocalState> {
  ThemeAndLocalCubit() : super(const ThemeAndLocalState());

  static const String _notificationsKey = 'notificationsEnabled';

  /// تحميل القيم المخزنة أول ما يفتح التطبيق
  Future<void> loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool('isDark') ?? true;
    final locale = prefs.getString('locale') ?? 'en';
    final theme = prefs.getString('theme') ?? 'lightBlue';
    final notificationsEnabled = prefs.getBool(_notificationsKey) ?? true;

    emit(
      ThemeAndLocalState(
        isDark: isDark,
        locale: locale,
        theme: theme,
        notificationsEnabled: notificationsEnabled,
      ),
    );
  }

  /// تبديل الثيم (داكن/فاتح)
  Future<void> toggleTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final newTheme = !state.isDark;
    await prefs.setBool('isDark', newTheme);

    emit(state.copyWith(isDark: newTheme));
  }

  /// تعيين وضع الثيم مباشرة
  Future<void> setDarkMode(bool isDark) async {
    if (state.isDark == isDark) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDark', isDark);

    emit(state.copyWith(isDark: isDark));
  }

  /// تغيير اللغة
  Future<void> changeLanguage(String langCode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('locale', langCode);

    emit(state.copyWith(locale: langCode));
  }

  /// تغيير الثيم الملون
  Future<void> changeTheme(String theme) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme', theme);

    emit(state.copyWith(theme: theme));
  }

  /// تفعيل أو إيقاف الإشعارات
  Future<void> setNotificationsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notificationsKey, enabled);

    if (!enabled) {
      await LocalNotificationServices.cancelAllNotification();
    }

    emit(state.copyWith(notificationsEnabled: enabled));
  }
}
