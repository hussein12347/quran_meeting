import 'package:flutter/material.dart';

import 'meeting_room_controller.dart';

/// Which built-in features the ready-made meeting screen offers.
///
/// Everything is on by default; turn off what the application does not
/// want, for example `MeetingFeatures(screenShare: false, chat: false)`.
@immutable
final class MeetingFeatures {
  /// Creates a feature set.
  const MeetingFeatures({
    this.microphone = true,
    this.camera = true,
    this.flipCamera = true,
    this.screenShare = true,
    this.chat = true,
    this.participants = true,
    this.deviceSettings = true,
    this.connectionLog = true,
    this.topBar = true,
    this.focusOnTap = true,
    this.hostEndsForAll = true,
  });

  /// Microphone button.
  final bool microphone;

  /// Camera button.
  final bool camera;

  /// Switch-camera button (phones, while the camera is on).
  final bool flipCamera;

  /// Screen sharing button.
  final bool screenShare;

  /// Built-in chat.
  final bool chat;

  /// Participants list.
  final bool participants;

  /// Microphone / speaker / camera pickers.
  final bool deviceSettings;

  /// Connection log button in the top bar.
  final bool connectionLog;

  /// Top bar with the title and the connection status.
  final bool topBar;

  /// Tapping a camera tile shows it large.
  final bool focusOnTap;

  /// The host's hang-up button ends the meeting for everybody; otherwise
  /// the host only leaves (and hands the room over).
  final bool hostEndsForAll;

  /// Returns a copy with the given values replaced.
  MeetingFeatures copyWith({
    bool? microphone,
    bool? camera,
    bool? flipCamera,
    bool? screenShare,
    bool? chat,
    bool? participants,
    bool? deviceSettings,
    bool? connectionLog,
    bool? topBar,
    bool? focusOnTap,
    bool? hostEndsForAll,
  }) =>
      MeetingFeatures(
        microphone: microphone ?? this.microphone,
        camera: camera ?? this.camera,
        flipCamera: flipCamera ?? this.flipCamera,
        screenShare: screenShare ?? this.screenShare,
        chat: chat ?? this.chat,
        participants: participants ?? this.participants,
        deviceSettings: deviceSettings ?? this.deviceSettings,
        connectionLog: connectionLog ?? this.connectionLog,
        topBar: topBar ?? this.topBar,
        focusOnTap: focusOnTap ?? this.focusOnTap,
        hostEndsForAll: hostEndsForAll ?? this.hostEndsForAll,
      );
}

/// Every icon the ready-made screen draws; see [MeetingIcons].
enum MeetingIconKind {
  micOn,
  micOff,
  cameraOn,
  cameraOff,
  flipCamera,
  screenShare,
  screenShareStop,
  chat,
  participants,
  devices,
  hangUp,
  connectionLog,
  close,
  send,
  host,
  self,
  speaker,
  systemDefault,
  copy,
  clear,
  retry,
  sharePaused,
  showAll,
  waiting,
  failed,
  empty,
  person,
  join,
}

/// Draws an icon of [kind]; return null to use the default.
typedef MeetingIconBuilder = Widget? Function(
    MeetingIconKind kind, Color color, double size);

/// Icons of the ready-made screen; pass [builder] to use your own artwork
/// (SVG, another icon font) for some or all of them.
@immutable
final class MeetingIcons {
  /// Creates an icon set.
  const MeetingIcons({this.builder});

  /// Optional override per icon.
  final MeetingIconBuilder? builder;

  static const Map<MeetingIconKind, IconData> _defaults = {
    MeetingIconKind.micOn: Icons.mic_rounded,
    MeetingIconKind.micOff: Icons.mic_off_rounded,
    MeetingIconKind.cameraOn: Icons.videocam_rounded,
    MeetingIconKind.cameraOff: Icons.videocam_off_rounded,
    MeetingIconKind.flipCamera: Icons.cameraswitch_rounded,
    MeetingIconKind.screenShare: Icons.screen_share_rounded,
    MeetingIconKind.screenShareStop: Icons.stop_screen_share_rounded,
    MeetingIconKind.chat: Icons.chat_bubble_outline_rounded,
    MeetingIconKind.participants: Icons.people_alt_rounded,
    MeetingIconKind.devices: Icons.tune_rounded,
    MeetingIconKind.hangUp: Icons.call_end_rounded,
    MeetingIconKind.connectionLog: Icons.terminal_rounded,
    MeetingIconKind.close: Icons.close_rounded,
    MeetingIconKind.send: Icons.send_rounded,
    MeetingIconKind.host: Icons.star_rounded,
    MeetingIconKind.self: Icons.person_pin_rounded,
    MeetingIconKind.speaker: Icons.volume_up_rounded,
    MeetingIconKind.systemDefault: Icons.settings_suggest_rounded,
    MeetingIconKind.copy: Icons.copy_rounded,
    MeetingIconKind.clear: Icons.delete_sweep_rounded,
    MeetingIconKind.retry: Icons.refresh_rounded,
    MeetingIconKind.sharePaused: Icons.pause_circle_outline_rounded,
    MeetingIconKind.showAll: Icons.close_fullscreen_rounded,
    MeetingIconKind.waiting: Icons.hourglass_top_rounded,
    MeetingIconKind.failed: Icons.cloud_off_rounded,
    MeetingIconKind.empty: Icons.forum_outlined,
    MeetingIconKind.person: Icons.person_rounded,
    MeetingIconKind.join: Icons.login_rounded,
  };

