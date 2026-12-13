import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/enums.dart';
import '../meeting_ui_config.dart';
import 'meeting_panels.dart';
import 'meeting_ui_scope.dart';

/// The row of meeting controls: microphone, camera, sharing, panels, the
/// application's own [actions], and hang up. Icons only.
class MeetingControlsBar extends StatelessWidget {
  /// Creates the bar.
  const MeetingControlsBar({
    super.key,
    this.actions = const [],
    this.panels = const [],
    this.openPanel,
    this.onTogglePanel,
    this.onHangUp,
  });

  /// Application buttons, placed before hang up.
  final List<MeetingAction> actions;

  /// Panel buttons (built-in chat / participants and application panels),
  /// as `(id, icon, badge, tooltip)`.
  final List<({String id, Widget icon, int badge, String? tooltip})> panels;

  /// Id of the panel currently open.
  final String? openPanel;

  /// Toggles a panel by id.
  final ValueChanged<String>? onTogglePanel;

  /// Replaces the default hang-up behavior.
  final VoidCallback? onHangUp;

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final c = scope.controller;
    final f = scope.features;
    final labels = scope.labels;
    final theme = scope.theme;
    final micOff = c.micOff;
    final hostEnds = c.isHost && f.hostEndsForAll;

    final buttons = <Widget>[
      if (f.microphone)
        MeetingIconButton(
          icon: scope.icon(
            micOff ? MeetingIconKind.micOff : MeetingIconKind.micOn,
            color: micOff ? theme.danger : theme.foreground,
          ),
          danger: micOff,
          active: !micOff,
          tooltip: micOff ? labels.micOn : labels.micOff,
          onPressed: c.toggleMic,
        ),
      if (f.camera)
        MeetingIconButton(
          icon: scope.icon(
            c.videoEnabled ? MeetingIconKind.cameraOn : MeetingIconKind.cameraOff,
            color: c.videoEnabled ? theme.foreground : theme.danger,
          ),
          danger: !c.videoEnabled,
          active: c.videoEnabled,
          tooltip: c.videoEnabled ? labels.cameraOff : labels.cameraOn,
          onPressed: c.toggleCamera,
        ),
      if (f.camera && f.flipCamera && _isMobile && c.videoEnabled)
        MeetingIconButton(
          icon: scope.icon(MeetingIconKind.flipCamera),
          tooltip: labels.flipCamera,
          onPressed: c.flipCamera,
        ),
      if (f.screenShare)
        MeetingIconButton(
          icon: scope.icon(c.isScreenSharing
              ? MeetingIconKind.screenShareStop
              : MeetingIconKind.screenShare),
          active: c.isScreenSharing,
          tooltip:
              c.isScreenSharing ? labels.stopScreenShare : labels.screenShare,
          onPressed: c.toggleScreenShare,
        ),
      for (final panel in panels)
        MeetingIconButton(
          icon: panel.icon,
          active: openPanel == panel.id,
          badgeCount: panel.badge,
          tooltip: panel.tooltip,
          onPressed: () => onTogglePanel?.call(panel.id),
        ),
      if (f.deviceSettings)
        MeetingIconButton(
          icon: scope.icon(MeetingIconKind.devices),
          tooltip: labels.devices,
          onPressed: () => showMeetingDevicesSheet(context),
        ),
      for (final action in actions)
        MeetingIconButton(
          icon: action.icon,
          active: action.active,
          badgeCount: action.badgeCount,
          tooltip: action.tooltip,
          onPressed: action.onPressed,
        ),
      MeetingIconButton(
        icon: scope.icon(MeetingIconKind.hangUp, color: Colors.white),
        solidDanger: true,
        tooltip: hostEnds ? labels.endForAll : labels.leave,
        onPressed: onHangUp ?? (hostEnds ? c.endForAll : c.leave),
      ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: theme.background,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: theme.panel,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: theme.foreground.withValues(alpha: 0.09)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < buttons.length; i++) ...[
                  if (i > 0) SizedBox(width: i == buttons.length - 1 ? 12 : 8),
                  buttons[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Title, connection status, participant count and the application's
/// top-bar [actions].
class MeetingTopBar extends StatelessWidget {
  /// Creates the bar.
  const MeetingTopBar({
    super.key,
    this.title,
    this.leading,
    this.actions = const [],
  });

  /// Meeting title (application data, shown as is).
  final String? title;

  /// Widget before the title (a logo).
  final Widget? leading;

  /// Application buttons at the end.
  final List<MeetingAction> actions;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final c = scope.controller;
    final theme = scope.theme;
    final state = c.connectionState;
    final ok = state == RoomConnectionState.connected;
    final reconnecting = state == RoomConnectionState.reconnecting ||
        state == RoomConnectionState.connecting;
    final statusColor = ok
        ? theme.connected
        : reconnecting
            ? theme.warning
            : theme.danger;

    final status = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (reconnecting)
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: statusColor,
              ),
            )
          else
            Container(
              width: 8,
              height: 8,
              decoration:
                  BoxDecoration(color: statusColor, shape: BoxShape.circle),
            ),
          const SizedBox(width: 6),
          Text(
            ok
                ? scope.texts.connected
                : reconnecting
                    ? scope.texts.reconnecting
                    : scope.texts.disconnected,
            style: TextStyle(
              color: statusColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 10),
          scope.icon(MeetingIconKind.participants,
              color: theme.foreground.withValues(alpha: 0.7), size: 13),
          const SizedBox(width: 4),
          Text(
            '${c.participants.length}',
            style: TextStyle(
              color: theme.foreground.withValues(alpha: 0.75),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    final text = title;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: theme.surface,
        border: Border(
          bottom: BorderSide(color: theme.foreground.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (text != null && text.isNotEmpty) ...[
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.foreground,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                status,
              ],
            ),
          ),
          if (scope.features.connectionLog) ...[
            MeetingIconButton(
              size: 38,
              icon: scope.icon(MeetingIconKind.connectionLog,
                  color: theme.foreground.withValues(alpha: 0.75), size: 19),
              tooltip: scope.labels.connectionLog,
              onPressed: () => showMeetingLogsSheet(context),
            ),
            const SizedBox(width: 8),
          ],
          for (final action in actions) ...[
            MeetingIconButton(
              size: 38,
              icon: action.icon,
              active: action.active,
              badgeCount: action.badgeCount,
              tooltip: action.tooltip,
              onPressed: action.onPressed,
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// Opens the device pickers: a sheet on phones, a dialog on wide screens.
Future<void> showMeetingDevicesSheet(BuildContext context) {
  final scope = MeetingUiScope.of(context);
  Widget body(BuildContext _) => _Rescope(scope: scope, child: const MeetingDevicesPanel());
  if (MediaQuery.sizeOf(context).width >= scope.theme.wideBreakpoint) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: scope.theme.panel,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(scope.theme.radius)),
        child: SizedBox(width: 420, child: body(ctx)),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: scope.theme.panel,
    shape: RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(scope.theme.radius + 4)),
    ),
    builder: body,
  );
}

/// Opens the connection log.
Future<void> showMeetingLogsSheet(BuildContext context) {
  final scope = MeetingUiScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: scope.theme.panel,
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: _Rescope(scope: scope, child: const MeetingLogsPanel()),
    ),
  );
}

/// Opens [child] as a bottom sheet that still sees the meeting scope.
Future<void> showMeetingSheet(
  BuildContext context,
  Widget Function(BuildContext context, VoidCallback close) builder, {
  double heightFactor = 0.72,
}) {
  final scope = MeetingUiScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: scope.theme.panel,
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(context).height * heightFactor,
      child: _Rescope(
        scope: scope,
        child: Builder(
          builder: (inner) => builder(inner, () => Navigator.pop(ctx)),
        ),
      ),
    ),
  );
}

/// Routes (sheets, dialogs) live outside the screen's widget tree: carry the
/// scope over and rebuild with the controller.
class _Rescope extends StatelessWidget {
  const _Rescope({required this.scope, required this.child});

  final MeetingUiScope scope;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: scope.controller,
      builder: (_, __) => MeetingUiScope(
        controller: scope.controller,
        features: scope.features,
        theme: scope.theme,
        icons: scope.icons,
        labels: scope.labels,
        texts: scope.texts,
        child: child,
      ),
    );
  }
}
