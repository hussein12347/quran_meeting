import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/system_bars.dart';
import '../design/ui_style.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'room_door.dart';
import 'zoom_palette.dart';
import 'zoom_sheet_chrome.dart';

/// A friend who calls or is being called, and somebody who wants to become one:
/// over the whole app, whatever is open.
class FriendLayer extends StatelessWidget {
  const FriendLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final friends = MaglisFriends.instance;
    final maglis = MaglisController.instance;
    // It is above the pages, whose overlay the tooltips would need.
    return Overlay.wrap(
      child: ListenableBuilder(
        listenable: Listenable.merge([friends, maglis.sessionListenable]),
        builder: (context, _) {
          final l10n = context.l10n;
          final call = friends.call, request = friends.requests.firstOrNull;
          final friend = call?.friend ?? request?.friend;
          if (friend == null) return const SizedBox.shrink();
          final name = friend.title.isEmpty ? l10n.roomGuest : friend.title;
          return RoomCard(
            isSecond: maglis.joinRequests.isNotEmpty,
            avatar: MeetingAvatar(
              id: friend.id,
              name: friend.shortTitle,
              colorName: friend.name,
              radius: 20,
            ),
            text: switch (call?.state) {
              null => l10n.friendWants(name),
              FriendCallState.ringingHere =>
                call!.asksToJoin
                    ? l10n.roomWantsToJoin(name)
                    : l10n.friendInvites(name),
              FriendCallState.ringingThere =>
                call!.asksToJoin
                    ? l10n.friendAsking(name)
                    : l10n.friendRinging(name),
              FriendCallState.joining =>
                maglis.isWaitingToBeLetIn
                    ? l10n.joinWaiting
                    : l10n.friendJoining,
            },
            actions: call == null
                ? RoomCard.yesOrNo(
                    context,
                    yes: l10n.friendAccept,
                    onAnswer: ({required bool isWelcome}) =>
                        friends.answerRequest(request!, isWelcome: isWelcome),
                  )
                : [
                    _CallButton(
                      label: call.state == FriendCallState.ringingHere
                          ? l10n.roomDecline
                          : l10n.cancel,
                      icon: Icons.call_end_rounded,
                      color: ZoomPalette.endRed,
                      onPressed: friends.hangUp,
                    ),
                    if (call.state == FriendCallState.ringingHere) ...[
                      const SizedBox(width: 10),
                      _CallButton(
                        label: l10n.friendAccept,
                        icon: Icons.call_rounded,
                        color: ZoomPalette.deepGreen,
                        onPressed: () => unawaited(friends.accept()),
                      ),
                    ],
                  ],
          );
        },
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  const _CallButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: () {
      UiTouch.tick();
      onPressed();
    },
    style: IconButton.styleFrom(
      backgroundColor: color,
      foregroundColor: Colors.white,
      fixedSize: const Size.square(50),
    ),
    icon: Icon(icon, size: 24),
  );
}

/// Ends being friends, after asking whether that is meant.
Future<void> unfriend(BuildContext context, MaglisFriend friend) async {
  final l10n = context.l10n;
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AppDialog(
      icon: Icons.person_remove_rounded,
      title: l10n.friendRemove,
      subtitle: l10n.friendRemoveAsk(
        friend.title.isEmpty ? l10n.roomGuest : friend.title,
      ),
      primaryAction: AppDialogActionItem(
        label: l10n.friendRemove,
        isDestructive: true,
        onPressed: () => Navigator.pop(context, true),
      ),
      secondaryAction: AppDialogActionItem(
        label: l10n.cancel,
        onPressed: () => Navigator.pop(context, false),
      ),
    ),
  );
  if (isSure ?? false) MaglisFriends.instance.remove(friend);
}

/// The only button about being friends with [person], and it says what it does:
/// it asks them, waits for their answer, and ends it again. It looks smaller
/// than the [height] in which it can be pressed.
class FriendButton extends StatelessWidget {
  static const double height = 48;

  final MaglisParticipant person;

  const FriendButton(this.person, {super.key});

  @override
  Widget build(BuildContext context) {
    final friends = MaglisFriends.instance;
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: friends,
      builder: (context, _) {
        final friend = friends.friendBehind(person.id);
        final (label, icon, ink, onPressed) = friend != null
            ? (
                l10n.friendRemove,
                Icons.person_remove_alt_1_rounded,
                ZoomPalette.textSecondary,
                () => unawaited(unfriend(context, friend)),
              )
            : friends.isAsked(person.id)
            ? (
                l10n.friendAsked,
                Icons.hourglass_top_rounded,
                ZoomPalette.textSecondary,
                null,
              )
            : (
                l10n.friendAdd,
                Icons.person_add_alt_1_rounded,
                ZoomPalette.accent,
                () => friends.ask(person.id),
              );
        return LayoutBuilder(
          builder: (context, box) {
            // On the smallest phones the words need all the room.
            final bool isNarrow = box.maxWidth < 150;
            return TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                backgroundColor: ZoomPalette.controlFill,
                disabledBackgroundColor: Colors.transparent,
                foregroundColor: ink,
                disabledForegroundColor: ink,
                minimumSize: const Size(0, 28),
                padding: EdgeInsets.symmetric(
                  horizontal: onPressed == null
                      ? 0
                      : isNarrow
                      ? 8
                      : 10,
                ),
                tapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.standard,
                shape: const StadiumBorder(),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    if (!isNarrow) Icon(icon, size: 15, color: ink),
                    Text(
                      label,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.3),
                      style: UiType.button(ink, size: 12.5),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
