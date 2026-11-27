import 'package:flutter/material.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/language_settings_card.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/notifications_settings_card.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/settings_header.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/theme_settings_card.dart';

class SettingsTabletLayout extends StatelessWidget {
  const SettingsTabletLayout({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsHeader(),
              SizedBox(height: 20),
              ThemeSettingsCard(),
              SizedBox(height: 16),
              LanguageSettingsCard(),
              SizedBox(height: 16),
              NotificationsSettingsCard(),
            ],
          ),
        ),
      ),
    );
  }
}

