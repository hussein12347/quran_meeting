import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/ui_style.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'zoom_palette.dart';
import 'zoom_sheet_chrome.dart';

/// Asks the host about whoever is at the door, over the meeting and the Mushaf.
class JoinRequestBar extends StatelessWidget {
  const JoinRequestBar({super.key});

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    return ListenableBuilder(
      listenable: maglis.sessionListenable,
      builder: (context, _) {
        final requests = maglis.joinRequests;
        final request = requests.firstOrNull;
        if (request == null) return const SizedBox.shrink();
        final l10n = context.l10n;
        final name = request.name.isEmpty ? l10n.roomGuest : request.name;
        final int extra = requests.length - 1;
        void answer({required bool isWelcome}) =>
            maglis.answerJoinRequest(request.id, isWelcome: isWelcome);

        return RoomCard(
          avatar: Stack(
            clipBehavior: Clip.none,
            children: [
              MeetingAvatar(id: request.id, name: name, radius: 17),
              if (extra > 0)
                PositionedDirectional(
                  end: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: ZoomPalette.handAmber,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '+${l10n.digits(extra)}',
                      textScaler: TextScaler.noScaling,
                      style: UiType.display(ZoomPalette.onAmber, size: 10.5),
                    ),
                  ),
                ),
            ],
          ),
          text: l10n.roomWantsToJoin(name),
          actions: RoomCard.yesOrNo(
            context,
            yes: l10n.roomLetIn,
            onAnswer: answer,
          ),
        );
      },
    );
  }
}

/// Tells or asks something over every screen, below the bar at its top.
class RoomCard extends StatelessWidget {
  final Widget avatar;
  final String text;
  final List<Widget> actions;

  /// Leaves room for another card above it.
  final bool isSecond;

  const RoomCard({
    super.key,
    required this.avatar,
    required this.text,
    required this.actions,
    this.isSecond = false,
  });

  static List<Widget> yesOrNo(
    BuildContext context, {
    required String yes,
    required void Function({required bool isWelcome}) onAnswer,
  }) => [
    IconButton(
      tooltip: context.l10n.roomDecline,
      onPressed: () => onAnswer(isWelcome: false),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      padding: EdgeInsets.zero,
      icon: const Icon(
        Icons.close_rounded,
        color: ZoomPalette.textSecondary,
        size: 22,
      ),
    ),
    ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 104),
      child: ZoomSolidButton(
        backgroundColor: ZoomPalette.accent,
        foregroundColor: ZoomPalette.onAccent,
        borderRadius: BorderRadius.circular(999),
        minHeight: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        onPressed: () => onAnswer(isWelcome: true),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            yes,
            maxLines: 1,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.2),
            style: UiType.button(ZoomPalette.onAccent, size: 13.5),
          ),
        ),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, isSecond ? 136 : 60, 12, 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Material(
            color: ZoomPalette.barBg,
            elevation: 10,
            shadowColor: Colors.black.withValues(alpha: 0.45),
            // Otherwise it has no edge on a dark page.
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: ZoomPalette.tileBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
              child: Row(
                children: [
                  avatar,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiType.body(
                          ZoomPalette.textPrimary,
                          size: 14,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Tells one who is joining that the host has to let them in first.
class WaitingAtDoor extends StatelessWidget {
  final Color color;

  const WaitingAtDoor({super.key, required this.color});

  /// Nobody waits at a door they turned away from, and nobody finds themselves
  /// in a meeting later without having it on the screen.
  static void leave() {
    final maglis = MaglisController.instance;
    if (maglis.isWaitingToBeLetIn) unawaited(maglis.leaveSession());
  }

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    return ListenableBuilder(
      listenable: maglis.sessionListenable,
      builder: (context, _) => maglis.isWaitingToBeLetIn
          ? Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  context.l10n.joinWaiting,
                  textAlign: TextAlign.center,
                  style: UiType.body(color, size: 14.5, height: 1.4),
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Whether newcomers have to be let in. Only for the one who decides about it.
class AskBeforeJoinTile extends StatelessWidget {
  const AskBeforeJoinTile({super.key});

  static bool get isOurs {
    final maglis = MaglisController.instance;
    return maglis.decidesWhoJoins && (maglis.isHost || maglis.asksBeforeJoin);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 8),
    child: Material(
      color: ZoomPalette.controlFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: ZoomPalette.tileBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: MergeSemantics(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
          child: Row(
            children: [
              const Icon(
                Icons.door_front_door_outlined,
                size: 22,
                color: ZoomPalette.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.l10n.roomAskToJoin,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.4),
                  style: UiType.body(
                    ZoomPalette.textPrimary,
                    size: 15,
                    height: 1.3,
                  ),
                ),
              ),
              Switch(
                value: MaglisController.instance.asksBeforeJoin,
                activeTrackColor: ZoomPalette.accent,
                activeThumbColor: ZoomPalette.onAccent,
                inactiveTrackColor: ZoomPalette.tileBorder,
                inactiveThumbColor: ZoomPalette.textSecondary,
                onChanged: MaglisController.instance.setAskBeforeJoin,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Sends [person] out, after asking whether that is meant.
Future<void> removeFromMeeting(
  BuildContext context,
  MaglisParticipant person,
) async {
  final l10n = context.l10n;
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AppDialog(
      icon: Icons.person_remove_rounded,
      title: l10n.roomRemove,
      subtitle: l10n.roomRemoveAsk(
        person.displayName.isEmpty ? l10n.roomGuest : person.displayName,
      ),
      primaryAction: AppDialogActionItem(
        label: l10n.roomRemove,
        isDestructive: true,
        onPressed: () => Navigator.pop(context, true),
      ),
      secondaryAction: AppDialogActionItem(
        label: l10n.cancel,
        onPressed: () => Navigator.pop(context, false),
      ),
    ),
  );
  if (isSure ?? false) MaglisController.instance.removeParticipant(person.id);
}
