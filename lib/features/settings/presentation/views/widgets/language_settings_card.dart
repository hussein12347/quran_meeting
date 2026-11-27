import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:quran_meeting/core/utiles/theme_and_local/theme_and_local_cubit.dart';
import 'package:quran_meeting/core/widgets/custom_segmented_button.dart';
import 'package:quran_meeting/generated/l10n.dart';

class LanguageSettingsCard extends StatelessWidget {
  const LanguageSettingsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return BlocBuilder<ThemeAndLocalCubit, ThemeAndLocalState>(
      builder: (context, state) {
        final cubit = context.read<ThemeAndLocalCubit>();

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
                  Icon(Icons.language_rounded, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    s.language,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              CustomSegmentedButton<String>(
                selectedValue: state.locale,
                onChanged: cubit.changeLanguage,
                items: [
                  CustomSegmentItem(value: 'ar', label: s.arabic),
                  CustomSegmentItem(value: 'en', label: s.english),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

