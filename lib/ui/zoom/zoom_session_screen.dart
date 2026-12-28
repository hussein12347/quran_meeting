import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/highlighting_controller.dart';
import '../../core/maglis_link_service.dart';
import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/ui_style.dart';
import 'person_picture.dart';
import 'room_door.dart';
import 'video_toggle.dart';
import 'zoom_palette.dart';
import 'zoom_prejoin_sheets.dart' show meetingCodeText;
import 'zoom_session_sheets.dart';
import 'zoom_sheet_chrome.dart';

/// Zoom Meeting window for Quran Meeting:
/// - Warm eye-comfort dark stage with floating top & bottom bars
/// - Tap stage to toggle chrome visibility, hold a person to pin them
/// - Meeting title + elapsed clock + red End/Leave button
/// - Two people on a phone: the other one large, we in a corner. Otherwise the
///   gallery, or on request one person large (speaker view)
/// - Zoom bottom toolbar with emerald Mushaf button in the Share slot
/// - Zoom Desktop 3-zone toolbar on wide screens (>= 768px)
class ZoomSessionScreen extends StatefulWidget {
  final VoidCallback onOpenMushaf;

  /// Opens the Mushaf where somebody else has it open.
  final void Function(int page)? onOpenMushafAt;

  /// Back to the start screen, while the meeting goes on.
  final VoidCallback? onMinimize;
  final HighlightingController controller;

  const ZoomSessionScreen({
    super.key,
    required this.onOpenMushaf,
    this.onOpenMushafAt,
    this.onMinimize,
    required this.controller,
  });

  @override
  State<ZoomSessionScreen> createState() => _ZoomSessionScreenState();
}

class _ZoomSessionScreenState extends State<ZoomSessionScreen> {
  final _choices = _RoomChoices.instance;
  bool _chromeVisible = true;
  bool _inviteDismissed = false;
  Timer? _autoHideTimer;
  static const _autoHideDelay = Duration(seconds: 5);

