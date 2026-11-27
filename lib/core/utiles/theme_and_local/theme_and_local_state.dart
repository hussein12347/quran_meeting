part of 'theme_and_local_cubit.dart';

@immutable
class ThemeAndLocalState {
  final bool isDark;
  final String locale;
  final String theme;
  final bool notificationsEnabled;

  const ThemeAndLocalState({
    this.isDark = false,
    this.locale = "en",
    this.theme = "lightBlue",
    this.notificationsEnabled = true,
  });

  ThemeAndLocalState copyWith({
    bool? isDark,
    String? locale,
    String? theme,
    bool? notificationsEnabled,
  }) {
    return ThemeAndLocalState(
      isDark: isDark ?? this.isDark,
      locale: locale ?? this.locale,
      theme: theme ?? this.theme,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    );
  }
}
