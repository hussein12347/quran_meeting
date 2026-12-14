import 'package:flutter/material.dart';

import '../meeting_room_controller.dart';
import '../meeting_ui_config.dart';

/// Gives the meeting widgets their controller and look.
///
/// `MeetingRoomView` installs it; wrap your own layout in one to reuse the
/// individual widgets (`MeetingControlsBar`, `MeetingVideoStage`, ...).
class MeetingUiScope extends InheritedNotifier<MeetingRoomController> {
  /// Creates a scope.
  const MeetingUiScope({
    super.key,
    required MeetingRoomController controller,
    this.features = const MeetingFeatures(),
    this.theme = const MeetingRoomTheme(),
    this.icons = const MeetingIcons(),
    this.labels = const MeetingLabels(),
    this.texts = const MeetingTexts(),
    required super.child,
  }) : super(notifier: controller);

  /// The meeting.
  MeetingRoomController get controller => notifier!;

  /// Enabled features.
  final MeetingFeatures features;

  /// Colors and shapes.
  final MeetingRoomTheme theme;

  /// Icons.
  final MeetingIcons icons;

  /// Optional tooltips.
  final MeetingLabels labels;

  /// Titles, section names and states.
  final MeetingTexts texts;

  /// The nearest scope.
  static MeetingUiScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<MeetingUiScope>();
    assert(scope != null, 'No MeetingUiScope above this widget');
    return scope!;
  }

  /// Shortcut for an icon of the scope.
  Widget icon(MeetingIconKind kind, {Color? color, double size = 20}) =>
      icons.icon(kind, color: color ?? theme.foreground, size: size);

  @override
  bool updateShouldNotify(MeetingUiScope oldWidget) =>
      super.updateShouldNotify(oldWidget) ||
      features != oldWidget.features ||
      theme != oldWidget.theme ||
      icons != oldWidget.icons ||
      labels != oldWidget.labels ||
      texts != oldWidget.texts;
}

/// Round icon button used across the meeting screen.
class MeetingIconButton extends StatelessWidget {
  /// Creates a button.
  const MeetingIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.active = false,
    this.danger = false,
    this.solidDanger = false,
    this.badgeCount = 0,
    this.size = 44,
  });

  /// Content.
  final Widget icon;

  /// Tap handler; null disables the button.
  final VoidCallback? onPressed;

  /// Optional tooltip (and screen reader label).
  final String? tooltip;

  /// Accent background.
  final bool active;

  /// Tinted danger background (a device that is off).
  final bool danger;

  /// Solid danger background (hang up).
  final bool solidDanger;

  /// Badge number; 0 hides it.
  final int badgeCount;

  /// Diameter.
  final double size;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final theme = scope.theme;
    final background = solidDanger
        ? theme.danger
        : danger
            ? theme.danger.withValues(alpha: 0.2)
            : active
                ? theme.accentOf(context).withValues(alpha: 0.92)
                : theme.button;
    Widget button = Material(
      color: background,
      shape: const StadiumBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const StadiumBorder(),
        child: SizedBox(
          width: solidDanger ? size * 1.4 : size,
          height: size,
          child: Center(child: icon),
        ),
      ),
    );
    if (badgeCount > 0) {
      button = Badge(label: Text('$badgeCount'), child: button);
    }
    final label = tooltip;
    if (label == null || label.isEmpty) return button;
    return Tooltip(
      message: label,
      child: Semantics(button: true, label: label, child: button),
    );
  }
}
