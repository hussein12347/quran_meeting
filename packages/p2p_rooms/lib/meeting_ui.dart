/// Ready-made meeting interface on top of `p2p_rooms`.
///
/// `MeetingRoomController` runs the meeting (connection, automatic
/// recovery, media, screen sharing, chat); `MeetingRoomView` is a complete
/// screen for it: icon buttons, plus titles and states in English that
/// `MeetingTexts` can translate. Turn parts on and off with `MeetingFeatures`, restyle it with
/// `MeetingRoomTheme` and `MeetingIcons`, and add your own buttons, panels
/// and stage content (whiteboards, documents, ...) through the view's
/// builders and room extensions. The individual widgets are exported too,
/// for a fully custom layout inside a `MeetingUiScope`.
library;

export 'src/ui/meeting_models.dart';
export 'src/ui/meeting_room_controller.dart'
    show
        MeetingExtensionsBuilder,
        MeetingRoomController,
        MeetingScreenSourcePicker;
export 'src/ui/meeting_ui_config.dart';
export 'src/ui/network_monitor.dart' show NetworkChange, NetworkMonitor;
export 'src/ui/widgets/meeting_bars.dart'
    show
        MeetingControlsBar,
        MeetingTopBar,
        showMeetingDevicesSheet,
        showMeetingLogsSheet,
        showMeetingSheet;
export 'src/ui/widgets/meeting_panels.dart';
export 'src/ui/widgets/meeting_room_view.dart';
export 'src/ui/widgets/meeting_ui_scope.dart';
export 'src/ui/widgets/meeting_video_stage.dart';
