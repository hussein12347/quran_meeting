import 'package:flutter/material.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
import 'package:quran_meeting/features/quran/presentation/views/full_screen_mushaf_view.dart';
import 'package:quran_meeting/schedule/views/schedule_view.dart';
import 'package:quran_meeting/settings/views/settings_view.dart';
import 'package:quran_meeting/generated/l10n.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  bool _hasOpenedQuran = false;
  bool _isQuranFullScreen = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: _currentIndex == 1
          ? null
          : AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: AppSvgIcon(
                AppIcons.quranLogo,
                size: 22,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Quran Meeting',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: IconButton(
              tooltip: s.settings,
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsView()),
                );
              },
              style: IconButton.styleFrom(
                backgroundColor: colorScheme.surfaceContainerHighest.withValues(
                  alpha: isDark ? 0.45 : 0.65,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: AppSvgIcon(
                AppIcons.settingsGear,
                size: 20,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          const ScheduleView(),
          if (_hasOpenedQuran)
            FullScreenMushafView(
              onBack: () => setState(() {
                _isQuranFullScreen = false;
                _currentIndex = 0;
              }),
              onFullScreenChanged: (full) =>
                  setState(() => _isQuranFullScreen = full),
            )
          else
            const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: (_currentIndex == 1 && _isQuranFullScreen)
          ? null
          : Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.2 : 0.4,
              ),
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: (index) {
            setState(() {
              _currentIndex = index;
              if (index == 1) _hasOpenedQuran = true;
            });
          },
          height: 68,
          destinations: [
            NavigationDestination(
              icon: AppSvgIcon(
                AppIcons.homeNav,
                size: 22,
                color: colorScheme.onSurfaceVariant,
              ),
              selectedIcon: AppSvgIcon(
                AppIcons.homeNav,
                size: 22,
                color: colorScheme.primary,
              ),
              label: s.home,
            ),
            NavigationDestination(
              icon: AppSvgIcon(
                AppIcons.quranNav,
                size: 22,
                color: colorScheme.onSurfaceVariant,
              ),
              selectedIcon: AppSvgIcon(
                AppIcons.quranNav,
                size: 22,
                color: colorScheme.primary,
              ),
              label: s.quran,
            ),
          ],
        ),
      ),
    );
  }
}
