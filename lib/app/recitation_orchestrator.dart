import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:quran_tarteel/quran_tarteel.dart';

import '../core/app_audio_processor.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../core/maglis_link_service.dart';
import '../core/mistake_log.dart';
import '../core/platform_utils.dart';
import '../engine/recitation_engine.dart';
import '../l10n/l10n.dart';
import '../maglis/maglis.dart';
import '../meeting/meeting_store.dart';
import '../mushaf/mushaf_view.dart';
import '../mushaf/web/mushaf_web_storage.dart'
    if (dart.library.js_interop) '../mushaf/web/mushaf_web_storage_web.dart';
import '../ui/feature_hints.dart';
import '../ui/onboarding_screen.dart';
import '../ui/design/ui_style.dart';
import '../ui/design/system_bars.dart';
import '../ui/splash_screen.dart';
import '../ui/tracking_screen.dart';
import '../ui/widgets/app_banner.dart';
import '../ui/widgets/dialogs/dialog_service.dart';
import '../ui/zoom/meeting_strip.dart';
import '../ui/zoom/room_door.dart';
import '../ui/zoom/zoom_home_screen.dart';
import '../ui/zoom/zoom_session_screen.dart';
import 'hands_free_mode.dart';
import 'maglis_broadcaster.dart';

enum _AppSurface { home, session, mushaf }

/// The conductor — owns the ASR engine, audio processor, and controller.
/// Manages the full lifecycle of a recording session.
class RecitationOrchestrator extends StatefulWidget {
  /// Stands in for the real engines.
  @visibleForTesting
  final RecitationEngine Function(TrackerConfig config, bool isTajweed)?
  engineFactory;

  const RecitationOrchestrator({super.key, this.engineFactory});

  @override
  State<RecitationOrchestrator> createState() => _RecitationOrchestratorState();
}

