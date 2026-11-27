import 'package:flutter/material.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/language_settings_card.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/notifications_settings_card.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/settings_header.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/theme_settings_card.dart';

class SettingsDesktopLayout extends StatelessWidget {
  const SettingsDesktopLayout({super.key});

  @override
  Widget build(BuildContext context) {
    return const SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsHeader(),
          SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: ThemeSettingsCard()),
              SizedBox(width: 24),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LanguageSettingsCard(),
                    SizedBox(height: 16),
                    NotificationsSettingsCard(),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