  /// One tile for each person, which moves when the layout changes: a video
  /// that is torn down and built up again flickers.
  final Map<String, GlobalKey> _tileKeys = {};

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    super.dispose();
  }

  void _cancelAutoHide() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
  }

  void _scheduleAutoHide({required int participantCount}) {
    _cancelAutoHide();
    if (!_chromeVisible || participantCount < 2) return;
    if (!mounted) return;
    if (MediaQuery.maybeAccessibleNavigationOf(context) ?? false) return;
    _autoHideTimer = Timer(_autoHideDelay, () {
      if (!mounted || !_chromeVisible) return;
      if (_isEditingText()) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      setState(() => _chromeVisible = false);
    });
  }

  void _openMushaf() => widget.onOpenMushaf();

  void _openMushafAt(int page) {
    final open = widget.onOpenMushafAt;
    open == null ? _openMushaf() : open(page);
  }

  void _openMore({required bool isSpeakerView, required bool canChangeView}) {
    final maglis = MaglisController.instance;
    unawaited(
      ZoomMoreSheet.show(
        context,
        onBringEveryone: () => maglis.syncPageToRoom(
          page: AppState.instance.currentMushafPage.value,
          surah: widget.controller.targetSurah,
          ayah: widget.controller.activeAyah.value ?? 1,
        ),
        isSpeakerView: isSpeakerView,
        onChangeView: canChangeView
            ? () => _choices.isSpeakerView = !isSpeakerView
            : null,
      ),
    );
  }

  void _toggleChrome({int? participantCount}) {
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) {
      _scheduleAutoHide(
        participantCount:
            participantCount ?? MaglisController.instance.participants.length,
      );
    } else {
      _cancelAutoHide();
    }
  }

  bool _isEditingText() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null ||
        ctx.widget is EditableText;
  }

  /// What can be done with one person, at the place that was held.
  Future<void> _openPersonMenu(MaglisParticipant person, Offset at) async {
    unawaited(Feedback.forLongPress(context));
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    final area = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final spot = area.globalToLocal(at);
    final bool isPinned = _choices.pinnedId == person.id;
    final bool isUpToUs = maglis.isHost && !person.isLocal;

    PopupMenuItem<VoidCallback> item(
      IconData icon,
      String label,
      VoidCallback action, {
      Color color = Colors.white,
    }) => PopupMenuItem(
      value: action,
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 14),
          Flexible(child: Text(label, style: UiType.body(color, height: 1.3))),
        ],
      ),
    );

    final action = await showMenu<VoidCallback>(
      context: context,
      color: ZoomPalette.controlFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiRadius.md),
      ),
      position: RelativeRect.fromSize(spot & Size.zero, area.size),
      items: [
        PopupMenuItem(
          enabled: false,
          height: 36,
          child: Text(
            person.nameIn(l10n),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiType.display(ZoomPalette.textSecondary, size: 13.5),
          ),
        ),
        item(
          isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
          isPinned ? l10n.roomUnpin : l10n.roomPin,
          () => isPinned ? _choices.unpin() : _choices.pin(person.id),
        ),
        if (isUpToUs) ...[
          if (!person.micMuted)
            item(
              Icons.mic_off_rounded,
              l10n.meetingMute,
              () => maglis.muteParticipant(person.id),
            ),
          item(
            Icons.person_remove_rounded,
            l10n.roomRemove,
            () => unawaited(removeFromMeeting(context, person)),
            color: ZoomPalette.mutedRed,
          ),
        ],
      ],
    );
    if (mounted) action?.call();
  }

  Widget _tile(MaglisParticipant person, {bool isSmall = false}) => _VideoTile(
    person,
    key: _tileKeys.putIfAbsent(person.id, GlobalKey.new),
    isSmall: isSmall,
    isPinned: _choices.pinnedId == person.id,
    onUnpin: _choices.unpin,
    onPinToggle: () => _choices.pinnedId == person.id
        ? _choices.unpin()
        : _choices.pin(person.id),
    onMenu: (at) => unawaited(_openPersonMenu(person, at)),
  );

  Widget _stage(
    List<MaglisParticipant> people, {
    required MaglisParticipant? sharer,
    required bool isDesktopWide,
    required bool isSpeakerView,
  }) {
    if (sharer != null) {
      return _FocusStage(
        large: _SharedScreen(sharer),
        // Pinned while a screen is shared: the first beside it.
        people: [
          ...people.where((p) => p.id == _choices.pinnedId),
          ...people.where((p) => p.id != _choices.pinnedId),
        ],
        tile: _tile,
      );
    }
    if (people.length < 2) {
      return _AloneStage(
        me: people.firstOrNull,
        tile: _tile,
        showInvite: !_inviteDismissed,
        onDismissInvite: () => setState(() => _inviteDismissed = true),
      );
    }
    if (!isSpeakerView) {
      return _GalleryStage(people, tile: _tile, isDesktopWide: isDesktopWide);
    }
    return ValueListenableBuilder(
      valueListenable: MaglisController.instance.mainSpeakerId,
      builder: (context, mainSpeakerId, _) {
        final large = _largeOne(people, mainSpeakerId);
        final others = [
          for (final p in people)
            if (p.id != large.id) p,
        ];
        return others.length > 1
            ? _FocusStage(large: _tile(large), people: others, tile: _tile)
            : Stack(
                fit: StackFit.expand,
                children: [
                  _tile(large),
                  _CornerPicture(
                    corner: _choices.corner,
                    onMoved: (corner) => _choices.corner = corner,
                    child: _tile(others.single, isSmall: true),
                  ),
                ],
              );
      },
    );
  }

  /// Whom we pinned, who recites, who spoke last, or else the first of the
  /// others.
  MaglisParticipant _largeOne(
    List<MaglisParticipant> people,
    String? mainSpeakerId,
  ) {
    MaglisParticipant? find(bool Function(MaglisParticipant) test) =>
        people.where(test).firstOrNull;
    return find((p) => p.id == _choices.pinnedId) ??
        find((p) => p.isReciting && !p.isLocal) ??
        find((p) => p.id == mainSpeakerId && !p.isLocal) ??
        find((p) => !p.isLocal) ??
        people.first;
  }

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final bool isDesktopWide = MediaQuery.sizeOf(context).width >= 768;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: ZoomPalette.stageBg,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            maglis.sessionListenable,
            MaglisPlatform.speakerNotifier,
            _choices,
          ]),
          builder: (context, _) {
            final participants = maglis.participants;
            _tileKeys.removeWhere(
              (id, _) => !participants.any((p) => p.id == id),
            );
            final sharer = maglis.activeScreenSharer;
            final bool canChangeView =
                participants.length > 1 && sharer == null;
            final bool isSpeakerView =
                _choices.isSpeakerView ??
                (participants.length == 2 && !isDesktopWide);
            final reader = _choices.mushafOf(participants);
            return CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.keyM): () {
                  if (!_isEditingText()) unawaited(maglis.toggleMic());
                },
                const SingleActivator(LogicalKeyboardKey.keyV): () {
                  if (!_isEditingText()) unawaited(toggleVideoOrTell(context));
                },
                const SingleActivator(LogicalKeyboardKey.keyY): () {
                  if (!_isEditingText()) maglis.toggleHandRaise();
                },
                const SingleActivator(LogicalKeyboardKey.keyC): () {
                  if (!_isEditingText()) unawaited(ZoomChatSheet.show(context));
                },
                const SingleActivator(LogicalKeyboardKey.keyP): () {
                  if (!_isEditingText()) {
                    unawaited(ZoomParticipantsSheet.show(context));
                  }
                },
                const SingleActivator(LogicalKeyboardKey.keyS): () {
                  if (!_isEditingText() && maglis.isScreenShareSupported) {
                    unawaited(maglis.toggleScreenShare());
                  }
                },
                const SingleActivator(LogicalKeyboardKey.keyG): () {
                  if (!_isEditingText() && canChangeView) {
                    _choices.isSpeakerView = !isSpeakerView;
                  }
                },
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  if (!_chromeVisible) _toggleChrome();
                },
              },
              child: Focus(
                autofocus: true,
                child: ColoredBox(
                  color: ZoomPalette.stageBg,
                  child: SafeArea(
                    child: Column(
                      children: [
                        AnimatedCrossFade(
                          duration: UiMotion.fast,
                          crossFadeState: _chromeVisible
                              ? CrossFadeState.showFirst
                              : CrossFadeState.showSecond,
                          firstChild: _ZoomTopBar(
                            isDesktopWide: isDesktopWide,
                            isSpeakerView: isSpeakerView,
                            // On a phone it is under More, by its name.
                            onChangeView: isDesktopWide && canChangeView
                                ? () => _choices.isSpeakerView = !isSpeakerView
                                : null,
                            isMinimize: widget.onMinimize != null,
                            onHide: widget.onMinimize ?? _openMushaf,
                          ),
                          secondChild: const SizedBox(width: double.infinity),
                        ),
                        if (maglis.isScreenSharing)
                          _LocalSharingBar(
                            onStop: () => unawaited(maglis.toggleScreenShare()),
                          ),
                        if (maglis.hasTrouble)
                          _TroubleBar(onTap: maglis.retryConnections),
                        if (reader case final reader?)
                          _MushafBar(
                            reader,
                            onOpen: () => _openMushafAt(reader.mushafPage!),
                            onClose: _choices.closeMushafBar,
                          ),
                        Expanded(
                          // With a screen reader the bars stay, but one that is
                          // turned on later has to find them.
                          child: Semantics(
                            label: _chromeVisible
                                ? null
                                : context.l10n.dockShow,
                            onTap: _chromeVisible
                                ? null
                                : () => _toggleChrome(
                                    participantCount: participants.length,
                                  ),
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              excludeFromSemantics: true,
                              onTap: () => _toggleChrome(
                                participantCount: participants.length,
                              ),
                              onHorizontalDragEnd: canChangeView
                                  ? (details) {
                                      final v = details.primaryVelocity ?? 0;
                                      if (v.abs() < 260) return;
                                      _choices.isSpeakerView = !isSpeakerView;
                                      if (_chromeVisible) {
                                        _scheduleAutoHide(
                                          participantCount: participants.length,
                                        );
                                      }
                                    }
                                  : null,
                              child: ColoredBox(
                                color: ZoomPalette.stageBg,
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: _stage(
                                          participants,
                                          sharer: sharer,
                                          isDesktopWide: isDesktopWide,
                                          isSpeakerView: isSpeakerView,
                                        ),
                                      ),
                                    ),
                                    if (_chromeVisible)
                                      const Positioned(
                                        left: 10,
                                        right: 10,
                                        bottom: 8,
                                        child: _MessagePreview(),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        AnimatedCrossFade(
                          duration: UiMotion.fast,
                          crossFadeState: _chromeVisible
                              ? CrossFadeState.showFirst
                              : CrossFadeState.showSecond,
                          firstChild: _ZoomToolbar(
                            isDesktopWide: isDesktopWide,
                            people: participants.length,
                            alertCount:
                                maglis.joinRequests.length +
                                participants.where((p) => p.handRaised).length,
                            onOpenMushaf: _openMushaf,
                            onMore: () => _openMore(
                              isSpeakerView: isSpeakerView,
                              canChangeView: !isDesktopWide && canChangeView,
                            ),
                          ),
                          secondChild: const SizedBox(width: double.infinity),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// What we chose in this meeting. Kept apart from the screen, which goes away
/// while the Mushaf is open. Nobody else hears of it.
class _RoomChoices extends ChangeNotifier {
  /// It stays as long as the app, like the meeting controller it listens to,
  /// and forgets everything when a meeting ends.
  _RoomChoices._() {
    _maglis.sessionListenable.addListener(_look);
    _look();
  }

  static final _RoomChoices instance = _RoomChoices._();

  final _maglis = MaglisController.instance;
  DateTime? _meeting;
  String? _pinnedId;
  bool? _isSpeakerView;
  bool? _viewBeforePin;

  /// Whose open Mushaf we do not want to hear of any more.
  final Set<String> _closedMushafs = {};

  AlignmentDirectional _corner = AlignmentDirectional.topEnd;

  /// Where the small one of two pictures is.
  AlignmentDirectional get corner => _corner;
  set corner(AlignmentDirectional value) {
    _corner = value;
    notifyListeners();
  }

  String? get pinnedId => _pinnedId;

  /// Null as long as we leave it to the app.
  bool? get isSpeakerView => _isSpeakerView;
  set isSpeakerView(bool? value) {
    _isSpeakerView = value;
    notifyListeners();
  }

  /// Shows [id] large at once, or it would seem that nothing happened.
  void pin(String id) {
    if (!_maglis.participants.any((p) => p.id == id)) return;
    if (_pinnedId == null) _viewBeforePin = _isSpeakerView;
    _pinnedId = id;
    isSpeakerView = true;
  }

  void unpin() {
    _letGo();
    notifyListeners();
  }

  void _letGo() {
    if (_pinnedId == null) return;
    _pinnedId = null;
    if (_isSpeakerView ?? false) _isSpeakerView = _viewBeforePin;
  }

  /// Who of the others has the Mushaf open, the one who recites first.
  MaglisParticipant? mushafOf(List<MaglisParticipant> people) {
    final open = people.where(
      (p) =>
          !p.isLocal && p.mushafPage != null && !_closedMushafs.contains(p.id),
    );
    return open.where((p) => p.isReciting).firstOrNull ?? open.firstOrNull;
  }

  /// For everyone who has it open now, or the next name would take the place
  /// of the one just closed.
  void closeMushafBar() {
    _closedMushafs.addAll([
      for (final p in _maglis.participants)
        if (p.mushafPage != null) p.id,
    ]);
    notifyListeners();
  }

  /// The screen listens to the same changes, so there is no need to tell it.
  void _look() {
    final meeting = _maglis.meetingStartedAt;
    if (meeting != _meeting) {
      _meeting = meeting;
      _pinnedId = _isSpeakerView = _viewBeforePin = null;
      _closedMushafs.clear();
      _corner = AlignmentDirectional.topEnd;
    }
    if (meeting == null) return;
    final people = _maglis.participants;
    if (!people.any((p) => p.id == _pinnedId)) _letGo();
    _closedMushafs.retainAll([
      for (final p in people)
        if (p.mushafPage != null) p.id,
    ]);
  }
}

// ── Top Bar ──────────────────────────────────────────────────────────────────

class _ZoomTopBar extends StatelessWidget {
  final bool isDesktopWide;
  final bool isSpeakerView;

  /// Null where there is nothing to choose.
  final VoidCallback? onChangeView;

  /// Whether [onHide] makes the meeting small, or opens the Mushaf.
  final bool isMinimize;
  final VoidCallback onHide;

  const _ZoomTopBar({
    required this.isDesktopWide,
    required this.isSpeakerView,
    required this.onChangeView,
    required this.isMinimize,
    required this.onHide,
  });

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    final bool isSpeakerOn = MaglisPlatform.isSpeakerOn;
    final bool showFlip = maglis.isVideoOn;

    return Container(
      color: ZoomPalette.barBg,
      padding: const EdgeInsetsDirectional.fromSTEB(2, 2, 10, 2),
      child: Row(
        children: [
          _BarIcon(
            Icons.keyboard_arrow_down_rounded,
            label: isMinimize
                ? l10n.downloadMinimize
                : l10n.meetingGuideHideTitle,
            size: 26,
            onTap: onHide,
          ),
          _BarIcon(
            isSpeakerOn ? Icons.volume_up_rounded : Icons.hearing_rounded,
            label: isSpeakerOn ? l10n.meetingSpeaker : l10n.roomEarpiece,
            size: 22,
            onTap: () => unawaited(MaglisPlatform.setUserSpeaker(!isSpeakerOn)),
          ),
          if (showFlip)
            _BarIcon(
              Icons.cameraswitch_rounded,
              label: l10n.roomFlipCamera,
              size: 21,
              onTap: () => unawaited(maglis.flipCamera()),
            ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showZoomMeetingInfoSheet(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            maglis.asksBeforeJoin
                                ? Icons.verified_user_rounded
                                : Icons.shield_outlined,
                            color: maglis.asksBeforeJoin
                                ? ZoomPalette.shieldGreen
                                : ZoomPalette.textSecondary,
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              maglis.meetingTitle.isEmpty
                                  ? l10n.appName
                                  : maglis.meetingTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textScaler: MediaQuery.textScalerOf(
                                context,
                              ).clamp(maxScaleFactor: 1.35),
                              style: UiType.display(
                                Colors.white,
                                size: 14,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: ZoomPalette.textSecondary,
                            size: 16,
                          ),
                        ],
                      ),
                      _Elapsed(maglis.meetingStartedAt),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onChangeView case final onChangeView?)
            _BarIcon(
              isSpeakerView
                  ? Icons.grid_view_rounded
                  : Icons.crop_landscape_rounded,
              label: isSpeakerView
                  ? l10n.roomGalleryView
                  : l10n.roomSpeakerView,
              onTap: onChangeView,
            ),
          if (!isDesktopWide)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 78),
              child: const _EndButton(),
            ),
        ],
      ),
    );
  }
}

/// A bare crisp icon in the slim Zoom bar, with a comfortable tap area.
class _BarIcon extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final double size;
  final VoidCallback onTap;

  const _BarIcon(
    this.icon, {
    required this.label,
    this.color = Colors.white,
    this.size = 22,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    padding: EdgeInsets.zero,
    icon: Icon(icon, color: color, size: size),
  );
}

/// A crisp solid Zoom button with a 48px accessible hit target.
class _SmallButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _SmallButton(
    this.label, {
    this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                widthFactor: 1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon case final icon?) ...[
                        Icon(icon, size: 15, color: Colors.white),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        label,
                        maxLines: 1,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.2),
                        style: UiType.button(Colors.white, size: 13.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _EndButton extends StatelessWidget {
  const _EndButton();

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    return _SmallButton(
      maglis.isHost ? l10n.roomEnd : l10n.leave,
      color: ZoomPalette.endRed,
      onTap: () => ZoomEndLeaveSheet.show(
        context,
        onLeave: () => unawaited(maglis.leaveSession()),
        onEndForAll: maglis.isHost
            ? () => unawaited(maglis.endMeetingForAll())
            : null,
      ),
    );
  }
}

/// Meeting code and elapsed duration, like "49 882  ·  00:12".
class _Elapsed extends StatefulWidget {
  final DateTime? startedAt;

  const _Elapsed(this.startedAt);

  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  late final Timer _timer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final startedAt = widget.startedAt;
    final Duration time = startedAt == null
        ? Duration.zero
        : DateTime.now().difference(startedAt);
    final int seconds = time.isNegative ? 0 : time.inSeconds;
    final String clock = [
      if (seconds >= 3600) '${seconds ~/ 3600}',
      _two(seconds ~/ 60 % 60),
      _two(seconds % 60),
    ].join(':');
    final l10n = context.l10n;
    final code = meetingCodeText(l10n, MaglisController.instance.roomCode);
    // Somebody reads the code to a friend from here: it is never cut off.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        '$code  ·  ${l10n.digits(clock)}',
        textDirection: TextDirection.ltr,
        maxLines: 1,
        textScaler: MediaQuery.textScalerOf(
          context,
        ).clamp(maxScaleFactor: 1.2),
        style: UiType.body(
          ZoomPalette.textSecondary,
          size: 11.5,
          height: 1.25,
        ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

class _LocalSharingBar extends StatelessWidget {
  final VoidCallback onStop;

  const _LocalSharingBar({required this.onStop});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      color: ZoomPalette.mushafTealDeep,
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 8, 4),
      child: Row(
        children: [
          const Icon(Icons.screen_share_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.roomYouSharing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiType.display(Colors.white, size: 13),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: _SmallButton(
              l10n.roomStopShare,
              color: ZoomPalette.endRed,
              onTap: onStop,
            ),
          ),
        ],
      ),
    );
  }
}

class _TroubleBar extends StatelessWidget {
  final VoidCallback onTap;

  const _TroubleBar({required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      color: ZoomPalette.handAmber.withValues(alpha: 0.16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            color: ZoomPalette.handAmber,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.meetingReconnecting,
              style: UiType.display(ZoomPalette.handAmber, size: 12.5),
            ),
          ),
          const Icon(
            Icons.refresh_rounded,
            color: ZoomPalette.handAmber,
            size: 17,
          ),
        ],
      ),
    ),
  );
}

/// One of the others reads in the Mushaf, and we can go to the same page.
class _MushafBar extends StatelessWidget {
  final MaglisParticipant reader;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  const _MushafBar(this.reader, {required this.onOpen, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      height: 48,
      color: ZoomPalette.barBg,
      padding: const EdgeInsetsDirectional.only(start: 12),
      child: Row(
        children: [
          const Icon(
            Icons.menu_book_rounded,
            color: ZoomPalette.mushafTeal,
            size: 19,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                l10n.roomMushafOpened(reader.nameIn(l10n)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.2),
                style: UiType.body(Colors.white, size: 13.5, height: 1.25),
              ),
            ),
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 92),
            child: _SmallButton(
              l10n.roomOpen,
              color: ZoomPalette.blue,
              onTap: onOpen,
            ),
          ),
          _BarIcon(
            Icons.close_rounded,
            label: l10n.close,
            color: ZoomPalette.textSecondary,
            size: 18,
            onTap: onClose,
          ),
        ],
      ),
    );
  }
}

