import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quran_tarteel/quran_tarteel.dart';

import '../core/highlighting_controller.dart';
import '../audio/quran_timing_service.dart';
import '../audio/quran_audio_service.dart';
import '../audio/quran_download_service.dart';
import '../core/platform_utils.dart';
import 'design/ui_style.dart';
import 'feature_hints.dart';
import 'widgets/dialogs/dialog_service.dart';
import 'widgets/dialogs/voice_search_dialog.dart';
import '../core/app_state.dart';
import '../l10n/l10n.dart';
import 'widgets/engine_loading_bar.dart';
import 'widgets/mic_bar.dart';
import '../mushaf/mushaf_view.dart';
import '../maglis/maglis.dart';
import 'zoom/zoom_session_sheets.dart';

/// Main interactive vector Mushaf screen with the unified meeting action bar
/// and voice search support.
class TrackingScreen extends StatefulWidget {
  final HighlightingController controller;
  final QuranRepository repository;

  /// Whether a recitation can be recognised on this device. Without that there
  /// is only the Mushaf, which still shows what others recite in a meeting.
  final bool canRecite;
  final bool isRecording;
  final bool isVoiceSearching;
  final VoidCallback onToggleRecord;
  final VoidCallback onVoiceSearchToggle;
  final VoidCallback onVoiceSearchCancel;
  final void Function(int surah, int ayah) onReciteAgain;
  final bool isLoadingEngine;
  final ValueListenable<bool>? isVoiceSearchLoading;
  final ValueListenable<VoiceSearchResult?>? voiceSearchResultNotifier;
  final void Function(int surah, int ayah)? onSelectVoiceCandidate;
  final ValueChanged<bool>? onVoiceSearchHoldChanged;
  final VoidCallback onClearBuffer;

  const TrackingScreen({
    super.key,
    required this.controller,
    required this.repository,
    this.canRecite = true,
    required this.isRecording,
    required this.isVoiceSearching,
    this.voiceSearchResultNotifier,
    this.onSelectVoiceCandidate,
    this.onVoiceSearchHoldChanged,
    required this.onToggleRecord,
    required this.onVoiceSearchToggle,
    required this.onVoiceSearchCancel,
    required this.onReciteAgain,
    this.isLoadingEngine = false,
    this.isVoiceSearchLoading,
    required this.onClearBuffer,
  });

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _lifecycleChannel = MethodChannel(
    'com.recitequran.app/audio_lifecycle',
  );

  late final ValueNotifier<int> _surahNotifier;
  late final ValueNotifier<bool> _isRecordingNotifier;
  late Widget _mushafView;

  int? _lastAyah;
  int? _lastSurah;
  bool _isVoiceSearchDialogOpen = false;
  late final Listenable _screenThemeLanguageListenable;
  late final Listenable _bottomBarListenable;
  late final Listenable _downloadPillListenable;