  /// The widget for [kind].
  Widget icon(MeetingIconKind kind, {required Color color, double size = 20}) =>
      builder?.call(kind, color, size) ??
      Icon(_defaults[kind], color: color, size: size);
}

/// The words the screen shows: panel titles, device sections and connection
/// states. English by default; pass your own to translate them. Buttons are
/// icons and use [MeetingLabels] for their optional tooltips.
@immutable
final class MeetingTexts {
  /// Creates the texts.
  const MeetingTexts({
    this.devices = 'Devices',
    this.microphone = 'Microphone',
    this.speaker = 'Speaker',
    this.camera = 'Camera',
    this.systemDefault = 'System default',
    this.noDevices = 'No devices found',
    this.chat = 'Chat',
    this.noMessages = 'No messages yet',
    this.messageHint = 'Type a message',
    this.participants = 'Participants',
    this.you = 'You',
    this.host = 'Host',
    this.connectionLog = 'Connection log',
    this.connected = 'Connected',
    this.reconnecting = 'Reconnecting…',
    this.disconnected = 'Disconnected',
    this.connecting = 'Connecting…',
    this.waitingForHost = 'Waiting for the host',
    this.waitingForHostHint =
        'You will join automatically when the meeting starts',
    this.connectionFailed = 'Could not connect',
    this.yourName = 'Your name',
    this.cameraFailed = 'Could not start the camera',
    this.microphoneFailed = 'Could not start the microphone',
    this.screenShareFailed = 'Could not share the screen',
    this.deviceFailed = 'Could not switch the device',
    this.actionFailed = 'Something went wrong',
  });

  /// Title of the device pickers.
  final String devices;

  /// Microphone section.
  final String microphone;

  /// Speaker section.
  final String speaker;

  /// Camera section.
  final String camera;

  /// The "let the system choose" device.
  final String systemDefault;

  /// A device section with nothing to pick.
  final String noDevices;

  /// Title of the chat.
  final String chat;

  /// Empty chat.
  final String noMessages;

  /// Hint of the message field.
  final String messageHint;

  /// Title of the participants list.
  final String participants;

  /// Marks the local participant.
  final String you;

  /// Marks the host.
  final String host;

  /// Title of the connection log.
  final String connectionLog;

  /// Top bar status while in the room.
  final String connected;

  /// Top bar status while the connection is restored.
  final String reconnecting;

  /// Top bar status without a connection.
  final String disconnected;

  /// First connection screen.
  final String connecting;

  /// A guest waits for the host.
  final String waitingForHost;

  /// Explanation under [waitingForHost].
  final String waitingForHostHint;

  /// Joining failed.
  final String connectionFailed;

  /// Hint of the lobby's name field.
  final String yourName;

  /// Notice: the camera could not start.
  final String cameraFailed;

  /// Notice: the microphone could not start.
  final String microphoneFailed;

  /// Notice: screen sharing could not start.
  final String screenShareFailed;

  /// Notice: a device could not be selected.
  final String deviceFailed;

  /// Notice: any other failure.
  final String actionFailed;
}

/// Optional words for button tooltips and screen readers, all null by default.
@immutable
final class MeetingLabels {
  /// Creates labels; every one is optional.
  const MeetingLabels({
    this.micOn,
    this.micOff,
    this.cameraOn,
    this.cameraOff,
    this.flipCamera,
    this.screenShare,
    this.stopScreenShare,
    this.chat,
    this.participants,
    this.devices,
    this.leave,
    this.endForAll,
    this.connectionLog,
    this.retry,
  });

  /// Tooltip of the microphone button while muted (turns it on).
  final String? micOn;

  /// Tooltip of the microphone button while live (mutes it).
  final String? micOff;

  /// Tooltip of the camera button while off.
  final String? cameraOn;

  /// Tooltip of the camera button while on.
  final String? cameraOff;

  /// Tooltip of the switch-camera button.
  final String? flipCamera;