// ── Stage Layouts ────────────────────────────────────────────────────────────

/// Builds the one tile a person has. See [_ZoomSessionScreenState._tileKeys].
typedef _TileBuilder =
    Widget Function(MaglisParticipant person, {bool isSmall});

class _SharedScreen extends StatelessWidget {
  final MaglisParticipant sharer;

  const _SharedScreen(this.sharer);

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (sharer.screenRenderer != null)
            InteractiveViewer(
              maxScale: 4,
              child: PersonPicture(sharer, kind: MaglisPicture.screen),
            ),
          PositionedDirectional(
            top: 8,
            start: 8,
            child: _Tag(
              icon: Icons.screen_share_rounded,
              iconColor: ZoomPalette.speakingGreen,
              text: context.l10n.roomScreenOf(sharer.nameIn(context.l10n)),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A person or a screen large, and the people small below it, or beside it
/// where the screen is wider than high.
class _FocusStage extends StatelessWidget {
  final Widget large;
  final List<MaglisParticipant> people;
  final _TileBuilder tile;

  const _FocusStage({
    required this.large,
    required this.people,
    required this.tile,
  });

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final bool isBeside = screen.width >= 680 || screen.width > screen.height;
    // Three fit on any phone, more can be scrolled.
    final double width = isBeside
        ? 168
        : ((screen.width - 12 - 6 * (people.length - 1)) / people.length).clamp(
            96,
            124,
          );
    final strip = SizedBox(
      width: isBeside ? width : null,
      height: isBeside ? null : 96,
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: isBeside ? Axis.vertical : Axis.horizontal,
          child: Flex(
            direction: isBeside ? Axis.vertical : Axis.horizontal,
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              for (final person in people)
                SizedBox(
                  key: ValueKey(person.id),
                  width: width,
                  height: isBeside ? 108 : 96,
                  child: tile(person, isSmall: true),
                ),
            ],
          ),
        ),
      ),
    );
    return Flex(
      direction: isBeside ? Axis.horizontal : Axis.vertical,
      spacing: 6,
      children: [
        Expanded(child: SizedBox.expand(child: large)),
        strip,
      ],
    );
  }
}

