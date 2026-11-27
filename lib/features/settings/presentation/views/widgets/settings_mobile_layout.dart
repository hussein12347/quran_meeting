import 'package:flutter/material.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/language_settings_card.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/notifications_settings_card.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/settings_header.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/theme_settings_card.dart';

class SettingsMobileLayout extends StatelessWidget {
  const SettingsMobileLayout({super.key});

  @override
  Widget build(BuildContext context) {
    return const SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsHeader(),
          SizedBox(height: 18),
          ThemeSettingsCard(),
          SizedBox(height: 16),
          LanguageSettingsCard(),
          SizedBox(height: 16),
          NotificationsSettingsCard(),
        ],
      ),
    );
  }
}