class _RecitationOrchestratorState extends State<RecitationOrchestrator>
    with WidgetsBindingObserver {
  static void _log(String tag, String message) {
    if (kDebugMode) {
      debugPrint('[$tag] $message');
    }
  }

  static const String _quranLabKeyMobile = String.fromEnvironment(
    'QURANLAB_KEY',
  );
  // Quran Lab serves the published key only to builds signed for the store, so
  // debug and profile builds on a phone carry the app's development key.
  static const String _quranLabKeyDev = kReleaseMode
      ? ''
      : String.fromEnvironment('QURANLAB_KEY_DEV');
  static const String _quranLabKeyDesktop = String.fromEnvironment(
    'QURANLAB_KEY_DESKTOP',
  );
  static const String _quranLabKeyWeb = String.fromEnvironment(
    'QURANLAB_KEY_WEB',
  );
  static const bool _quranLabSample = bool.fromEnvironment('QURANLAB_SAMPLE');

  static String get _quranLabKey {
    if (PlatformCapabilities.isWindows && _quranLabKeyDesktop.isNotEmpty) {
      return _quranLabKeyDesktop;
    }
    if (PlatformCapabilities.isWeb && _quranLabKeyWeb.isNotEmpty) {
      return _quranLabKeyWeb;
    }
    if (PlatformCapabilities.isMobile && _quranLabKeyDev.isNotEmpty) {
      return _quranLabKeyDev;
    }
    return _quranLabKeyMobile;
  }

  final AppAudioProcessor _audio = AppAudioProcessor(
    onAfterStop: () {
      if (MaglisController.instance.inSession &&
          !MaglisController.instance.isLeaving) {
        unawaited(MaglisPlatform.applyPreferredSpeaker());
        unawaited(MaglisPlatform.startBackgroundCallService());
      }
    },
  );

  final QuranRepository _repo = BackgroundQuranRepository();

  /// Follows the recitation. There is none before the Mushaf is opened, and none
  /// after the meeting: [_startMushaf] and [_ensureEngineReady] make it, and
  /// [_killEngine] ends it for good.
  RecitationEngine? _engine;
  final List<StreamSubscription<Object?>> _engineSubs = [];
  Future<bool>? _engineInitAttempt;

  /// The start of the engine that is running, if one is.
  Object? _warmUp;

  /// The Mushaf was opened, and the meeting it was opened in goes on. Without
  /// that there is no page in memory, and no engine.
  bool _isMushafOn = false;

  /// Somebody recited while there was no Mushaf to follow them, so it opens
  /// where they are.
  bool _opensAtReciter = false;
  bool _isDownloadingModel = false;
  bool _purgeModel = false;
  final ValueNotifier<bool> _voiceSearchLoadingNotifier = ValueNotifier(false);
  final ValueNotifier<VoiceSearchResult?> _voiceSearchResultNotifier =
      ValueNotifier(null);

  HighlightingController? _ctrl;
  MaglisBroadcaster? _maglisBroadcaster;
  HandsFreeMode? _handsFree;
  int? _lastAdvancedSurah;
  bool _clearOnFirstPageAnchor = false;

  bool _isInit = true;
  bool _isRecording = false;
  _AppSurface _surface = _AppSurface.home;
  String? _pendingJoinCode;

  /// How long a page has to stay open before the others hear of it.
  static const Duration _pageDelay = Duration(milliseconds: 400);
  Timer? _pageNewsTimer;
  bool _wasInSession = false;

  /// The user pressed Stop and nothing else since: the last words of the take
  /// may still be on their way.
  bool _isFinishingTake = false;
  Object? _initError;
  bool _isToggling = false; // Prevents double-tap hardware crashes
  bool _isStartingRecording = false;
  bool _recordCancelRequested = false;
  bool _isEngineLoading =
      false; // Tracks if ASR is compiling/extracting when user presses record
  bool _isVoiceSearching = false;
  bool _isVoiceSearchPaused = false;
  bool _voiceSearchCancelRequested = false;
  String _voiceSearchAsrText = '';
  final MaglisLifecycle _maglisLifecycle = MaglisLifecycle();

  /// Nobody sees the app: a phone gives it no microphone, and a take that got
  /// ready meanwhile must not begin.
  bool get _isInBackground =>
      PlatformCapabilities.isMobile &&
      switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.hidden ||
        AppLifecycleState.paused ||
        AppLifecycleState.detached => true,
        _ => false,
      };

  Future<bool> _checkHasInternet() async {
    try {
      final results = await Connectivity().checkConnectivity();
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  bool get _isEngineConfigured =>
      widget.engineFactory != null ||
      (PlatformCapabilities.hasMainEngine && _quranLabKey.trim().isNotEmpty);

  /// The engine found that it cannot run on this device.
  bool _isEngineUnsupported = false;

  /// Without this no hint speaks of reciting, and the record button says why it
  /// cannot record.
  bool get _canRecite => _isEngineConfigured && !_isEngineUnsupported;

  static bool _isLifecycleError(Object err) =>
      (err is TajweedError &&
          (err.code == TajweedErrorCode.cancelled ||
              err.code == TajweedErrorCode.sessionOpen ||
              err.code == TajweedErrorCode.sessionClosed)) ||
      (err is QuranTarteelException &&
          err.code == QuranTarteelErrorCode.disposed);

  static bool _isDamagedModelError(Object err) =>
      err is TajweedError &&
      (err.code == TajweedErrorCode.checksumMismatch ||
          err.code == TajweedErrorCode.modelInvalid ||
          err.code == TajweedErrorCode.signatureInvalid ||
          err.code == TajweedErrorCode.modelMissing);

  /// What an error says about the next attempt.
  void _learnFrom(Object err) {
    if (_isDamagedModelError(err)) _purgeModel = true;
    if (err is TajweedError &&
        err.code == TajweedErrorCode.runtimeUnsupported) {
      _isEngineUnsupported = true;
      if (mounted) setState(() {});
    }
  }

  void _showPrimaryError(Object err) {
    if (err is TajweedError) {
      AppState.instance.showSdkErrorBanner(err);
    } else if (err is QuranDataException) {
      AppState.instance.showAppFilesErrorBanner();
    } else {
      AppState.instance.showEngineSetupErrorBanner();
    }
  }

  @override
  void initState() {
    super.initState();
    MaglisLinkService.instance.init();
    unawaited(
      MeetingStore.instance.load().then((_) {
        final name = MeetingStore.instance.displayName;
        if (name.isNotEmpty) {
          MaglisController.instance.setLocalDisplayName(name);
        }
      }),
    );
    WidgetsBinding.instance.addObserver(this);
    AppState.instance.canCheckQalqalah = () =>
        _engine?.canCheckQalqalah ?? true;
    AppState.instance.tajweedConfigNotifier.addListener(
      _onTajweedConfigChanged,
    );
    AppState.instance.matchingStrictnessNotifier.addListener(
      _onMatchingStrictnessChanged,
    );
    AppState.instance.modeNotifier.addListener(_onAppModeChanged);
    initModelDownloadTracker();
    onPageClosed(() {
      MaglisController.instance.sayGoodbye();
      unawaited(MaglisController.instance.leaveSession());
    });
    AppState.isMaglisSessionActive = () => MaglisController.instance.inSession;
    AppState.canRecite = () => _canRecite;
    MaglisController.instance.followsScreen = true;
    MaglisController.instance.onPersonJoined = _onPersonJoined;
    MaglisController.instance.onPersonLeft = _onPersonLeft;
    MaglisController.instance.onEndedByHost = () =>
        AppState.instance.showBanner(
          AppBannerInfo(
            id: 'maglis_ended',
            message: (l) => l.roomEndedByHost,
            icon: Icons.call_end_rounded,
            customDuration: const Duration(seconds: 4),
          ),
        );
    MaglisController.instance.onMutedByHost = () =>
        AppState.instance.showBanner(
          AppBannerInfo(
            id: 'maglis_muted',
            message: (l) => l.roomMutedByHost,
            icon: Icons.mic_off_rounded,
            customDuration: const Duration(seconds: 4),
          ),
        );
    MaglisController.instance.sessionListenable.addListener(_onSessionChanged);
    AppState.instance.currentMushafPage.addListener(_onPageTurned);
    MaglisController.instance.onRemoved =
        AppState.instance.showMaglisRemovedBanner;
    MaglisFriends.instance
      ..onJoin = _joinFriend
      ..onAdded = ((friend) => _tellAbout(
        friend,
        Icons.how_to_reg_rounded,
        (l, name) => l.friendAdded(name),
      ))
      ..onCallEnded = (friend, reason) => _tellAbout(
        friend,
        Icons.call_end_rounded,
        (l, name) => switch (reason) {
          FriendCallEnd.noAnswer => l.friendNoAnswer(name),
          FriendCallEnd.declined => l.friendDeclined(name),
          FriendCallEnd.busy => l.friendBusy(name),
          FriendCallEnd.full => l.meetingFullMax,
          FriendCallEnd.failed => l.meetingJoinFailed,
        },
      );
    unawaited(MaglisFriends.instance.start());
    MaglisController.instance.onJoinRequest = () =>
        unawaited(HapticFeedback.mediumImpact());
    MaglisController.instance.onFindPage =
        MushafProvider.instance.getPageForAyah;
    MaglisController.instance.onPrepareSession = () async {
      await ensureQuranRepositoryLoaded(_repo);
      QuranWordId.load(_repo);
    };
    MaglisController.instance.onGetJudgedWords = () =>
        _ctrl?.judgedWords() ?? const [];

    MaglisController.instance.onRemoteRecitationProgress = (packet) {
      if (!mounted) return;
      if (packet.isActive == true && !MushafProvider.instance.isReady) {
        _opensAtReciter = true;
      }
      _ctrl?.applyPacket(packet);
    };
    // The Mushaf turns to it, now or once it is opened.
    MaglisController.instance.onSyncMushafUI = (page, _, _) {
      _opensAtReciter = false;
      unawaited(AppState.instance.saveMushafPage(page));
    };

    MaglisController.instance.onRemoteFloorClaimed = (surah, ayah) {
      if (mounted && _ctrl != null) {
        _isFinishingTake = false;
        _maglisBroadcaster?.flush();
        _handsFree!.apply(() {
          _ctrl!.setCoordinate(
            surah,
            ayah,
            preserveOtherSurahStates: true,
            clearTargetSurah: false,
          );
          _stopRecordingForRemoteClaim();
        });
      }
    };

    MaglisController.instance.onBeforeSessionDisposed = () async {
      if (!mounted) return;
      if (_isVoiceSearching) await _stopVoiceSearch(isCancelled: true);
      if (_isRecording) await _abortTake();
    };
    MaglisController.instance.onSessionEnded = () {
      _maglisLifecycle.reset();
      if (_isRecording) unawaited(_abortTake());
      _killEngine();
      if (!mounted) return;
      // The page somebody still reads goes with the Mushaf, once it is closed.
      if (_surface == _AppSurface.mushaf) return setState(() {});
      if (_surface == _AppSurface.session) {
        _closeRoomSheets();
        _open(_AppSurface.home);
      }
      _stopMushaf();
    };
    MaglisLinkService.instance.onJoinCodeRequested = (code) {
      if (!mounted) return;
      if (_surface == _AppSurface.session) _closeRoomSheets();
      setState(() => _pendingJoinCode = code);
      _open(_AppSurface.home);
    };
    DialogService.onOpenMeeting = ({String? initialCode}) {
      if (!mounted) return;
      if (initialCode != null) setState(() => _pendingJoinCode = initialCode);
      _open(
        initialCode == null && MaglisController.instance.inSession
            ? _AppSurface.session
            : _AppSurface.home,
      );
    };

    _init();
    // Defer update check so startup UI settles cleanly.
    Future.delayed(const Duration(seconds: 15), _checkForUpdates);

    if (PlatformCapabilities.supportsHighRefreshRate) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          await FlutterDisplayMode.setHighRefreshRate();
        } catch (e) {
          _log('DisplayMode', 'Failed to set high refresh rate: $e');
        }
      });
    }
  }

  // ── The engines ──────────────────────────────────────────────────────────

  RecitationEngine _createEngine() {
    final app = AppState.instance;
    final bool isTajweed = app.currentMode == AppMode.tajweed;
    final engine =
        widget.engineFactory?.call(app.trackerConfig, isTajweed) ??
        TarteelRecitationEngine(
          repository: _repo,
          apiKey: _quranLabKey,
          clientOptions: TajweedClientOptions(
            appId: PlatformCapabilities.isWindows
                ? 'com.recitequran.app'
                : null,
          ),
          initialConfig: app.trackerConfig,
          initialTajweed: isTajweed,
          ignoreSearchPrefixes: const ['ءaعuuذuبiلaaهiمiنaشaيطaaنiرaجiiم'],
        );
    _engineSubs.addAll([
      engine.onEngineError.listen((err) {
        if (!mounted || _isLifecycleError(err)) return;
        _learnFrom(err);
        _resetActiveCaptureOnEngineError();
        _showPrimaryError(err);
      }),
      engine.onSearchLoadingChanged.listen(
        (loading) => _voiceSearchLoadingNotifier.value = loading,
      ),
      engine.onSearchResult.listen(
        (result) => _voiceSearchResultNotifier.value = result,
      ),
      engine.onRecitationEvent.listen(_onRecitationEvent),
      engine.onPageAnchored.listen(_onPageAnchored),
      engine.onTranscript.listen((heard) => _searchFor(engine, heard)),
    ]);
    return engine;
  }

  /// Looks up what a voice search has heard so far, and ends it at a match or
  /// when the voice falls silent without one.
  void _searchFor(RecitationEngine engine, Transcript heard) {
    if (!_isVoiceSearching || _isVoiceSearchPaused || !mounted) return;
    _voiceSearchAsrText = heard.text;
    unawaited(
      engine.processRealtimeSearch(heard.text).then((target) {
        if (!identical(engine, _engine)) return;
        if (target != null) {
          unawaited(_stopVoiceSearch(precalculatedTarget: target));
        } else if (heard.isFinal && _isVoiceSearching) {
          final current = engine.currentSearchResult;
          if (current == null || current.candidates.isEmpty) {
            _log(
              'VoiceSearch',
              'Auto-stopping on VAD endpoint (no matches found)',
            );
            unawaited(_stopVoiceSearch());
          }
        }
      }),
    );
  }

  /// Ends the engine and frees its model. What was starting with it notices by
  /// itself, and the next start makes a new one.
  void _killEngine() {
    _recordCancelRequested = true;
    _voiceSearchCancelRequested = true;
    _warmUp = null;
    final engine = _engine;
    if (engine == null) return;
    _engine = null;
    _engineInitAttempt = null;
    _isDownloadingModel = false;
    _isFinishingTake = false;
    _clearOnFirstPageAnchor = false;
    for (final sub in _engineSubs) {
      unawaited(sub.cancel());
    }
    _engineSubs.clear();
    _voiceSearchLoadingNotifier.value = false;
    _voiceSearchResultNotifier.value = null;
    engine.destroy();
  }

  /// The Mushaf button was pressed: reads the pages, and then starts the engine
  /// that follows a recitation. During a meeting both stay for the next time.
  Future<void> _startMushaf() async {
    _isMushafOn = true;
    final maglis = MaglisController.instance;
    final bool inSession = maglis.inSession;
    final pages = MushafProvider.instance;
    await pages.loadData();
    if (!mounted || !_isMushafOn) return;
    if (_opensAtReciter) {
      _opensAtReciter = false;
      final (int surah, int? ayah) = _ctrl!.recitationCoordinate;
      final page = ayah == null ? null : pages.getPageForAyah(surah, ayah);
      if (page != null) unawaited(AppState.instance.saveMushafPage(page));
    }
    // Only once the page is on the screen: the engine keeps a slow phone busy
    // for seconds, and the page would come that much later.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _surface != _AppSurface.mushaf) return;
    if (inSession && !maglis.inSession) return; // It ended meanwhile.
    await _startEngine();
  }

  /// Nobody reads the Mushaf any more, and no meeting needs it: ends the engine
  /// and frees the pages.
  void _stopMushaf() {
    if (_isVoiceSearching) unawaited(_stopVoiceSearch(isCancelled: true));
    if (_isRecording) unawaited(_abortTake());
    _killEngine();
    _opensAtReciter = false;
    if (!_isMushafOn) return;
    setState(() => _isMushafOn = false);
    // The pages are drawn until this frame has taken them off the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isMushafOn) MushafProvider.instance.close();
    });
  }

  Future<void> _checkForUpdates() async {
    if (!PlatformCapabilities.isAndroid || !mounted) return;
    // The update covers the whole screen, so it waits for another launch.
    if (_isRecording ||
        _isVoiceSearching ||
        _isEngineLoading ||
        MaglisController.instance.inSession) {
      return;
    }
    try {
      const platform = MethodChannel('com.recitequran.app/playstore');
      final bool hasPlayStore = await platform.invokeMethod(
        'isPlayStoreInstalled',
      );

      if (!hasPlayStore) {
        _log(
          'Update',
          'Play Store missing (LineageOS). Bypassing Play Core API.',
        );
        return;
      }

      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability == UpdateAvailability.updateAvailable) {
        await InAppUpdate.performImmediateUpdate();
      }
    } catch (e) {
      _log('Update', "Play Core update check aborted safely: $e");
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) =>
      AppState.instance.onDeviceLanguageChanged();

  @override
  void didChangePlatformBrightness() =>
      AppState.instance.onDeviceBrightnessChanged();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    MaglisFriends.instance.isAppVisible = !_isInBackground;
    if (_isInBackground) {
      if (_isRecording) unawaited(_toggleRecord());
      if (_isVoiceSearching) unawaited(_stopVoiceSearch());
    }
    if (state == AppLifecycleState.detached) {
      _maglisLifecycle.reset();
      unawaited(MaglisController.instance.leaveSession());
      return;
    }

    if (state == AppLifecycleState.resumed) {
      // Android shows them again after a question or the notifications.
      if (_surface == _AppSurface.mushaf) SystemBars.hide();
      _maglisLifecycle.onResumed();
    } else if (state == AppLifecycleState.paused &&
        !PlatformCapabilities.isWeb &&
        !PlatformCapabilities.isDesktop) {
      _maglisLifecycle.onPaused();
    }
  }

  void _onTajweedConfigChanged() {
    _engine?.updateTajweedConfig(AppState.instance.tajweedConfig);
    _engine?.updateConfig(AppState.instance.trackerConfig);
  }

  void _onMatchingStrictnessChanged() =>
      _engine?.updateConfig(AppState.instance.trackerConfig);

  void _onAppModeChanged() {
    final bool isTajweed = AppState.instance.currentMode == AppMode.tajweed;
    _engine?.setTajweedMode(isTajweed);
    _engine?.updateConfig(AppState.instance.trackerConfig);
  }

  Future<void> _syncEngineWithController({
    int? surah,
    bool syncTarget = true,
  }) async {
    final int? targetSurah = syncTarget
        ? QuranMetadata.clampSurah(
            surah ??
                (_ctrl != null && _ctrl!.targetSurah != 0
                    ? _ctrl!.targetSurah
                    : AppState.instance.lastSurah),
          )
        : null;
    final int? targetAyah =
        syncTarget && _ctrl != null && _ctrl!.targetSurah == targetSurah
        ? (_ctrl!.activeAyah.value ??
              AppState.instance.resumeAyahOf(targetSurah!))
        : null;
    await _engine?.prepareTracker(
      surah: targetSurah,
      ayah: targetAyah,
      config: AppState.instance.trackerConfig,
      isTajweed: AppState.instance.currentMode == AppMode.tajweed,
    );
  }

  void _onRecitationEvent(EngineEvent event) {
    if (!mounted || _ctrl == null) return;
    if (!_isRecording && !_isFinishingTake) return;
    // The last words of a page that was left may keep their colors, but they
    // must not bring its ayah back.
    if (event is! WordJudged && _handsFree!.isWaiting) return;
    switch (event) {
      case WordPlaced():
        _onWordPlaced(event);
      case WordJudged():
        _onWordVerdict(event);
      case CursorReanchored():
        _ctrl!.applyAutoReanchored(event);
    }
  }

  void _onWordPlaced(WordPlaced e) {
    final int wordCount = _repo.isLoaded
        ? _repo.getVerse(e.surah, e.ayah).wordCount
        : 0;
    final bool ayahCompleted = wordCount > 0 && e.wordInAyah >= wordCount - 1;
    final bool isLastAyahInSurah = QuranMetadata.isLastAyahInSurah(
      e.surah,
      e.ayah,
    );
    final (int, int)? nextAyah = ayahCompleted && !isLastAyahInSurah
        ? QuranMetadata.getNextAyah(e.surah, e.ayah)
        : null;

    final int prevSurah = _ctrl!.targetSurah;
    final int? prevAyah = _ctrl!.activeAyah.value;

    _ctrl!.applyWordPlacement(e, ayahWordCount: wordCount, nextAyah: nextAyah);

    final (int curSurah, int? curAyah) = _ctrl!.recitationCoordinate;
    if (curAyah != null &&
        (curSurah != prevSurah || curAyah != prevAyah) &&
        !_ctrl!.isRemoteReciting) {
      unawaited(AppState.instance.saveLastPosition(curSurah, curAyah));
    }
  }

  /// Shows a verdict, to the others in a meeting too. Only a recitation alone
  /// keeps a list of its mistakes.
  void _show(WordJudged e) {
    _maglisBroadcaster!.judge(e, isFinishing: _isFinishingTake);
    final bool isSolo = !MaglisController.instance.inSession;
    if (isSolo) MistakeLog.instance.add(e);
    if (e.verdict == WordEvaluationVerdict.correct) return;
    final hints = FeatureHints.instance;
    if (isSolo && hints.isNeeded(FeatureHint.mistakes)) {
      hints.suggest(FeatureHint.mistakes);
    }
  }

  void _onWordVerdict(WordJudged e) {
    _show(e);
    if (e.verdict == WordEvaluationVerdict.tajweedWarning &&
        AppState.instance.currentMode == AppMode.tajweed) {
      unawaited(FeatureHints.instance.offer(HintPlace.yellowWord));
    }

    // A surah ends with the verdict on its last word, not with its placement:
    // once the next surah is the target, the engine drops that verdict.
    if (_isRecording &&
        !_handsFree!.isWaiting &&
        e.surah < QuranMetadata.maxSurah &&
        _lastAdvancedSurah != e.surah &&
        QuranMetadata.isLastAyahInSurah(e.surah, e.ayah) &&
        e.wordInAyah >= _repo.getVerse(e.surah, e.ayah).wordCount - 1) {
      _lastAdvancedSurah = e.surah;
      _advanceToNextSurah(e.surah + 1);
    }
  }

  void _onPageAnchored(PageAnchorEvent e) {
    if (!mounted || _ctrl == null || !_isRecording) return;
    if (e.surah <= 0 || e.ayah <= 0) return;
    final bool clearForward = _clearOnFirstPageAnchor;
    _clearOnFirstPageAnchor = false;
    _handsFree!.apply(selects: true, () {
      // We are the reciter from here on: stop following the previous one.
      _ctrl!.setRemoteReciting(false);
      _ctrl!.applyPageAnchor(
        surah: e.surah,
        ayah: e.ayah,
        wordInAyah: e.wordInAyah,
        clearForward: clearForward,
      );
    });
    final int page =
        MushafProvider.instance.syncPositionAndPage(
          e.surah,
          e.ayah,
          preferredPage: AppState.instance.currentMushafPage.value,
        ) ??
        AppState.instance.currentMushafPage.value;
    // A jump within a take clears nothing: peers just follow the cursor.
    if (MaglisController.instance.inSession &&
        (clearForward || !MaglisController.instance.isLocalReciting)) {
      unawaited(
        MaglisController.instance.claimFloor(
          surah: e.surah,
          ayah: e.ayah,
          activeWord: e.wordInAyah,
        ),
      );
    }
    _log(
      'PAGE_ANCHOR',
      'Anchored on page $page -> ${e.surah}:${e.ayah} word ${e.wordInAyah}'
          '${clearForward ? " (cleared forward)" : ""}',
    );
  }

  void _startTargetTracking({
    required int surah,
    required int ayah,
    required int page,
  }) {
    _clearOnFirstPageAnchor = false;
    _engine?.cancelPageAnchor();
    _ctrl!.startRecordingAt(surah, ayah);
    MushafProvider.instance.syncPositionAndPage(
      surah,
      ayah,
      preferredPage: page,
    );
    _lastAdvancedSurah = null;
    _engine?.setTarget(surah: surah, ayah: ayah);
    if (MaglisController.instance.inSession) {
      unawaited(MaglisController.instance.claimFloor(surah: surah, ayah: ayah));
    }
  }

  void _advanceToNextSurah(int nextSurah) {
    if (!mounted || _ctrl == null || !_isRecording) return;
    if (!QuranMetadata.isValidSurah(nextSurah)) return;
    _listenFrom(nextSurah, 1, 0);
  }

  /// Follows the reciter from this word on, in the take that is running.
  void _listenFrom(int surah, int ayah, int word) {
    _ctrl!.selectCoordinate(
      surah,
      ayah,
      leadWord: word,
      notifyCoordinator: false,
    );
    MushafProvider.instance.syncPositionAndPage(surah, ayah);
    _engine?.setTarget(surah: surah, ayah: ayah, wordInAyah: word);
  }

  @override
  void dispose() {
    AppState.instance.tajweedConfigNotifier.removeListener(
      _onTajweedConfigChanged,
    );
    AppState.instance.matchingStrictnessNotifier.removeListener(
      _onMatchingStrictnessChanged,
    );
    AppState.instance.modeNotifier.removeListener(_onAppModeChanged);
    _handsFree?.dispose();
    MaglisLinkService.instance.onJoinCodeRequested = null;
    DialogService.onOpenMeeting = null;
    MaglisLinkService.instance.dispose();
    _maglisLifecycle.dispose();
    unawaited(MaglisController.instance.leaveSession());
    MaglisController.instance.onRemoteFloorClaimed = null;
    MaglisController.instance.onRemoteRecitationProgress = null;
    MaglisController.instance.onSyncMushafUI = null;
    MaglisController.instance.onGetJudgedWords = null;
    MaglisController.instance.onPrepareSession = null;
    MaglisController.instance.onBeforeSessionDisposed = null;
    MaglisController.instance.onSessionEnded = null;
    MaglisController.instance.onSessionStarted = null;
    MaglisController.instance.onPersonJoined = null;
    MaglisController.instance.onPersonLeft = null;
    MaglisController.instance.onEndedByHost = null;
    MaglisController.instance.onMutedByHost = null;
    MaglisController.instance.sessionListenable.removeListener(
      _onSessionChanged,
    );
    AppState.instance.currentMushafPage.removeListener(_onPageTurned);
    _pageNewsTimer?.cancel();
    MaglisController.instance.onRemoved = null;
    MaglisController.instance.onJoinRequest = null;
    MaglisFriends.instance
      ..onJoin = null
      ..onAdded = null
      ..onCallEnded = null;
    MaglisController.instance.onFindPage = null;
    _maglisBroadcaster?.reset();
    WidgetsBinding.instance.removeObserver(this);
    _isMushafOn = false;
    _killEngine();
    _voiceSearchLoadingNotifier.dispose();
    _voiceSearchResultNotifier.dispose();
    unawaited(_audio.dispose());
    _ctrl?.dispose();
    super.dispose();
  }

  /// Opens the start page at once: the pages and the engine wait for the Mushaf
  /// button. The splash screen stays only to say what went wrong.
  void _init() {
    try {
      final initialSurah = AppState.instance.lastSurah;

      _ctrl = HighlightingController(initialSurah: initialSurah);
      _ctrl!.onCoordinateSelected =
          (
            surah,
            ayah, {
            bool preserveOtherSurahStates = false,
            bool clearTargetSurah = true,
          }) {
            _clearOnFirstPageAnchor = false;
            _isFinishingTake = false;
            if (ayah == null) return;
            _engine?.setTarget(surah: surah, ayah: ayah);
            unawaited(AppState.instance.saveLastPosition(surah, ayah));
          };
      _handsFree = HandsFreeMode(
        controller: _ctrl!,
        engine: () => _engine,
        page: AppState.instance.currentMushafPage,
        isRecording: () => _isRecording,
        ayahsOn: MushafProvider.instance.ayahsOnPage,
        onChosen: (surah, ayah) {
          final maglis = MaglisController.instance;
          if (maglis.inSession && !maglis.isLocalReciting) {
            unawaited(maglis.claimFloor(surah: surah, ayah: ayah));
          }
        },
      );
      _maglisBroadcaster = MaglisBroadcaster(
        _ctrl!,
        _repo,
        MaglisController.instance,
      );

      _isInit = false;
      MaglisLinkService.instance.isAppReady = true;

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (MaglisLinkService.instance.hasPendingRoomCode) {
          MaglisLinkService.instance.consumePendingIfAny(context);
          return;
        }

        await OnboardingScreen.showIfNeeded(context);
      });
    } catch (e) {
      _log('INIT', '❌ Error: $e');
      _initError = e;
    }
  }

  /// Starts the engine that follows a recitation, if its model is already on the
  /// device: only the record button asks for a download. Any failure is swallowed
  /// so meetings and Mushaf reading stay unaffected.
  Future<void> _startEngine() async {
    if (_warmUp != null || (_engine?.isInitialized ?? false)) return;
    final warmUp = Object();
    setState(() => _warmUp = warmUp);
    bool isOver() => !mounted || !identical(_warmUp, warmUp);
    try {
      await ensureQuranRepositoryLoaded(_repo);
      if (isOver() || !_isMushafOn || !_isEngineConfigured) return;
      _engine ??= _createEngine();
      await _syncEngineWithController();
      if (isOver()) return;
      if (kDebugMode && _quranLabSample) return await _runDebugSampleClip();
      if (await _openPrimary(download: false) && !isOver()) {
        await _syncEngineWithController(syncTarget: false);
      }
    } catch (e) {
      _log('SDK', 'Warm-up skipped (meetings & Mushaf unaffected): $e');
    } finally {
      if (!isOver()) setState(() => _warmUp = null);
    }
  }

  Future<bool> _openPrimary({
    required bool download,
    void Function(int done, int total)? onDownloadProgress,
    bool rethrowErrors = false,
  }) {
    final engine = _engine;
    if (engine == null) return Future<bool>.value(false);
    if (engine.isInitialized) return Future<bool>.value(true);
    final running = _engineInitAttempt;
    if (running != null) {
      if (!download) return running;
      return running.then(
        (ok) => ok || !identical(engine, _engine)
            ? ok
            : _openPrimary(
                download: true,
                onDownloadProgress: onDownloadProgress,
                rethrowErrors: rethrowErrors,
              ),
      );
    }
    return _engineInitAttempt = () async {
      try {
        if (download) {
          if (_purgeModel) await engine.removeCachedModels();
          _purgeModel = false;
          _isDownloadingModel = true;
        } else if (!await engine.isModelCached()) {
          return false;
        }
        await engine.initialize(onDownloadProgress: onDownloadProgress);
        _purgeModel = false;
        if (!engine.isInitialized || !identical(engine, _engine)) return false;
        _isEngineUnsupported = false;
        return true;
      } catch (e) {
        if (identical(engine, _engine)) _learnFrom(e);
        if (rethrowErrors) rethrow;
        _log('SDK', 'Primary engine unavailable: $e');
        return false;
      } finally {
        if (identical(engine, _engine)) {
          _isDownloadingModel = false;
          _engineInitAttempt = null;
        }
      }
    }();
  }

  Future<bool> _confirmPrimaryModelDownload() async {
    if (mounted) setState(() => _isEngineLoading = false);
    if (!mounted) return false;
    final accepted = await DialogService.showModelDownload(context);
    if (accepted && mounted) setState(() => _isEngineLoading = true);
    return accepted;
  }

  Future<void> _runDebugSampleClip() async {
    if (!kDebugMode || !mounted) return;
    try {
      debugPrint('[QURANLAB_SAMPLE] Running model.sampleClips.first...');
      final result = await _engine?.runDebugSampleClipAndDiagnose();
      if (result == null) {
        debugPrint('[QURANLAB_SAMPLE] Skipped (engine returned null).');
        return;
      }
      debugPrint('[QURANLAB_SAMPLE] decoded: ${result.decodedText}');
      debugPrint('[QURANLAB_SAMPLE] diagnose: ${result.diagnosisJson}');
    } catch (e, st) {
      debugPrint('[QURANLAB_SAMPLE] failed: $e\n$st');
    }
  }

  /// Readies the primary recitation engine for capture. If it is unavailable
  /// or fails, returns `false` with a non-blocking banner so meetings and
  /// Mushaf reading continue normally without live checking.
  Future<bool> _ensureEngineReady() async {
    if (!mounted || !_isMushafOn) return false;
    final engine = _isEngineConfigured ? _engine ??= _createEngine() : null;
    // The Mushaf was closed or the meeting left meanwhile, and nobody waits.
    bool isOver() => !mounted || !identical(engine, _engine);
    if (!(engine?.isInitialized ?? false)) {
      setState(() => _isEngineLoading = true);
    }
    try {
      await ensureQuranRepositoryLoaded(_repo);
      if (isOver()) return false;
      if (engine == null) {
        _log(
          'SDK',
          'No Quran Lab key in this build. Run and build the app with '
              '--dart-define-from-file=quranlab.json',
        );
        if (!PlatformCapabilities.hasMainEngine) {
          AppState.instance.showSdkErrorBanner(
            const TajweedError(
              TajweedErrorCode.runtimeUnsupported,
              'Voice recognition is not supported on this platform.',
            ),
          );
        } else {
          AppState.instance.showEngineSetupErrorBanner();
        }
        return false;
      }
      if (!engine.isInitialized) {
        final running = _engineInitAttempt;
        if (running != null) await running;
        if (isOver()) return false;
      }
      if (!engine.isInitialized) {
        final cached = await engine.isModelCached();
        if (isOver()) return false;
        if (!cached) {
          if (!await _checkHasInternet()) {
            AppState.instance.showSdkErrorBanner(
              const TajweedError(
                TajweedErrorCode.needsConnection,
                'Connect to the internet to download the Quran speech model.',
              ),
            );
            return false;
          }
          final accepted = await _confirmPrimaryModelDownload();
          if (!accepted || isOver()) return false;
          await _openPrimary(
            download: true,
            onDownloadProgress: ModelDownloadProgressTracker().onProgress,
            rethrowErrors: true,
          );
        } else {
          await _openPrimary(download: false, rethrowErrors: true);
        }
      }
      if (isOver() || !engine.isInitialized) return false;
      await _syncEngineWithController(syncTarget: false);
      return !isOver() && engine.isInitialized;
    } catch (e, stack) {
      if (isOver() ||
          (e is TajweedError && e.code == TajweedErrorCode.cancelled)) {
        return false;
      }
      _log('SDK', '❌ Primary recitation engine could not start: $e\n$stack');
      _showPrimaryError(e);
      return false;
    } finally {
      _isDownloadingModel = false;
      AppState.instance.resetModelDownload();
      if (mounted) {
        setState(() => _isEngineLoading = false);
      } else {
        _isEngineLoading = false;
      }
    }
  }

  Future<bool> _ensureMicPermission(PermissionReason reason) async {
    if (!PlatformCapabilities.isMobile) {
      final granted = await _audio.hasPermission();
      if (!granted && mounted) {
        unawaited(DialogService.showPermission(context, reason: reason));
      }
      return granted;
    }
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;

    final request = await Permission.microphone.request();
    if (request.isGranted) return true;

    if (mounted) {
      unawaited(DialogService.showPermission(context, reason: reason));
    }
    return false;
  }

  void _resetActiveCaptureOnEngineError() {
    if (!_isRecording && !_isVoiceSearching) return;
    if (_isVoiceSearching) {
      _isVoiceSearching = _isVoiceSearchPaused = false;
      _voiceSearchCancelRequested = true; // It may still be starting.
      _engine?.clearSearch();
    }
    unawaited(_abortTake());
  }

  void _setRecording(bool isRecording) {
    _isRecording = isRecording;
    if (mounted) setState(() {});
  }

  /// Ends the take at once, without waiting for its last words. One that is
  /// still starting notices by itself and stays locked until it has.
  Future<void> _abortTake() {
    _recordCancelRequested = true;
    _clearOnFirstPageAnchor = false;
    _releaseMaglisFloorIfHeld();
    _maglisBroadcaster?.reset();
    _engine?.cancelPageAnchor();
    _engine?.finalize();
    _setRecording(false);
    return _audio.stop().catchError((_) {});
  }

  Future<void> _startAudioRecordingStream() async {
    try {
      await _audio.start(
        inMaglisSession: MaglisController.instance.inSession,
        onSilentCaptureDetected: () {
          if (!mounted ||
              !_isRecording ||
              !MaglisController.instance.inSession) {
            return;
          }
          final bool isEarpiece =
              PlatformCapabilities.isAndroid &&
              !MaglisPlatform.isSpeakerOn &&
              !MaglisPlatform.hasExternalOutput;
          AppState.instance.showBanner(
            AppBannerInfo(
              id: 'maglis_silent_mic',
              message: (l) =>
                  isEarpiece ? l.meetingMicEarpiece : l.meetingMicSilent,
              icon: Icons.mic_off_rounded,
              isWarning: true,
              customDuration: const Duration(milliseconds: 5000),
            ),
          );
        },
        onLost: _onMicrophoneLost,
        onChunk: (chunk) {
          if (!_isRecording) return;
          _engine?.transcribe(chunk);
        },
      );
      if (!_isRecording || !mounted) await _audio.stop().catchError((_) {});
    } catch (e) {
      _log('AUDIO', '❌ ERROR: $e');
      if (!_isRecording) return; // The user stopped it meanwhile.
      if (mounted) AppState.instance.showMicErrorBanner();
      await _abortTake();
    }
  }

  /// Another app keeps the microphone, or it is gone: ends what was listening
  /// instead of showing a recitation that nobody hears.
  Future<void> _onMicrophoneLost() async {
    if (_isRecording) {
      await _toggleRecord();
    } else if (_isVoiceSearching) {
      await _stopVoiceSearch();
    } else {
      return;
    }
    if (mounted) AppState.instance.showMicErrorBanner(isLost: true);
  }

  /// Toggles recording on/off with hardware-safe locking.
  Future<void> _toggleRecord() async {
    if (_isEngineLoading) {
      // Only a download is worth cancelling; anything else is about to start
      // the take this press would ask for.
      if (_isDownloadingModel) {
        _recordCancelRequested = true;
        AppState.instance.resetModelDownload();
        unawaited(_engine?.cancelPendingDownload());
      }
      return;
    }
    if (_isToggling) {
      if (_isStartingRecording) unawaited(_abortTake());
      return;
    }
    _isToggling = true;

    try {
      if (_isRecording) {
        _lastAdvancedSurah = null;
        _clearOnFirstPageAnchor = false;
        _setRecording(false);
        _isFinishingTake = true;
        unawaited(_engine?.finishTake());
        await _audio.stop();
        _releaseMaglisFloorIfHeld();
      } else {
        _isFinishingTake = false;
        _isStartingRecording = true;
        _recordCancelRequested = false;

        if (!await _ensureMicPermission(PermissionReason.tracking)) {
          return;
        }
        if (_recordCancelRequested || !mounted) return;

        // Ensure engine is ready without forcing a pre-anchor target.
        if (!await _ensureEngineReady()) {
          return;
        }
        if (_recordCancelRequested || !mounted || _isInBackground) {
          _engine?.cancelPageAnchor();
          _engine?.finalize();
          return;
        }

        _engine?.resetBuffer();

        if (_ctrl != null) {
          final app = AppState.instance;
          if (!MushafProvider.instance.isReady) {
            await MushafProvider.instance.loadData();
          }
          if (_recordCancelRequested || !mounted || _ctrl == null) {
            _engine?.finalize();
            return;
          }
          final int page = app.currentMushafPage.value;
          final (int surah, int? ayah) = _ctrl!.recitationCoordinate;
          _lastAdvancedSurah = null;

          if (ayah != null &&
              (!MushafProvider.instance.isReady ||
                  MushafProvider.instance.isAyahOnPage(
                    pageNumber: page,
                    surah: surah,
                    ayah: ayah,
                  ))) {
            _startTargetTracking(surah: surah, ayah: ayah, page: page);
          } else {
            _clearOnFirstPageAnchor = true;
            _ctrl!.setRemoteReciting(false);
            _ctrl!.clearSelection(
              surah:
                  MushafProvider.instance.surahShownOnPage(page, surah) ??
                  surah,
            );
          }
          MistakeLog.instance.clear();
          _setRecording(true);
          _handsFree!.sync();
          await _startAudioRecordingStream();
          if (_recordCancelRequested || !mounted) await _abortTake();
        }
      }
    } catch (e) {
      _log('RECORD', '❌ ERROR: $e');
      await _abortTake();
    } finally {
      _isToggling = false;
      _isStartingRecording = false;
      _recordCancelRequested = false;
    }
  }

  /// Recites [ayah] again from its first word, at once.
  void _reciteAgain(int surah, int ayah) {
    if (_isRecording) {
      _startTargetTracking(
        surah: surah,
        ayah: ayah,
        page: AppState.instance.currentMushafPage.value,
      );
      return;
    }
    _ctrl!.selectCoordinate(surah, ayah);
    MushafProvider.instance.syncPositionAndPage(surah, ayah);
    unawaited(_toggleRecord());
  }

  void _stopRecordingForRemoteClaim() {
    if (!_isRecording) return;
    unawaited(_abortTake());
    AppState.instance.showBanner(
      AppBannerInfo(
        id: 'maglis_reciter_changed',
        message: (l) => l.meetingReciterChanged,
        icon: Icons.record_voice_over_rounded,
        customDuration: const Duration(seconds: 3),
      ),
    );
  }

  /// Hands the floor back after sending everything judged so far.
  void _releaseMaglisFloorIfHeld() {
    if (!MaglisController.instance.isLocalReciting) return;
    _maglisBroadcaster?.flush();
    MaglisController.instance.releaseFloor();
  }

  void _onPersonJoined(String name) => name.isEmpty
      ? AppState.instance.showMaglisPeerJoinedBanner()
      : AppState.instance.showBanner(
          AppBannerInfo(
            id: 'maglis_peer_joined',
            message: (l) => l.roomJoined(name),
            icon: Icons.person_rounded,
          ),
        );

  void _onPersonLeft(String name) => name.isEmpty
      ? AppState.instance.showMaglisPeerLeftBanner()
      : AppState.instance.showBanner(
          AppBannerInfo(
            id: 'maglis_peer_left',
            message: (l) => l.roomLeft(name),
            icon: Icons.logout_rounded,
          ),
        );

  // ── What is in front ──────────────────────────────────────────────────────

  /// They would stay open over another page, and for a meeting that is over.
  void _tellAbout(
    MaglisFriend friend,
    IconData icon,
    String Function(AppLocalizations l, String name) text,
  ) => AppState.instance.showBanner(
    AppBannerInfo(
      id: 'maglis_friend',
      message: (l) =>
          text(l, friend.title.isEmpty ? l.roomGuest : friend.title),
      icon: icon,
      customDuration: const Duration(seconds: 4),
    ),
  );

  /// Into the meeting a friend called us to, from wherever we are.
  Future<bool> _joinFriend(String code) async {
    if (_isVoiceSearching) await _stopVoiceSearch(isCancelled: true);
    if (_isRecording) await _toggleRecord();
    final maglis = MaglisController.instance;
    final store = MeetingStore.instance;
    final app = AppState.instance;
    await store.load();
    final result = await maglis.verifyAndJoinRoom(
      code: code,
      page: app.currentMushafPage.value,
      surah: app.lastSurah,
      ayah: app.resumeAyahOf(app.lastSurah),
      displayName: store.displayName,
      startWithVideo: store.joinWithCamera,
      startMuted: store.joinMuted,
    );
    if (result != MaglisJoinResult.success) return false;
    unawaited(
      store.recordMeeting(
        code: code,
        title: maglis.meetingTitle,
        isHost: false,
      ),
    );
    if (mounted) {
      _closeRoomSheets();
      _open(_AppSurface.session);
    }
    return true;
  }

  void _closeRoomSheets() =>
      Navigator.of(context).popUntil((route) => route is! PopupRoute);

  void _open(_AppSurface surface) {
    if (!mounted || surface == _surface) return;
    final bool closesMushaf =
        _surface == _AppSurface.mushaf && !MaglisController.instance.inSession;
    setState(() => _surface = surface);
    surface == _AppSurface.mushaf ? SystemBars.hide() : SystemBars.show();
    _tellMushafPage();
    if (surface == _AppSurface.mushaf) {
      unawaited(_startMushaf());
    } else if (closesMushaf) {
      _closeRoomSheets();
      _stopMushaf();
    }
  }

  /// Opens the Mushaf where somebody else has it open. Nobody turns the page of
  /// one who recites.
  void _openMushafAt(int page) {
    if (!_isRecording && QuranMetadata.isValidPage(page)) {
      _opensAtReciter = false;
      unawaited(AppState.instance.saveMushafPage(page));
    }
    _open(_AppSurface.mushaf);
  }

  void _onPageTurned() {
    if (_surface == _AppSurface.mushaf) _tellMushafPage();
  }

  /// A meeting can also begin or end while the Mushaf is open.
  void _onSessionChanged() {
    final bool inSession = MaglisController.instance.inSession;
    if (inSession == _wasInSession) return;
    _wasInSession = inSession;
    _tellMushafPage();
    if (mounted) setState(() {}); // What Back does depends on it.
  }

  /// Tells the others which page is open here, once the pages are at rest, and
  /// at once that the Mushaf is closed.
  void _tellMushafPage() {
    _pageNewsTimer?.cancel();
    final maglis = MaglisController.instance;
    if (!maglis.inSession) return;
    if (_surface != _AppSurface.mushaf) return maglis.setMushafPage(null);
    _pageNewsTimer = Timer(
      _pageDelay,
      () => maglis.setMushafPage(AppState.instance.currentMushafPage.value),
    );
  }

  /// Brings the others to the page that is open here.
  void _bringEveryone() => MaglisController.instance.syncPageToRoom(
    page: AppState.instance.currentMushafPage.value,
    surah: _ctrl!.targetSurah,
    ayah: _ctrl!.activeAyah.value ?? 1,
  );

  /// Toggles global voice search across the Quran
  Future<void> _toggleVoiceSearch() async {
    if (_isToggling && !_isVoiceSearching) return;

    if (_isVoiceSearching) {
      await _stopVoiceSearch();
    } else {
      if (_isRecording) {
        await _toggleRecord();
      }
      await _startVoiceSearch();
    }
  }

  Future<void> _startVoiceSearch() async {
    if (_isVoiceSearching || _isToggling) return;
    _isToggling = true;
    _isFinishingTake = false;
    _voiceSearchCancelRequested = false;

    try {
      if (!await _ensureMicPermission(PermissionReason.voiceSearch) ||
          _voiceSearchCancelRequested) {
        return;
      }

      if (!await _ensureEngineReady() || _isInBackground) {
        return;
      }

      // Suspend highlighting tracking while voice search uses the engine buffer.
      _engine?.finalize();

      // SHOW UI IMMEDIATELY!
      if (mounted) {
        setState(() {
          _isVoiceSearching = true;
        });
      }
      _voiceSearchAsrText = '';

      await _engine?.startSearch();
      if (_voiceSearchCancelRequested || !mounted) {
        _engine?.clearSearch();
        if (mounted && _isVoiceSearching) {
          setState(() => _isVoiceSearching = false);
        }
        return;
      }

      _engine?.resetBuffer();
      _isVoiceSearchPaused = false;

      try {
        await _audio.start(
          inMaglisSession: MaglisController.instance.inSession,
          onLost: _onMicrophoneLost,
          onChunk: (chunk) {
            if (!_isVoiceSearchPaused && !_voiceSearchCancelRequested) {
              _engine?.transcribe(chunk);
            }
          },
        );
      } catch (e) {
        _log('AUDIO', '❌ ERROR in Voice Search: $e');
        _engine?.clearSearch();
        if (mounted) {
          setState(() => _isVoiceSearching = false);
          AppState.instance.showMicErrorBanner();
        }
        return;
      }

      if (_voiceSearchCancelRequested || !mounted) {
        await _audio.stop().catchError((_) {});
        _engine?.clearSearch();
        if (mounted && _isVoiceSearching) {
          setState(() => _isVoiceSearching = false);
        }
      }
    } catch (e) {
      _log('VOICE_SEARCH', '❌ START ERROR: $e');
      _engine?.clearSearch();
      if (mounted) setState(() => _isVoiceSearching = false);
    } finally {
      _isToggling = false;
    }
  }

  /// A search that [isCancelled] ends without looking up what was heard.
  Future<void> _stopVoiceSearch({
    ({int surah, int ayah})? precalculatedTarget,
    bool isCancelled = false,
  }) async {
    if (!_isVoiceSearching) return;
    if (_isToggling) {
      _voiceSearchCancelRequested = true;
      _isVoiceSearchPaused = false;
      if (mounted) {
        setState(() {
          _isVoiceSearching = false;
        });
      }
      return;
    }
    _isToggling = true;
    _isVoiceSearchPaused = false;

    try {
      await _audio.stop();
      _engine?.resetBuffer();

      if (mounted) {
        setState(() {
          _isVoiceSearching = false;
        });
      }

      ({int surah, int ayah})? target = precalculatedTarget;
      if (!isCancelled) {
        target ??= await _engine?.stopSearch(_voiceSearchAsrText);
      }
      _engine?.clearSearch();
      if (target != null && _ctrl != null) {
        _ctrl!.selectCoordinate(target.surah, target.ayah);
        MushafProvider.instance.syncPositionAndPage(target.surah, target.ayah);
      } else {
        // Fallback: resume previous state without clearing highlights.
        _engine?.setTarget(
          surah: _ctrl?.targetSurah ?? AppState.instance.lastSurah,
          ayah:
              _ctrl?.activeAyah.value ??
              AppState.instance.resumeAyahOf(
                _ctrl?.targetSurah ?? AppState.instance.lastSurah,
              ),
        );

        if (!isCancelled) AppState.instance.showAyahNotFoundBanner();
      }
    } catch (e) {
      _log('VOICE_SEARCH', '❌ STOP ERROR: $e');
    } finally {
      _isToggling = false;
    }
  }

  void _onVoiceSearchHoldChanged(bool isPaused) {
    _isVoiceSearchPaused = isPaused;
    if (!isPaused) {
      _engine?.resetBuffer();
      _audio.clearBuffer();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: UiMotion.slow,
      // The splash fades away above the page, which is already complete.
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [?current, ...previous]),
      transitionBuilder: (child, animation) => child is SplashScreen
          ? FadeTransition(opacity: animation, child: child)
          : child,
      child: _isInit
          ? SplashScreen(
              error: _initError == null
                  ? null
                  : context.l10n.splashError('$_initError'),
            )
          : _reader(),
    );
  }

  Widget _mushaf() {
    return Offstage(
      offstage: _surface != _AppSurface.mushaf,
      child: TickerMode(
        enabled: _surface == _AppSurface.mushaf,
        child: MeetingOverMushaf(
          onReturn: () => _open(_AppSurface.session),
          onBringEveryone: _bringEveryone,
          mushaf: TrackingScreen(
            controller: _ctrl!,
            repository: _repo,
            canRecite: _canRecite,
            isRecording: _isRecording,
            isLoadingEngine: _isEngineLoading,
            isPreparingEngine: _warmUp != null,
            isVoiceSearching: _isVoiceSearching,
            voiceSearchResultNotifier: _voiceSearchResultNotifier,
            onToggleRecord: _toggleRecord,
            onVoiceSearchToggle: _toggleVoiceSearch,
            onVoiceSearchCancel: () =>
                unawaited(_stopVoiceSearch(isCancelled: true)),
            onReciteAgain: _reciteAgain,
            isVoiceSearchLoading: _voiceSearchLoadingNotifier,
            onVoiceSearchHoldChanged: _onVoiceSearchHoldChanged,
            onSelectVoiceCandidate: (surah, ayah) {
              unawaited(
                _stopVoiceSearch(
                  precalculatedTarget: (surah: surah, ayah: ayah),
                ),
              );
            },
            onClearBuffer: () {
              _engine?.resetBuffer();
              _audio.clearBuffer();
            },
          ),
        ),
      ),
    );
  }

  Widget _reader() {
    return PopScope(
      // Closing the app would end the meeting without a question.
      canPop:
          _surface == _AppSurface.home && !MaglisController.instance.inSession,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // From the Mushaf to the meeting, and from there to the start page and
        // back, while the meeting goes on.
        _open(
          _surface != _AppSurface.session && MaglisController.instance.inSession
              ? _AppSurface.session
              : _AppSurface.home,
        );
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          _isMushafOn ? _mushaf() : const SizedBox.shrink(),
          AnimatedSwitcher(
            duration: UiMotion.fast,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: switch (_surface) {
              _AppSurface.home => ZoomHomeScreen(
                key: const ValueKey('zoom_home_surface'),
                pendingJoinCode: _pendingJoinCode,
                onPendingJoinConsumed: () {
                  if (_pendingJoinCode != null && mounted) {
                    setState(() => _pendingJoinCode = null);
                  }
                },
                onOpenMushaf: () => _open(_AppSurface.mushaf),
                onOpenActiveSession: () => _open(_AppSurface.session),
              ),
              _AppSurface.session when MaglisController.instance.inSession =>
                ZoomSessionScreen(
                  key: const ValueKey('zoom_session_surface'),
                  controller: _ctrl!,
                  onOpenMushaf: () => _open(_AppSurface.mushaf),
                  onOpenMushafAt: _openMushafAt,
                  onMinimize: () => _open(_AppSurface.home),
                ),
              _ => const SizedBox.shrink(
                key: ValueKey('mushaf_active_surface'),
              ),
            },
          ),
          const JoinRequestBar(),
          ValueListenableBuilder<bool>(
            valueListenable: DockLabels.instance,
            builder: (context, labels, _) => AppBannerLayer(
              // Above the bar at the bottom, and in the meeting also above a
              // message that has just come in.
              clearance: switch (_surface) {
                _AppSurface.home => 80,
                _AppSurface.session => 156,
                _AppSurface.mushaf => 78 + (labels ? DockLabels.lift : 0),
              },
            ),
          ),
        ],
      ),
    );
  }
}