/// A small picture above the large one. It rests in a corner, and can be
/// dragged to another one when it covers something.
class _CornerPicture extends StatefulWidget {
  final AlignmentDirectional corner;
  final ValueChanged<AlignmentDirectional> onMoved;
  final Widget child;

  const _CornerPicture({
    required this.corner,
    required this.onMoved,
    required this.child,
  });

  @override
  State<_CornerPicture> createState() => _CornerPictureState();
}

class _CornerPictureState extends State<_CornerPicture> {
  static const double _margin = 8;

  /// Where the finger holds it, null while it rests.
  Offset? _held;

  /// Upright like the phone, or lying like it.
  static Size _sizeIn(Size area) {
    final double short = (area.shortestSide * 0.28).clamp(84, 168);
    return area.width > area.height
        ? Size(short * 4 / 3, short)
        : Size(short, short * 4 / 3);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final direction = Directionality.of(context);
      final size = _sizeIn(box.biggest);
      final ways = Size(
        max(0, box.maxWidth - size.width - 2 * _margin),
        max(0, box.maxHeight - size.height - 2 * _margin),
      );
      Offset inside(Offset at) =>
          Offset(at.dx.clamp(0, ways.width), at.dy.clamp(0, ways.height));

      void drop(Velocity velocity) {
        final held = _held;
        if (held == null) return;
        // Thrown towards a corner it lands there, as far as it may be.
        final at = held + velocity.pixelsPerSecond * 0.12;
        final bool isRight = at.dx > ways.width / 2;
        setState(() => _held = null);
        widget.onMoved(
          AlignmentDirectional(
            isRight == (direction == TextDirection.ltr) ? 1 : -1,
            at.dy > ways.height / 2 ? 1 : -1,
          ),
        );
      }

      final at = inside(
        _held ?? widget.corner.resolve(direction).alongSize(ways),
      );
      return Stack(
        children: [
          AnimatedPositioned(
            duration: _held == null ? UiMotion.normal : Duration.zero,
            curve: Curves.easeOutCubic,
            left: _margin + at.dx,
            top: _margin + at.dy,
            width: size.width,
            height: size.height,
            child: GestureDetector(
              onPanStart: (_) => setState(() => _held = at),
              onPanUpdate: (details) =>
                  setState(() => _held = inside((_held ?? at) + details.delta)),
              onPanEnd: (details) => drop(details.velocity),
              onPanCancel: () => drop(Velocity.zero),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: widget.child,
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Balanced Zoom Gallery grid for 2, 3, or 4 participants.
class _GalleryStage extends StatelessWidget {
  final List<MaglisParticipant> participants;
  final _TileBuilder tile;
  final bool isDesktopWide;

  const _GalleryStage(
    this.participants, {
    required this.tile,
    required this.isDesktopWide,
  });

  static const Widget _gap = SizedBox.square(dimension: 6);

  Widget _row(List<MaglisParticipant> people) => Row(
    children: [
      for (final (i, person) in people.indexed) ...[
        if (i > 0) _gap,
        Expanded(child: tile(person)),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final people = participants;
      final bool isWide = box.maxWidth > box.maxHeight;
      if (people.length == 2) {
        return isWide || isDesktopWide
            ? _row(people)
            : Column(
                children: [
                  Expanded(child: tile(people[0])),
                  _gap,
                  Expanded(child: tile(people[1])),
                ],
              );
      }
      if (people.length == 3) {
        if (isWide) {
          // Balanced 3-up horizontal layout on landscape/tablet
          return _row(people);
        }
        // Balanced Zoom 3-up pyramid on portrait: 2 on top, 1 centered below
        return Column(
          children: [
            Expanded(child: _row(people.sublist(0, 2))),
            _gap,
            Expanded(
              child: Row(
                children: [
                  const Spacer(flex: 1),
                  Expanded(flex: 4, child: tile(people[2])),
                  const Spacer(flex: 1),
                ],
              ),
            ),
          ],
        );
      }
      return Column(
        children: [
          Expanded(child: _row(people.sublist(0, 2))),
          _gap,
          Expanded(child: _row(people.sublist(2))),
        ],
      );
    },
  );
}

/// Full-bleed self tile matching real Zoom Workplace when waiting alone:
/// pure black stage, centered rounded-square initial avatar, tiny name tag.
/// Invite is accessed cleanly inside Participants & More.
class _AloneStage extends StatelessWidget {
  final MaglisParticipant? me;
  final _TileBuilder tile;
  final bool showInvite;
  final VoidCallback onDismissInvite;

  const _AloneStage({
    required this.me,
    required this.tile,
    required this.showInvite,
    required this.onDismissInvite,
  });

  @override
  Widget build(BuildContext context) {
    return me == null ? const SizedBox.shrink() : tile(me!);
  }
}

class _CompactInvitePill extends StatefulWidget {
  final VoidCallback onDismiss;

  const _CompactInvitePill({required this.onDismiss});

  @override
  State<_CompactInvitePill> createState() => _CompactInvitePillState();
}

class _CompactInvitePillState extends State<_CompactInvitePill> {
  bool _copied = false;

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final maglis = MaglisController.instance;
    final url = MaglisLinkService.formatUrl(maglis.roomCode);
    final displayHost = url.split('//').last;

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 2, 4),
      decoration: BoxDecoration(
        color: ZoomPalette.barBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => _copy(url),
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 4, 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.roomAloneTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.3),
                        style: UiType.display(Colors.white, size: 12.5),
                      ),
                      const SizedBox(height: 1),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              _copied ? l10n.meetingLinkCopied : displayHost,
                              textDirection: _copied
                                  ? null
                                  : TextDirection.ltr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textScaler: MediaQuery.textScalerOf(
                                context,
                              ).clamp(maxScaleFactor: 1.3),
                              style: UiType.body(
                                _copied
                                    ? ZoomPalette.speakingGreen
                                    : ZoomPalette.blueBright,
                                size: 11.5,
                                height: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 13,
                            color: _copied
                                ? ZoomPalette.speakingGreen
                                : ZoomPalette.blueBright,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: _SmallButton(
              l10n.meetingInvite,
              icon: Icons.person_add_alt_1_rounded,
              color: ZoomPalette.blue,
              onTap: () => shareZoomInvite(
                code: maglis.roomCode,
                title: maglis.meetingTitle,
              ),
            ),
          ),
          _BarIcon(
            Icons.close_rounded,
            label: l10n.close,
            color: ZoomPalette.textSecondary,
            size: 18,
            onTap: widget.onDismiss,
          ),
        ],
      ),
    );
  }
}

// ── Video Tile ───────────────────────────────────────────────────────────────

class _Tag extends StatelessWidget {
  final IconData? icon;
  final Color iconColor;
  final String text;
  final bool isSmall;

