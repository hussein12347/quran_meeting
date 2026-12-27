import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../audio/quran_download_service.dart';
import '../../../core/app_state.dart';
import '../../../l10n/l10n.dart';
import '../../../meeting/meeting_store.dart';
import '../../design/ui_style.dart';
import '../../feature_hints.dart';
import '../../onboarding_screen.dart';
import 'app_picker_dialogs.dart' show LanguageDialog, themeName;
import 'dialog_service.dart';

/// One row of the settings: an icon, its name, and the value or control.
class SettingTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final int titleLines;
  final ThemeColors c;
  final Widget? trailing;
  final Widget? bottom;
  final VoidCallback? onTap;

  const SettingTile({
    super.key,
    required this.icon,
    required this.title,
    this.titleLines = 1,
    required this.c,
    this.trailing,
    this.bottom,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final style = UiType.body(
      c.text,
      size: 15.5,
      weight: FontWeight.w500,
      height: 1.35,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 42),
              child: Row(
                children: [
                  Icon(icon, size: 23, color: c.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: titleLines > 1
                        ? Text(title, maxLines: titleLines, style: style)
                        : FittedBox(
                            // One word cannot wrap, so it shrinks instead.
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(title, maxLines: 1, style: style),
                          ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 12),
                    trailing!,
                  ],
                ],
              ),
            ),
            // The slider brings a tall touch area of its own.
            if (bottom != null) SizedBox(height: 34, child: bottom),
          ],
        ),
      ),
    );
  }
}

class QuranDownloadTile extends StatelessWidget {
  static final Listenable _downloadListenable = Listenable.merge([
    QuranDownloadService.instance.isDownloading,
    QuranDownloadService.instance.progress,
  ]);

  final ThemeColors c;
  final bool isDark;

  const QuranDownloadTile({super.key, required this.c, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _downloadListenable,
      builder: (context, _) {
        final isDownloading = QuranDownloadService.instance.isDownloading.value;
        final progress = QuranDownloadService.instance.progress.value;
        final percent = (progress * 100).toInt();
        final l10n = context.l10n;

        return SettingTile(
          icon: Icons.headphones_outlined,
          title: l10n.settingsDownload,
          c: c,
          onTap: () {
            unawaited(FeatureHints.instance.used(FeatureHint.download));
            unawaited(AudioDownloadDialog.show(context));
          },
          trailing: isDownloading
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.digits(l10n.percent(percent)),
                      style: UiType.number(
                        c.primary,
                        size: 14,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.6,
                        value: progress.clamp(0.0, 1.0),
                        color: c.primary,
                        backgroundColor: c.primary.withValues(alpha: 0.18),
                      ),
                    ),
                  ],
                )
              : const UiChevron(),
        );
      },
    );
  }
}

class SettingsPage extends StatefulWidget {
  final double bottomPadding;

  const SettingsPage({super.key, this.bottomPadding = 16});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final Listenable _listenable = Listenable.merge([
    AppState.instance.themeAndLanguageListenable,
    MeetingStore.instance,
  ]);