  @override
  void initState() {
    super.initState();
    FeatureHints.instance.actions = _hintActions;
    final app = AppState.instance;
    _surahNotifier = ValueNotifier<int>(_effectiveSurah);
    _isRecordingNotifier = ValueNotifier<bool>(widget.isRecording);
    _mushafView = _buildMushafView();
    _screenThemeLanguageListenable = app.themeAndLanguageListenable;
    _bottomBarListenable = Listenable.merge([
      app.themeAndLanguageListenable,
      app.blurModeNotifier,
      app.modeNotifier,
      _surahNotifier,
      MaglisController.instance.sessionListenable,
    ]);
    _downloadPillListenable = Listenable.merge([
      QuranDownloadService.instance.isDownloading,
      QuranDownloadService.instance.isMinimized,
      QuranDownloadService.instance.progress,
    ]);
    if (!PlatformCapabilities.isWeb) {
      WidgetsBinding.instance.addObserver(this);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    widget.controller.addListener(_onControllerUpdate);
    widget.controller.activeAyah.addListener(_onActiveAyahChanged);
    AppState.instance.currentMushafPage.addListener(_onMushafPageChanged);

    unawaited(
      QuranTimingService.instance.ensureSurahLoaded(
        widget.controller.targetSurah,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (PlatformCapabilities.isWeb) return;

    final bool isDesktop = PlatformCapabilities.isDesktop;

    if (state == AppLifecycleState.detached) {
      AppState.instance.saveMushafPage(
        AppState.instance.currentMushafPage.value,
      );
      QuranAudioService.instance.stop();
      return;
    }

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      AppState.instance.saveMushafPage(
        AppState.instance.currentMushafPage.value,
      );
    }

    if (!isDesktop) {
      if (state == AppLifecycleState.resumed) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden) {
        if (widget.isRecording || QuranAudioService.instance.isSingleWordMode) {
          QuranAudioService.instance.stop();
        } else if (state == AppLifecycleState.paused) {
          if (defaultTargetPlatform == TargetPlatform.android) {
            unawaited(_checkAndStopAudioIfMinimized());
          } else if (defaultTargetPlatform != TargetPlatform.iOS) {
            QuranAudioService.instance.stop();
          }
        }
      }
    }
  }

  Future<void> _checkAndStopAudioIfMinimized() async {
    try {
      final isOffOrLocked =
          await _lifecycleChannel.invokeMethod<bool>('isScreenOffOrLocked') ??
          false;
      if (!isOffOrLocked) {
        await QuranAudioService.instance.stop();
      }
    } catch (_) {
      await QuranAudioService.instance.stop();
    }
  }

  @override
  void dispose() {
    FeatureHints.instance.actions = const {};
    QuranAudioService.instance.stop();
    if (!PlatformCapabilities.isWeb) {
      WidgetsBinding.instance.removeObserver(this);
    }
    widget.controller.removeListener(_onControllerUpdate);
    widget.controller.activeAyah.removeListener(_onActiveAyahChanged);
    AppState.instance.currentMushafPage.removeListener(_onMushafPageChanged);
    _isRecordingNotifier.dispose();
    _surahNotifier.dispose();
    super.dispose();
  }

  Widget _buildMushafView() {
    return MushafView(
      key: const ValueKey('mushaf_view_main'),
      controller: widget.controller,
      isRecording: widget.isRecording,
      isRecordingListenable: _isRecordingNotifier,
    );
  }

  @override
  void didUpdateWidget(TrackingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.canRecite != oldWidget.canRecite) {
      FeatureHints.instance.actions = _hintActions;
    }
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_onControllerUpdate);
      oldWidget.controller.activeAyah.removeListener(_onActiveAyahChanged);
      widget.controller.addListener(_onControllerUpdate);
      widget.controller.activeAyah.addListener(_onActiveAyahChanged);
      _surahNotifier.value = widget.controller.targetSurah;
      _mushafView = _buildMushafView();
    }
    if (widget.isRecording != oldWidget.isRecording) {
      _isRecordingNotifier.value = widget.isRecording;
    }
    if (widget.isRecording && !oldWidget.isRecording) {
      // Not while building: the banner is shown above this screen.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppState.instance.dismissBanner(),
      );
      final int targetAyah = widget.controller.activeAyah.value ?? 1;
      _lastAyah = targetAyah;
      unawaited(FeatureHints.instance.used(FeatureHint.recite));
      if (MaglisController.instance.inSession) {
        unawaited(FeatureHints.instance.used(FeatureHint.takeTurn));
      }
    }

    if (widget.isVoiceSearching && !oldWidget.isVoiceSearching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isVoiceSearchDialogOpen || !widget.isVoiceSearching) {
          return;
        }
        _isVoiceSearchDialogOpen = true;
        DialogService.showVoiceSearch(
          context,
          onStop: widget.onVoiceSearchToggle,
          isLoading: widget.isVoiceSearchLoading,
          searchResultNotifier: widget.voiceSearchResultNotifier,
          onSelectCandidate: widget.onSelectVoiceCandidate,
          onHoldChanged: widget.onVoiceSearchHoldChanged,
        ).then((hasChosen) {
          _isVoiceSearchDialogOpen = false;
          // Nobody sees the search any more, so the microphone must not go on.
          if (hasChosen == null && mounted && widget.isVoiceSearching) {
            widget.onVoiceSearchCancel();
          }
        });
      });
    } else if (!widget.isVoiceSearching && oldWidget.isVoiceSearching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isVoiceSearchDialogOpen) {
          Navigator.of(context, rootNavigator: true).popUntil(
            (route) => route.settings.name != VoiceSearchDialog.routeName,
          );
        }
      });
    }
  }

  void _onControllerUpdate() {
    final newSurah = widget.controller.targetSurah;
    if (newSurah == _lastSurah) return;
    _lastSurah = newSurah;
    _lastAyah = null;
    _surahNotifier.value = newSurah;
  }

  void _onActiveAyahChanged() {
    if (QuranAudioService.instance.isSingleWordMode) return;

    final active = widget.controller.activeAyah.value;
    if (active != null && active != _lastAyah) {
      _lastAyah = active;
      AppState.instance.saveLastPosition(widget.controller.targetSurah, active);
    }
  }

  void _onMushafPageChanged() {
    final newSurah = _effectiveSurah;
    if (_surahNotifier.value != newSurah) {
      _surahNotifier.value = newSurah;
    }
  }

  int get _effectiveSurah {
    final page = AppState.instance.currentMushafPage.value;
    final activeAyah = widget.controller.activeAyah.value;
    final activeSurah = widget.controller.targetSurah;
    if (activeAyah != null &&
        MushafProvider.instance.isAyahOnPage(
          pageNumber: page,
          surah: activeSurah,
          ayah: activeAyah,
        )) {
      return activeSurah;
    }
    // With no ayah selected, a surah that was opened stays the current one
    // even where its page begins with the end of another.
    final shown = activeAyah == null
        ? MushafProvider.instance.surahShownOnPage(page, activeSurah)
        : MushafProvider.instance.getDominantSurahOnPage(page);
    if (shown != null) return shown;
    return widget.controller.targetSurah;
  }

  void _showSurahPicker() {
    DialogService.showSurahPicker(
      context,
      current: _effectiveSurah,
      isRecording: widget.isRecording,
      isVoiceSearching: widget.isVoiceSearching,
      onToggleRecord: widget.onToggleRecord,
      onVoiceSearchToggle: widget.canRecite
          ? widget.onVoiceSearchToggle
          : null,
      onPick: (n, {ayah}) async {
        unawaited(QuranAudioService.instance.stop());
        if (widget.isRecording) {
          widget.onToggleRecord();
        }
        if (Navigator.of(context).canPop()) {
          Navigator.pop(context);
        }
        if (!mounted) return;

        // Opening a surah selects nothing: that is up to a tap or a recitation.
        widget.controller.setCoordinate(
          n,
          ayah,
          preserveOtherSurahStates: true,
          clearTargetSurah: false,
        );
        MushafProvider.instance.syncPositionAndPage(n, ayah ?? 1);
        unawaited(QuranTimingService.instance.ensureSurahLoaded(n));

        _lastAyah = ayah;
      },
    );
  }

  void _openMeeting() {
    unawaited(FeatureHints.instance.used(FeatureHint.meeting));
    unawaited(DialogService.showMaglisEntry(context));
  }

  /// [about] is the hint it was opened from: the note itself, or its button.
  void _openTajweed([FeatureHint? about]) {
    final hints = FeatureHints.instance;
    about ??= hints.value;
    unawaited(hints.used(FeatureHint.tajweed));
    if (about == FeatureHint.teacher) unawaited(hints.used(about!));
    unawaited(DialogService.showTajweedSettings(context, about: about));
  }

  /// Features a hint can open directly.
  Map<FeatureHint, VoidCallback> get _hintActions => {
    if (widget.canRecite) ...{
      FeatureHint.recite: () => widget.onToggleRecord(),
      FeatureHint.voiceSearch: () => widget.onVoiceSearchToggle(),
      FeatureHint.tajweed: _openTajweed,
      FeatureHint.teacher: () => _openTajweed(FeatureHint.teacher),
    },
    FeatureHint.meeting: _openMeeting,
    FeatureHint.invite: _openMeeting,
    FeatureHint.download: () => unawaited(AudioDownloadDialog.show(context)),
    FeatureHint.hideVerses: AppState.instance.toggleBlurMode,
  };

  /// Asks before leaving, as the room does.
  void _askToLeave() {
    final maglis = MaglisController.instance;
    unawaited(
      ZoomEndLeaveSheet.show(
        context,
        onLeave: () => unawaited(_leaveBy(maglis.leaveSession)),
        onEndForAll: maglis.isHost
            ? () => unawaited(_leaveBy(maglis.endMeetingForAll))
            : null,
      ),
    );
  }

  Future<void> _leaveBy(Future<void> Function() leave) async {
    // It may have ended while the question was open.
    if (!MaglisController.instance.inSession) return;
    if (widget.isRecording) widget.onToggleRecord();
    await leave();
    AppState.instance.showBanner(
      AppBannerInfo(
        id: 'maglis_left',
        message: (l) => l.meetingYouLeft,
        icon: Icons.exit_to_app_rounded,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final bottom = padding.bottom;
    final app = AppState.instance;

    return ListenableBuilder(
      listenable: _screenThemeLanguageListenable,
      builder: (context, child) {
        final c = app.colors;
        final bool isEngineBusy = widget.isLoadingEngine;

        return Directionality(
          textDirection: app.lang.direction,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: c.bg,
            body: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(child: _mushafView),

                // Unified Meeting Mushaf Bottom Action Bar
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedBuilder(
                    animation: _bottomBarListenable,
                    builder: (context, _) {
                      final effectiveSurah = _effectiveSurah;
                      final surahName = context.l10n.surahName(effectiveSurah);
                      final maglis = MaglisController.instance;
                      final int peerCount = maglis.participantCount;

                      return BottomActionBar(
                        key: const ValueKey('unified_dock_bar'),
                        isRecording: widget.isRecording,
                        isLoadingEngine: widget.isLoadingEngine,
                        c: c,
                        reciteKey: !widget.canRecite
                            ? ReciteKey.none
                            : maglis.inSession
                            ? ReciteKey.besideMute
                            : ReciteKey.mic,
                        onMic: () {
                          app.dismissBanner();
                          if (widget.isVoiceSearching) {
                            widget.onVoiceSearchToggle();
                          } else {
                            widget.onToggleRecord();
                          }
                        },
                        isBlur: app.isBlurMode,
                        onToggleBlur: () {
                          unawaited(
                            FeatureHints.instance.used(FeatureHint.hideVerses),
                          );
                          app.toggleBlurMode();
                          if (!app.isBlurMode) {
                            app.dismissBanner();
                          }
                        },
                        isTajweed: app.currentMode == AppMode.tajweed,
                        onToggleTajweed: _openTajweed,
                        surahName: surahName,
                        onSurahTap: _showSurahPicker,
                        onReturnToMeeting: _openMeeting,
                        isInMaglis: maglis.inSession,
                        maglisRoomCode: maglis.roomCode,
                        maglisPeerCount: peerCount,
                        isRemoteReciting: maglis.isRemoteReciting,
                        onMaglisExitTap: _askToLeave,
                      );
                    },
                  ),
                ),

                // Steady Mushaf page-number badge
                const Positioned.fill(child: _MushafPageBadge()),

                // Floating Download Progress Pill (floats cleanly ABOVE dock)
                _buildMinimizedDownloadPill(c, app, bottom),

                if (isEngineBusy)
                  Positioned(
                    bottom:
                        bottom +
                        78 +
                        (DockLabels.instance.value ? DockLabels.lift : 0),
                    left: 16,
                    right: 16,
                    child: const Center(child: EngineLoadingBar()),
                  ),

                ValueListenableBuilder<bool>(
                  valueListenable: DockLabels.instance,
                  builder: (context, labels, _) => ListenableBuilder(
                    listenable: MaglisController.instance.sessionListenable,
                    builder: (context, _) {
                      final place = isEngineBusy
                          ? null
                          : widget.isRecording
                          ? HintPlace.reciting
                          : !MaglisController.instance.inSession
                          ? HintPlace.reading
                          : MaglisController.instance.participantCount > 1
                          ? HintPlace.meeting
                          : HintPlace.meetingAlone;
                      final double restBottom =
                          bottom + 78 + (labels ? DockLabels.lift : 0);
                      return widget.canRecite
                          ? FeatureHintCard(
                              place: place,
                              restBottom: restBottom,
                            )
                          : _HintsWithoutReciting(
                              place: place,
                              restBottom: restBottom,
                            );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Floating pill shown when Quran audio download is minimized.
  /// Positioned above [BottomActionBar] so it never overlaps the dock.
  Widget _buildMinimizedDownloadPill(
    ThemeColors c,
    AppState app,
    double bottom,
  ) {
    return Positioned(
      bottom: bottom + 78 + (DockLabels.instance.value ? DockLabels.lift : 0),
      left: 16,
      right: 16,
      child: ListenableBuilder(
        listenable: _downloadPillListenable,
        builder: (context, _) {
          final isDownloading =
              QuranDownloadService.instance.isDownloading.value;
          final isMinimized = QuranDownloadService.instance.isMinimized.value;
          if (!isDownloading || !isMinimized) {
            return const SizedBox.shrink();
          }

          final progress = QuranDownloadService.instance.progress.value;
          final percent = (progress * 100).toInt();
          final isDark = app.isDarkMode;

          return Center(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(UiRadius.button),
                onTap: () => AudioDownloadDialog.show(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  decoration: UiFill.note(c, isDark),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          value: progress.clamp(0.0, 1.0),
                          valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          context.l10n.digits(
                            context.l10n.downloadPill(percent),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiType.display(c.text, size: 13),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.open_in_full_rounded,
                        size: 14,
                        color: c.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The hints of a device that cannot recognise a recitation: those that are not
/// about reciting. [FeatureHints] itself knows only one order for everyone, so
/// each of them is suggested to it before it chooses.
class _HintsWithoutReciting extends StatefulWidget {
  final HintPlace? place;
  final double restBottom;

  const _HintsWithoutReciting({required this.place, required this.restBottom});

  @override
  State<_HintsWithoutReciting> createState() => _HintsWithoutRecitingState();
}

class _HintsWithoutRecitingState extends State<_HintsWithoutReciting> {
  static const Map<HintPlace, List<FeatureHint>> _left = {
    HintPlace.reading: [
      FeatureHint.playAyah,
      FeatureHint.playWord,
      FeatureHint.meeting,
    ],
    HintPlace.meetingAlone: [FeatureHint.invite],
  };

  final FeatureHints _hints = FeatureHints.instance;
  late final Listenable _changes = Listenable.merge([
    _hints,
    _hints.progress,
    _hints.suggested,
  ]);
  FeatureHint? _next;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_choose);
    unawaited(_hints.ensureLoaded().then((_) => _choose()));
  }

  @override
  void didUpdateWidget(_HintsWithoutReciting old) {
    super.didUpdateWidget(old);
    if (old.place == widget.place) return;
    // Notifying during build is not allowed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _hints.dismiss();
      _choose();
    });
  }

  @override
  void dispose() {
    _changes.removeListener(_choose);
    super.dispose();
  }

  void _choose() {
    if (!mounted) return;
    final next = _left[widget.place]?.where(_hints.isNeeded).firstOrNull;
    if (next != _next) setState(() => _next = next);
    if (next != null && _hints.value == null) _hints.suggest(next);
  }

  @override
  Widget build(BuildContext context) => _next == null
      ? const SizedBox.shrink()
      : FeatureHintCard(place: widget.place, restBottom: widget.restBottom);
}

class _MushafPageBadge extends StatelessWidget {
  /// The number stands right on the bottom bar, below the last line of the page.
  static const double _bottom = 58.5;

  /// How much the bar grows when it shows its labels.
  static const double _labelGrowth = 6;

  const _MushafPageBadge();

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final padding = MediaQuery.paddingOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final double safeTop = math.max(padding.top, viewPadding.top);
    final double safeBottom = math.max(padding.bottom, viewPadding.bottom);
    final double safeLeft = math.max(padding.left, viewPadding.left);
    final double topPadding = safeTop > 0 ? safeTop + 4.0 : 8.0;
    final double bottomPadding = safeBottom + 74.0;
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final Size screen = MediaQuery.sizeOf(context);
    final double usableHeight = math.max(
      0.0,
      screen.height - topPadding - bottomPadding,
    );
    final Size pageSize = MushafView.pageSize(
      Size(screen.width, usableHeight),
      MediaQuery.orientationOf(context),
    );
    final double pageLabelLeft = screen.width > pageSize.width
        ? ((screen.width - pageSize.width) / 2 + 16.0)
        : (safeLeft + 16.0);

    final Widget number = ValueListenableBuilder<int>(
      valueListenable: app.currentMushafPage,
      builder: (context, currentPage, _) {
        final int page = currentPage > 0 ? currentPage : 1;
        return Text(
          QuranTypography.toArabicDigits(page),
          textDirection: TextDirection.rtl,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: UiFont.display,
            fontFamilyFallback: UiFont.fallback,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: c.textSecondary,
            height: 1.0,
          ),
        );
      },
    );

    // The lines of a page that scrolls pass behind the number.
    final Widget label = pageSize.height > usableHeight
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(UiRadius.pill),
              boxShadow: [BoxShadow(color: c.bg, spreadRadius: 5)],
            ),
            child: number,
          )
        : number;

    final Widget badge = ValueListenableBuilder<bool>(
      valueListenable: DockLabels.instance,
      child: label,
      builder: (context, labels, child) => TweenAnimationBuilder<double>(
        tween: Tween<double>(end: labels ? -_labelGrowth : 0.0),
        duration: reduceMotion ? Duration.zero : UiMotion.slow,
        curve: Curves.easeInOutCubic,
        builder: (context, dy, child) =>
            Transform.translate(offset: Offset(0, dy), child: child),
        child: child,
      ),
    );

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: pageLabelLeft,
            bottom: safeBottom + _bottom,
            child: badge,
          ),
        ],
      ),
    );
  }
}
