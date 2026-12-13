import 'dart:async';

import 'package:flutter/material.dart';

import '../meeting_models.dart';
import '../meeting_room_controller.dart';
import '../meeting_ui_config.dart';
import 'meeting_bars.dart';
import 'meeting_panels.dart';
import 'meeting_ui_scope.dart';
import 'meeting_video_stage.dart';

/// A complete, ready-made meeting screen.
///
/// Buttons are icons; titles, device sections and connection states are
/// English by default and can be translated with [texts].
///
/// Customize it without forking:
/// * [features] turns built-in parts on and off;
/// * [theme] and [icons] change the look and the artwork;
/// * [texts] changes the words, [labels] adds button tooltips;
/// * [controlActions] and [topBarActions] add your own buttons;
/// * [panels] adds your own side panels next to chat and participants;
/// * [stageBuilder] replaces the video grid when you want (a whiteboard, a
///   shared document, a Quran page) and can go full screen;
/// * [phaseBuilder] replaces the connecting / waiting / failed screens.
///
/// ```dart
/// final controller = MeetingRoomController(
///   connector: NostrMeetingConnector(
///     roomId: 'class-42', password: 'secret', isHost: true,
///     relays: [Uri.parse('wss://relay.damus.io')]),
///   expectHost: true,
/// )..join(displayName: 'Ahmad');
///
/// MeetingRoomView(controller: controller, title: 'Class 42');
/// ```
class MeetingRoomView extends StatefulWidget {
  /// Creates the screen. The [controller] is owned by the caller.
  const MeetingRoomView({
    super.key,
    required this.controller,
    this.title,
    this.leading,
    this.features = const MeetingFeatures(),
    this.theme = const MeetingRoomTheme(),
    this.icons = const MeetingIcons(),
    this.labels = const MeetingLabels(),
    this.texts = const MeetingTexts(),
    this.controlActions,
    this.topBarActions,
    this.panels,
    this.stageBuilder,
    this.phaseBuilder,
    this.onNotice,
    this.onEnded,
    this.listenables = const [],
  });

  /// The meeting.
  final MeetingRoomController controller;

  /// Title in the top bar (your data, shown as is).
  final String? title;

  /// Widget before the title, such as a logo.
  final Widget? leading;

  /// Built-in parts to show.
  final MeetingFeatures features;

  /// Colors and shapes.
  final MeetingRoomTheme theme;

  /// Icon artwork.
  final MeetingIcons icons;

  /// Optional tooltips (none by default).
  final MeetingLabels labels;

  /// Titles, section names and states; English by default.
  final MeetingTexts texts;

  /// Extra buttons in the controls bar, before hang up.
  final MeetingActionsBuilder? controlActions;

  /// Extra buttons at the end of the top bar.
  final MeetingActionsBuilder? topBarActions;

  /// Extra side panels.
  final MeetingPanelsBuilder? panels;

  /// Custom stage content; null keeps the video grid.
  final MeetingStageBuilder? stageBuilder;

  /// Custom screens for the phases before `connected`.
  final MeetingPhaseBuilder? phaseBuilder;

  /// Shows a notice (camera failed, ...). By default a snack bar with the
  /// matching [texts] entry appears; pass this to show your own.
  final void Function(BuildContext context, MeetingNotice notice)? onNotice;

  /// Called once when the meeting ends; by default the route is popped.
  final VoidCallback? onEnded;

  /// Your own state objects; the screen rebuilds when they notify, so
  /// builders above can read them.
  final List<Listenable> listenables;

  @override
  State<MeetingRoomView> createState() => _MeetingRoomViewState();
}

class _MeetingRoomViewState extends State<MeetingRoomView> {
  static const _chatPanel = '__chat';
  static const _participantsPanel = '__participants';

  String? _openPanel;
  StreamSubscription<MeetingNotice>? _notices;
  bool _endHandled = false;

  @override
  void initState() {
    super.initState();
    _subscribe();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant MeetingRoomView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      unawaited(_notices?.cancel());
      _subscribe();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    unawaited(_notices?.cancel());
    super.dispose();
  }

  void _subscribe() {
    _notices = widget.controller.notices.listen(_showNotice);
  }