  const _Tag({
    this.icon,
    this.iconColor = Colors.white,
    required this.text,
    this.isSmall = false,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: isSmall ? 5 : 7,
      vertical: isSmall ? 2 : 3,
    ),
    decoration: BoxDecoration(
      color: const Color(0x9E000000),
      borderRadius: BorderRadius.circular(isSmall ? 4 : 6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon case final icon?) ...[
          Icon(icon, size: isSmall ? 12 : 14.5, color: iconColor),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.3),
            style: UiType.display(
              Colors.white,
              size: isSmall ? 10.5 : 12,
              weight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );
}

class _VideoTile extends StatefulWidget {
  final MaglisParticipant person;
  final bool isSmall;
  final bool isPinned;
  final VoidCallback onUnpin;
  final VoidCallback onPinToggle;

  /// Held, or clicked with the other mouse button, at a place on the screen.
  final ValueChanged<Offset> onMenu;

  const _VideoTile(
    this.person, {
    super.key,
    required this.isSmall,
    required this.isPinned,
    required this.onUnpin,
    required this.onPinToggle,
    required this.onMenu,
  });

  @override
  State<_VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<_VideoTile> {
  Offset? _downAt;
  bool _armedForDoubleTap = false;
  Timer? _doubleTapTimer;

  @override
  void dispose() {
    _doubleTapTimer?.cancel();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent e) => _downAt = e.position;

  void _onPointerUp(PointerUpEvent e) {
    final down = _downAt;
    _downAt = null;
    if (down == null || (e.position - down).distance > 14) return;
    if (_armedForDoubleTap) {
      _doubleTapTimer?.cancel();
      _armedForDoubleTap = false;
      widget.onPinToggle();
    } else {
      _armedForDoubleTap = true;
      _doubleTapTimer?.cancel();
      _doubleTapTimer = Timer(
        const Duration(milliseconds: 320),
        () => _armedForDoubleTap = false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    final isSmall = widget.isSmall;
    final isPinned = widget.isPinned;
    final l10n = context.l10n;
    final double inset = isSmall ? 5 : 8;
    final double radius = isSmall ? 6 : 10;

    void openMenu(Offset at) {
      // A screen reader presses without a place.
      final box = context.findRenderObject()! as RenderBox;
      widget.onMenu(
        at == Offset.zero ? box.localToGlobal(box.size.center(at)) : at,
      );
    }

    return Semantics(
      container: true,
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerUp,
        child: GestureDetector(
          onLongPressStart: (details) => openMenu(details.globalPosition),
          onSecondaryTapUp: (details) => openMenu(details.globalPosition),
          child: Container(
            decoration: BoxDecoration(
              color: ZoomPalette.stageBg,
              borderRadius: BorderRadius.circular(radius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (p.hasVideoFrame)
                  PersonPicture(p)
                else
                  Center(
                    child: Padding(
                      padding: EdgeInsets.all(isSmall ? 8 : 24),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: MeetingAvatar(
                          id: p.id,
                          name: p.displayName,
                          radius: isSmall ? 22 : 44,
                        ),
                      ),
                    ),
                  ),
                // All in the same corner: our small picture may be in the other.
                PositionedDirectional(
                  top: isPinned ? 0 : inset,
                  start: isPinned ? 0 : inset,
                  child: Row(
                    children: [
                      if (isPinned)
                        _PinMark(isSmall: isSmall, onTap: widget.onUnpin),
                      if (p.handRaised)
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: isSmall ? 5 : 7,
                            vertical: isSmall ? 3 : 4,
                          ),
                          margin: const EdgeInsetsDirectional.only(end: 6),
                          decoration: BoxDecoration(
                            color: ZoomPalette.handAmber,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Icon(
                            Icons.back_hand_rounded,
                            size: isSmall ? 12 : 15,
                            color: Colors.black87,
                          ),
                        ),
                      if (!p.isConnected && !p.isLocal)
                        Container(
                          width: 24,
                          height: 24,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            shape: BoxShape.circle,
                          ),
                          child: const CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: Colors.white70,
                          ),
                        )
                      else if (p.isPictureHeldBack)
                        const WeakConnectionBadge(),
                    ],
                  ),
                ),
                PositionedDirectional(
                  start: inset,
                  end: inset,
                  bottom: inset,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _Tag(
                      icon: p.micMuted
                          ? Icons.mic_off_rounded
                          : p.isReciting
                          ? Icons.graphic_eq_rounded
                          : null,
                      iconColor: p.micMuted
                          ? ZoomPalette.mutedRed
                          : ZoomPalette.speakingGreen,
                      text: [
                        p.nameIn(l10n),
                        if (!isSmall && p.isLocal && p.displayName.isNotEmpty)
                          l10n.roomYou,
                        if (!isSmall && p.isHost) l10n.roomHost,
                      ].join(' · '),
                      isSmall: isSmall,
                    ),
                  ),
                ),
                _TileEdge(id: p.id, isReciting: p.isReciting, radius: radius),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// We pinned them, and a press lets them go again.
class _PinMark extends StatelessWidget {
  final bool isSmall;
  final VoidCallback onTap;

  const _PinMark({required this.isSmall, required this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.l10n.roomUnpin,
    onPressed: onTap,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    padding: EdgeInsets.zero,
    icon: Container(
      padding: EdgeInsets.all(isSmall ? 5 : 7),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.push_pin_rounded,
        size: isSmall ? 15 : 18,
        color: Colors.white,
      ),
    ),
  );
}

/// The edge of a tile, green while the person speaks or recites. It listens by
/// itself: speaking changes at every other word, and the picture below must not
/// be built again for it.
class _TileEdge extends StatefulWidget {
  final String id;
  final bool isReciting;
  final double radius;

  const _TileEdge({
    required this.id,
    required this.isReciting,
    required this.radius,
  });

  @override
  State<_TileEdge> createState() => _TileEdgeState();
}

class _TileEdgeState extends State<_TileEdge> {
  final _speakers = MaglisController.instance.speakers;
  late bool _isSpeaking = _speakers.value.contains(widget.id);

  @override
  void initState() {
    super.initState();
    _speakers.addListener(_listen);
  }

  @override
  void dispose() {
    _speakers.removeListener(_listen);
    super.dispose();
  }

  void _listen() {
    final isSpeaking = _speakers.value.contains(widget.id);
    if (isSpeaking != _isSpeaking) setState(() => _isSpeaking = isSpeaking);
  }

  @override
  Widget build(BuildContext context) {
    final bool isGreen = _isSpeaking || widget.isReciting;
    return IgnorePointer(
      child: AnimatedContainer(
        duration: UiMotion.fast,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: isGreen ? ZoomPalette.speakingGreen : Colors.transparent,
            width: isGreen ? 3 : 0,
          ),
        ),
      ),
    );
  }
}

// ── Incoming Message / Reaction Toast ────────────────────────────────────────

class _MessagePreview extends StatefulWidget {
  const _MessagePreview();

  @override
  State<_MessagePreview> createState() => _MessagePreviewState();
}

class _MessagePreviewState extends State<_MessagePreview> {
  final _maglis = MaglisController.instance;
  int _seen = 0;
  MaglisChatMessage? _message;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _seen = _maglis.chatMessages.length;
    _maglis.sessionListenable.addListener(_look);
  }

  @override
  void dispose() {
    _maglis.sessionListenable.removeListener(_look);
    _timer?.cancel();
    super.dispose();
  }

  void _look() {
    final messages = _maglis.chatMessages;
    if (messages.length <= _seen) {
      _seen = messages.length;
      return;
    }
    _seen = messages.length;
    final message = messages.last;
    final bool isReaction = ZoomMoreSheet.reactions.contains(message.text);
    if (message.isLocal && !isReaction) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true) && !isReaction) return;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _message = null);
    });
    setState(() => _message = message);
  }