  @override
  void initState() {
    super.initState();
    unawaited(MeetingStore.instance.load());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final app = AppState.instance;
        final c = app.colors;
        final l10n = context.l10n;
        final isDark = app.isDarkMode;
        final groups = _buildGroups(context, c, l10n, isDark, app);
        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.only(bottom: widget.bottomPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final group in groups) _SettingsCard(group, c, isDark),
              _SettingsCard([_buildTelegramTile(c, l10n)], c, isDark),
              _buildBottomLabels(context, c, l10n),
            ],
          ),
        );
      },
    );
  }

  /// What is chosen now, on a row that opens the choices.
  static Widget _value(String text, ThemeColors c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(text, maxLines: 1, style: UiType.body(c.textSecondary, size: 14.5)),
      const SizedBox(width: 2),
      const UiChevron(),
    ],
  );

  /// The rows, one card for each group.
  List<List<Widget>> _buildGroups(
    BuildContext context,
    ThemeColors c,
    AppLocalizations l10n,
    bool isDark,
    AppState app,
  ) {
    final store = MeetingStore.instance;
    return [
      [
        SettingTile(
          icon: Icons.mic_off_outlined,
          title: l10n.settingsJoinMuted,
          titleLines: 2,
          c: c,
          onTap: () => unawaited(store.setJoinMuted(!store.joinMuted)),
          trailing: Switch.adaptive(
            value: store.joinMuted,
            activeTrackColor: c.primary,
            onChanged: (v) => unawaited(store.setJoinMuted(v)),
          ),
        ),
        SettingTile(
          icon: Icons.videocam_outlined,
          title: l10n.settingsJoinCamera,
          titleLines: 2,
          c: c,
          onTap: () =>
              unawaited(store.setJoinWithCamera(!store.joinWithCamera)),
          trailing: Switch.adaptive(
            value: store.joinWithCamera,
            activeTrackColor: c.primary,
            onChanged: (v) => unawaited(store.setJoinWithCamera(v)),
          ),
        ),
      ],
      [
        SettingTile(
          icon: Icons.palette_outlined,
          title: l10n.settingsTheme,
          c: c,
          onTap: () => DialogService.showThemeSelection(
            context,
            onThemeSelected: () {},
            barrierDismissible: true,
            allowDone: true,
          ),
          trailing: _value(themeName(l10n, app.theme), c),
        ),
        SettingTile(
          icon: Icons.language_rounded,
          title: l10n.settingsLanguage,
          c: c,
          onTap: () => LanguageDialog.show(context),
          trailing: _value(app.lang.nativeName, c),
        ),
        // A browser cannot keep the recordings.
        if (!kIsWeb) QuranDownloadTile(c: c, isDark: isDark),
      ],
    ];
  }

  Widget _buildTelegramTile(ThemeColors c, AppLocalizations l10n) =>
      SettingTile(
        icon: Icons.telegram,
        title: l10n.settingsTelegram,
        titleLines: 2,
        c: c,
        onTap: () async {
          final uri = Uri.parse('https://t.me/AlQuranElMageed');
          try {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          } catch (_) {}
        },
        trailing: UiMirrorInRtl(
          child: Icon(Icons.arrow_outward_rounded, size: 19, color: c.muted),
        ),
      );

  Widget _bottomLabel(
    BuildContext context,
    ThemeColors c, {
    required IconData icon,
    required String text,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(UiRadius.xs),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: c.textSecondary),
              const SizedBox(width: 4),
              Text(text, style: UiType.body(c.textSecondary, size: 13.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomLabels(
    BuildContext context,
    ThemeColors c,
    AppLocalizations l10n,
  ) {
    final app = AppState.instance;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            _bottomLabel(
              context,
              c,
              icon: Icons.help_outline_rounded,
              text: l10n.guideTitle,
              onTap: () {
                final rootCtx = Navigator.of(
                  context,
                  rootNavigator: true,
                ).context;
                Navigator.of(context).pop();
                if (rootCtx.mounted) {
                  unawaited(FeatureGuideSheet.show(rootCtx));
                }
              },
            ),
            Container(
              width: 3,
              height: 3,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: c.textSecondary.withValues(alpha: 0.35),
                shape: BoxShape.circle,
              ),
            ),
            _bottomLabel(
              context,
              c,
              icon: Icons.refresh_rounded,
              text: l10n.settingsReset,
              onTap: () async {
                final prefs = await SharedPreferences.getInstance();
                const settingsKeys = [
                  'lang',
                  'app_mode',
                  'tajweed_click_count',
                  'has_clicked_tajweed_word',
                  'theme',
                  'blurMode',
                  'tajweed_check_madd',
                  'tajweed_check_tashkeel',
                  'tajweed_check_ghunnah',
                  'tajweed_check_shaddah',
                  'tajweed_check_qalqalah',
                  'tajweed_check_letter_swap',
                  'tajweed_check_plain_letters',
                  AppState.strictMatchingKey,
                  AppState.teacherKey,
                  'seen_banner_ids',
                  OnboardingScreen.doneKey,
                ];
                for (final key in settingsKeys) {
                  await prefs.remove(key);
                }
                await FeatureHints.instance.reset();
                await DockLabels.instance.reset();
                await app.load();
                if (!context.mounted) return;
                final navigator = Navigator.of(context)..pop();
                app.showSettingsResetBanner();
                if (navigator.mounted) {
                  await OnboardingScreen.showIfNeeded(navigator.context);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// A group of rows on one card, with a hairline between them.
class _SettingsCard extends StatelessWidget {
  final List<Widget> rows;
  final ThemeColors c;
  final bool isDark;

  const _SettingsCard(this.rows, this.c, this.isDark);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    child: Material(
      color: UiFill.card(c, isDark),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiRadius.card),
        side: BorderSide(color: UiFill.line(c, isDark)),
      ),
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const UiDivider(indent: 51, endIndent: 14),
            row,
          ],
        ],
      ),
    ),
  );
}

class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return AppBottomSheet(
      maxHeightFactor: 0.78,
      headerBuilder: (context, c, isDark) =>
          AppSheetHeader(title: context.l10n.dockSettings),
      child: const SettingsPage(),
    );
  }
}