  void _onControllerChanged() {
    if (!widget.controller.isEnded || _endHandled || !mounted) return;
    _endHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final onEnded = widget.onEnded;
      if (onEnded != null) {
        onEnded();
      } else {
        Navigator.of(context).maybePop();
      }
    });
  }

  void _showNotice(MeetingNotice notice) {
    if (!mounted) return;
    final custom = widget.onNotice;
    if (custom != null) {
      custom(context, notice);
      return;
    }
    final texts = widget.texts;
    final (icon, message) = switch (notice.kind) {
      MeetingNoticeKind.cameraFailed => (
          MeetingIconKind.cameraOff,
          texts.cameraFailed
        ),
      MeetingNoticeKind.microphoneFailed => (
          MeetingIconKind.micOff,
          texts.microphoneFailed
        ),
      MeetingNoticeKind.screenShareFailed => (
          MeetingIconKind.screenShareStop,
          texts.screenShareFailed
        ),
      MeetingNoticeKind.deviceFailed => (
          MeetingIconKind.devices,
          texts.deviceFailed
        ),
      MeetingNoticeKind.actionFailed => (
          MeetingIconKind.failed,
          texts.actionFailed
        ),
    };
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: widget.theme.danger,
        content: Row(
          children: [
            widget.icons.icon(icon, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child:
                  Text(message, style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  List<MeetingPanel> _panels(BuildContext context, MeetingUiScope scope) {
    final c = widget.controller;
    final f = widget.features;
    return [
      if (f.chat)
        MeetingPanel(
          id: _chatPanel,
          icon: scope.icon(MeetingIconKind.chat),
          badgeCount: c.unreadChatCount,
          tooltip: widget.labels.chat,
          builder: (_, close) => MeetingChatPanel(onClose: close),
        ),
      if (f.participants)
        MeetingPanel(
          id: _participantsPanel,
          icon: scope.icon(MeetingIconKind.participants),
          tooltip: widget.labels.participants,
          builder: (_, close) => MeetingParticipantsPanel(onClose: close),
        ),
      ...?widget.panels?.call(context, c),
    ];
  }

  void _togglePanel(BuildContext context, MeetingPanel panel, bool wide) {
    final c = widget.controller;
    if (wide) {
      setState(() => _openPanel = _openPanel == panel.id ? null : panel.id);
      c.setChatOpen(_openPanel == _chatPanel);
      return;
    }
    if (panel.id == _chatPanel) c.setChatOpen(true);
    showMeetingSheet(context, panel.builder).whenComplete(() {
      if (panel.id == _chatPanel) c.setChatOpen(false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([c, ...widget.listenables]),
      builder: (context, _) {
        return MeetingUiScope(
          controller: c,
          features: widget.features,
          theme: widget.theme,
          icons: widget.icons,
          labels: widget.labels,
          texts: widget.texts,
          child: Builder(
            builder: (context) => Scaffold(
              backgroundColor: widget.theme.background,
              body: SafeArea(child: _body(context)),
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    final c = widget.controller;
    if (c.phase != MeetingPhase.connected) {
      final custom = widget.phaseBuilder?.call(context, c);
      if (custom != null) return custom;
      return MeetingStatusView(controller: c);
    }
    final scope = MeetingUiScope.of(context);
    final wide =
        MediaQuery.sizeOf(context).width >= widget.theme.wideBreakpoint;
    final panels = _panels(context, scope);
    final open = wide
        ? panels.where((p) => p.id == _openPanel).firstOrNull
        : null;
    final stage = widget.stageBuilder?.call(context, c);
    final immersive = stage?.immersive ?? false;

    return Column(
      children: [
        if (!immersive && widget.features.topBar)
          MeetingTopBar(
            title: widget.title,
            leading: widget.leading,
            actions: widget.topBarActions?.call(context, c) ?? const [],
          ),
        Expanded(
          child: Row(
            children: [
              Expanded(child: stage?.child ?? const MeetingVideoStage()),
              if (!immersive && open != null)
                SizedBox(
                  width: widget.theme.sidePanelWidth,
                  child: Builder(
                    builder: (context) => open.builder(context, () {
                      setState(() => _openPanel = null);
                      c.setChatOpen(false);
                    }),
                  ),
                ),
            ],
          ),
        ),
        if (!immersive)
          MeetingControlsBar(
            actions: widget.controlActions?.call(context, c) ?? const [],
            panels: [
              for (final p in panels)
                (id: p.id, icon: p.icon, badge: p.badgeCount, tooltip: p.tooltip),
            ],
            openPanel: wide ? _openPanel : null,
            onTogglePanel: (id) => _togglePanel(
              context,
              panels.firstWhere((p) => p.id == id),
              wide,
            ),
          ),
      ],
    );
  }
}

/// The screen shown while connecting, waiting for the host, or after a
/// failure.
class MeetingStatusView extends StatelessWidget {
  /// Creates the view.
  const MeetingStatusView({super.key, required this.controller});

  /// The meeting.
  final MeetingRoomController controller;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final fg = scope.theme.foreground;
    final phase = controller.phase;
    if (phase == MeetingPhase.ended) return const SizedBox.shrink();
    if (phase == MeetingPhase.connecting || phase == MeetingPhase.idle) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: scope.theme.accentOf(context)),
            const SizedBox(height: 16),
            Text(scope.texts.connecting, style: TextStyle(color: fg)),
          ],
        ),
      );
    }
    final failed = phase == MeetingPhase.failed;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              if (!failed)
                SizedBox(
                  width: 72,
                  height: 72,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scope.theme.warning,
                  ),
                ),
              scope.icon(
                failed ? MeetingIconKind.failed : MeetingIconKind.waiting,
                color: failed ? scope.theme.danger : scope.theme.warning,
                size: 36,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              failed
                  ? scope.texts.connectionFailed
                  : scope.texts.waitingForHost,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: fg,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (!failed) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                scope.texts.waitingForHostHint,
                textAlign: TextAlign.center,
                style: TextStyle(color: fg.withValues(alpha: 0.7)),
              ),
            ),
          ],
          if (!failed && controller.waitAttempt > 0) ...[
            const SizedBox(height: 10),
            Text(
              '${controller.waitAttempt}',
              style: TextStyle(color: fg.withValues(alpha: 0.5)),
            ),
          ],
          const SizedBox(height: 28),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (failed) ...[
                MeetingIconButton(
                  icon: scope.icon(MeetingIconKind.retry),
                  active: true,
                  tooltip: scope.labels.retry,
                  onPressed: controller.retry,
                ),
                const SizedBox(width: 12),
              ],
              if (scope.features.connectionLog) ...[
                MeetingIconButton(
                  icon: scope.icon(MeetingIconKind.connectionLog),
                  tooltip: scope.labels.connectionLog,
                  onPressed: () => showMeetingLogsSheet(context),
                ),
                const SizedBox(width: 12),
              ],
              MeetingIconButton(
                icon: scope.icon(MeetingIconKind.hangUp, color: Colors.white),
                solidDanger: true,
                tooltip: scope.labels.leave,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A ready-made lobby: name, microphone and camera choice, join.
class MeetingLobbyView extends StatefulWidget {
  /// Creates the lobby.
  const MeetingLobbyView({
    super.key,
    required this.onJoin,
    this.title,
    this.initialName = '',
    this.initialAudio = true,
    this.initialVideo = false,
    this.theme = const MeetingRoomTheme(),
    this.icons = const MeetingIcons(),
    this.texts = const MeetingTexts(),
  });

  /// Called with the choices.
  final void Function(String displayName, bool audio, bool video) onJoin;

  /// Meeting title (your data).
  final String? title;

  /// Prefilled name.
  final String initialName;

  /// Microphone on at start.
  final bool initialAudio;

  /// Camera on at start.
  final bool initialVideo;

  /// Colors.
  final MeetingRoomTheme theme;

  /// Icons.
  final MeetingIcons icons;

  /// Words.
  final MeetingTexts texts;

  @override
  State<MeetingLobbyView> createState() => _MeetingLobbyViewState();
}

class _MeetingLobbyViewState extends State<MeetingLobbyView> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initialName);
  late bool _audio = widget.initialAudio;
  late bool _video = widget.initialVideo;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _join() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    widget.onJoin(name, _audio, _video);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final icons = widget.icons;
    final accent = theme.accentOf(context);
    Widget toggle(bool on, MeetingIconKind onIcon, MeetingIconKind offIcon,
            VoidCallback tap) =>
        Material(
          color: on ? accent : theme.danger.withValues(alpha: 0.2),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: tap,
            child: SizedBox(
              width: 56,
              height: 56,
              child: Center(
                child: icons.icon(on ? onIcon : offIcon,
                    color: on ? Colors.white : theme.danger, size: 24),
              ),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: theme.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.title != null) ...[
                    Text(
                      widget.title!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.foreground,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  TextField(
                    controller: _name,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _join(),
                    style: TextStyle(color: theme.foreground),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: theme.button,
                      hintText: widget.texts.yourName,
                      hintStyle: TextStyle(
                          color: theme.foreground.withValues(alpha: 0.5)),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.all(12),
                        child: icons.icon(MeetingIconKind.person,
                            color: theme.foreground.withValues(alpha: 0.6)),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(theme.radius),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      toggle(_audio, MeetingIconKind.micOn,
                          MeetingIconKind.micOff,
                          () => setState(() => _audio = !_audio)),
                      const SizedBox(width: 20),
                      toggle(_video, MeetingIconKind.cameraOn,
                          MeetingIconKind.cameraOff,
                          () => setState(() => _video = !_video)),
                    ],
                  ),
                  const SizedBox(height: 28),
                  ListenableBuilder(
                    listenable: _name,
                    builder: (context, _) => FilledButton(
                      onPressed: _name.text.trim().isEmpty ? null : _join,
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.connected,
                        minimumSize: const Size(120, 52),
                        shape: const StadiumBorder(),
                      ),
                      child: icons.icon(MeetingIconKind.join,
                          color: Colors.white, size: 24),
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
