import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:quran_meeting/core/utiles/theme_and_local/app_themes.dart';
import 'package:quran_meeting/core/utiles/theme_and_local/theme_and_local_cubit.dart';
import 'package:quran_meeting/core/widgets/custom_segmented_button.dart';
import 'package:quran_meeting/generated/l10n.dart';

class ThemeSettingsCard extends StatelessWidget {
  const ThemeSettingsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return BlocBuilder<ThemeAndLocalCubit, ThemeAndLocalState>(
      builder: (context, state) {
        final cubit = context.read<ThemeAndLocalCubit>();
        final themesMap = state.isDark
            ? AppThemes.darkThemes
            : AppThemes.lightThemes;

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.25 : 0.45,
              ),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.palette_outlined, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    s.appearance,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(s.themeMode, style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              CustomSegmentedButton<bool>(
                selectedValue: state.isDark,
                onChanged: cubit.setDarkMode,
                items: [
                  CustomSegmentItem(
                    value: false,
                    label: s.lightMode,
                    icon: Icons.light_mode_outlined,
                  ),
                  CustomSegmentItem(
                    value: true,
                    label: s.darkMode,
                    icon: Icons.dark_mode_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(s.appColor, style: theme.textTheme.labelLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: themesMap.entries.map((entry) {
                  final themeKey = entry.key;
                  final themeData = entry.value;
                  final isSelected = state.theme == themeKey;
                  final themePrimary = themeData.colorScheme.primary;
                  final themeInfo = themeData.extension<AppThemeInfo>();

                  return Tooltip(
                    message: themeInfo?.name ?? themeKey,
                    child: InkWell(
                      onTap: () => cubit.changeTheme(themeKey),
                      borderRadius: BorderRadius.circular(24),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: themePrimary,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected
                                ? colorScheme.onSurface
                                : Colors.transparent,
                            width: 2.5,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: themePrimary.withValues(alpha: 0.4),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: isSelected
                            ? Icon(
                                Icons.check_rounded,
                                size: 20,
                                color: themeData.colorScheme.onPrimary,
                              )
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }
}