  @override
  Widget build(BuildContext context) {
    final message = _message;
    return AnimatedSwitcher(
      duration: UiMotion.slow,
      child: message == null
          ? const SizedBox.shrink()
          : _bubble(context, message),
    );
  }

  Widget _bubble(BuildContext context, MaglisChatMessage message) {
    final String sender = message.isLocal
        ? context.l10n.roomYou
        : message.senderName.isEmpty
        ? context.l10n.roomGuest
        : message.senderName;
    if (ZoomMoreSheet.reactions.contains(message.text)) {
      return TweenAnimationBuilder<double>(
        key: ValueKey(message.id),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutBack,
        builder: (context, t, child) => Transform.translate(
          offset: Offset(0, (1 - t) * 44),
          child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message.text, style: const TextStyle(fontSize: 52)),
            const SizedBox(height: 4),
            _Tag(text: sender),
          ],
        ),
      );
    }
    return Material(
      key: ValueKey(message.id),
      color: ZoomPalette.barGlass,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          setState(() => _message = null);
          unawaited(ZoomChatSheet.show(context));
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
          child: Row(
            children: [
              MeetingAvatar(
                id: message.senderId,
                name: message.senderName,
                radius: 16,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sender,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiType.display(ZoomPalette.textSecondary, size: 12),
                    ),
                    Text(
                      message.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiType.body(Colors.white, size: 13.5, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Unified Toolbar (Mobile & Desktop 3-Zone) ────────────────────────────────

class _ZoomToolbar extends StatelessWidget {
  final bool isDesktopWide;
  final int people;
  final int alertCount;
  final VoidCallback onOpenMushaf;
  final VoidCallback onMore;

  const _ZoomToolbar({
    required this.isDesktopWide,
    required this.people,
    this.alertCount = 0,
    required this.onOpenMushaf,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    final bool isMuted = maglis.isMicMuted;
    final bool hasVideo = maglis.isVideoOn;
    final int unread = maglis.unreadChatCount;

    final mute = _ZoomToolItem(
      icon: isMuted ? Icons.mic_off_outlined : Icons.mic_none_rounded,
      label: isMuted ? l10n.meetingUnmute : l10n.meetingMute,
      iconColor: isMuted ? ZoomPalette.mutedRed : Colors.white,
      labelColor: isMuted ? ZoomPalette.mutedRed : Colors.white,
      onTap: () => unawaited(maglis.toggleMic()),
    );
    final video = _ZoomToolItem(
      icon: hasVideo ? Icons.videocam_outlined : Icons.videocam_off_outlined,
      label: hasVideo ? l10n.roomStopVideo : l10n.roomStartVideo,
      iconColor: hasVideo ? Colors.white : ZoomPalette.mutedRed,
      labelColor: hasVideo ? Colors.white : ZoomPalette.mutedRed,
      onTap: () => unawaited(toggleVideoOrTell(context)),
    );
    final mushaf = _ZoomToolItem(
      icon: Icons.menu_book_rounded,
      label: l10n.surahMushafView,
      iconColor: ZoomPalette.mushafTeal,
      labelColor: ZoomPalette.mushafTeal,
      isShareSlot: true,
      onTap: onOpenMushaf,
    );
    final participantsItem = _ZoomToolItem(
      icon: Icons.people_outline_rounded,
      label: l10n.roomPeople,
      iconColor: Colors.white,
      labelColor: Colors.white,
      countText: l10n.digits(people),
      alertDot: alertCount > 0,
      onTap: () => ZoomParticipantsSheet.show(context),
    );
    final chat = _ZoomToolItem(
      icon: Icons.chat_bubble_outline_rounded,
      label: l10n.roomChat,
      iconColor: Colors.white,
      labelColor: Colors.white,
      countText: unread > 0 ? l10n.digits(unread) : null,
      isCountRed: true,
      onTap: () => ZoomChatSheet.show(context),
    );
    final more = _ZoomToolItem(
      icon: maglis.handRaised
          ? Icons.back_hand_rounded
          : Icons.more_horiz_rounded,
      label: l10n.homeMore,
      iconColor: maglis.handRaised ? ZoomPalette.handAmber : Colors.white,
      labelColor: maglis.handRaised ? ZoomPalette.handAmber : Colors.white,
      onTap: onMore,
    );

    return Container(
      color: ZoomPalette.barBg,
      padding: isDesktopWide
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 4)
          : const EdgeInsets.fromLTRB(4, 3, 4, 3),
      child: isDesktopWide
          ? Row(
              children: [
                SizedBox(width: 170, child: Row(children: [mute, video])),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Row(
                        children: [
                          participantsItem,
                          chat,
                          mushaf,
                          _ZoomToolItem(
                            icon: Icons.back_hand_outlined,
                            label: maglis.handRaised
                                ? l10n.roomLowerHand
                                : l10n.roomRaiseHand,
                            iconColor: maglis.handRaised
                                ? ZoomPalette.handAmber
                                : Colors.white,
                            labelColor: maglis.handRaised
                                ? ZoomPalette.handAmber
                                : ZoomPalette.textSecondary,
                            onTap: maglis.toggleHandRaise,
                          ),
                          more,
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(
                  width: 112,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _EndButton(),
                  ),
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [mute, video, mushaf, participantsItem, chat, more],
            ),
    );
  }
}

class _ZoomToolItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color iconColor;
  final Color labelColor;
  final bool isShareSlot;
  final String? countText;
  final bool isCountRed;
  final bool alertDot;
  final VoidCallback onTap;

  const _ZoomToolItem({
    required this.icon,
    required this.label,
    this.iconColor = Colors.white,
    this.labelColor = ZoomPalette.textSecondary,
    this.isShareSlot = false,
    this.countText,
    this.isCountRed = false,
    this.alertDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Widget iconBox = isShareSlot
        ? Container(
            width: 30,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: ZoomPalette.mushafTeal,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(icon, color: Colors.black, size: 17),
          )
        : SizedBox(
            width: 28,
            height: 26,
            child: Center(child: Icon(icon, color: iconColor, size: 23)),
          );

    return Expanded(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      iconBox,
                      if (alertDot)
                        PositionedDirectional(
                          start: -4,
                          top: -3,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: ZoomPalette.handAmber,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: ZoomPalette.barBg,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      if (countText case final count?)
                        PositionedDirectional(
                          end: -8,
                          top: -4,
                          child: isCountRed
                              ? Container(
                                  constraints: const BoxConstraints(
                                    minWidth: 16,
                                  ),
                                  height: 16,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: ZoomPalette.endRed,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    count,
                                    textScaler: TextScaler.noScaling,
                                    style: UiType.display(
                                      Colors.white,
                                      size: 10,
                                      height: 1.0,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                )
                              : Text(
                                  count,
                                  textScaler: TextScaler.noScaling,
                                  style: UiType.display(
                                    ZoomPalette.textSecondary,
                                    size: 10.5,
                                    height: 1.0,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  SizedBox(
                    height: 14,
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.1),
                        style: UiType.body(
                          labelColor,
                          size: 10.5,
                          height: 1.1,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