  /// Tooltip of the share button.
  final String? screenShare;

  /// Tooltip of the share button while sharing.
  final String? stopScreenShare;

  /// Tooltip of the chat button.
  final String? chat;

  /// Tooltip of the participants button.
  final String? participants;

  /// Tooltip of the devices button.
  final String? devices;

  /// Tooltip of the hang-up button for guests.
  final String? leave;

  /// Tooltip of the hang-up button for the host.
  final String? endForAll;

  /// Tooltip of the log button.
  final String? connectionLog;

  /// Tooltip of the retry button.
  final String? retry;
}

/// Colors and shapes of the ready-made screen.
@immutable
final class MeetingRoomTheme {
  /// Creates a theme; [accent] defaults to the app's primary color.
  const MeetingRoomTheme({
    this.background = const Color(0xFF0E1014),
    this.surface = const Color(0xFF131720),
    this.panel = const Color(0xFF171C26),
    this.tile = const Color(0xFF1E2229),
    this.button = const Color(0xFF232A36),
    this.foreground = Colors.white,
    this.accent,
    this.danger = const Color(0xFFDC2626),
    this.connected = const Color(0xFF34D399),
    this.warning = const Color(0xFFFBBF24),
    this.radius = 16,
    this.sidePanelWidth = 340,
    this.wideBreakpoint = 700,
  });

  /// Page background.
  final Color background;

  /// Top bar.
  final Color surface;

  /// Controls bar, panels and sheets.
  final Color panel;

  /// Camera tiles.
  final Color tile;

  /// Inactive control buttons.
  final Color button;

  /// Icons and text on dark surfaces.
  final Color foreground;

  /// Active buttons, own messages, the local tile's border.
  final Color? accent;

  /// Hang-up and "off" states.
  final Color danger;

  /// Connected status.
  final Color connected;

  /// Reconnecting status.
  final Color warning;

  /// Corner radius of tiles and panels.
  final double radius;

  /// Width of the chat / participants panel on wide screens.
  final double sidePanelWidth;

  /// From this width on panels open beside the stage instead of as sheets.
  final double wideBreakpoint;

  /// [accent] or the app's primary color.
  Color accentOf(BuildContext context) =>
      accent ?? Theme.of(context).colorScheme.primary;
}

/// A button the application adds to the controls bar or the top bar.
@immutable
final class MeetingAction {
  /// Creates an action. [icon] is any widget (an `Icon`, an SVG, ...).
  const MeetingAction({
    required this.icon,
    required this.onPressed,
    this.active = false,
    this.badgeCount = 0,
    this.tooltip,
  });

  /// What the button shows.
  final Widget icon;

  /// Called on tap.
  final VoidCallback onPressed;

  /// Highlighted with the accent color.
  final bool active;

  /// Number shown on the button; 0 hides it.
  final int badgeCount;

  /// Optional tooltip (leave null for a text-free interface).
  final String? tooltip;
}

/// A side panel the application adds next to chat and participants: a
/// button in the controls bar toggles it; it opens beside the stage on
/// wide screens and as a bottom sheet on phones.
@immutable
final class MeetingPanel {
  /// Creates a panel.
  const MeetingPanel({
    required this.id,
    required this.icon,
    required this.builder,
    this.badgeCount = 0,
    this.tooltip,
  });

  /// Unique id among the panels.
  final String id;

  /// Button icon.
  final Widget icon;

  /// Panel body; `close` hides the panel.
  final Widget Function(BuildContext context, VoidCallback close) builder;

  /// Number shown on the button.
  final int badgeCount;

  /// Optional tooltip.
  final String? tooltip;
}

/// Custom content for the stage, returned by a [MeetingStageBuilder].
@immutable
final class MeetingStage {
  /// Creates stage content.
  const MeetingStage({required this.child, this.immersive = false});

  /// Replaces the video grid (for example a shared whiteboard or a Mushaf).
  final Widget child;

  /// Hides the top bar and the controls bar (full screen).
  final bool immersive;
}

/// Returns custom stage content, or null to show the video grid.
typedef MeetingStageBuilder = MeetingStage? Function(
    BuildContext context, MeetingRoomController controller);

/// Builds extra buttons from the current state.
typedef MeetingActionsBuilder = List<MeetingAction> Function(
    BuildContext context, MeetingRoomController controller);

/// Builds extra panels from the current state.
typedef MeetingPanelsBuilder = List<MeetingPanel> Function(
    BuildContext context, MeetingRoomController controller);

/// Replaces the whole screen for a phase other than `connected` (return
/// null to keep the default).
typedef MeetingPhaseBuilder = Widget? Function(
    BuildContext context, MeetingRoomController controller);
