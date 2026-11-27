import 'package:flutter/material.dart';
import 'package:quran_meeting/core/utiles/helper/adaptive_layout_widget.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/settings_desktop_layout.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/settings_mobile_layout.dart';
import 'package:quran_meeting/features/settings/presentation/views/widgets/settings_tablet_layout.dart';
import 'package:quran_meeting/generated/l10n.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).settings)),
      body: SafeArea(
        child: AdaptiveLayout(
          mobileLayout: (context) => const SettingsMobileLayout(),
          tabletLayout: (context) => const SettingsTabletLayout(),
          desktopLayout: (context) => const SettingsDesktopLayout(),
        ),
      ),
    );
  }
}

