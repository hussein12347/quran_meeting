import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/system_bars.dart';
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

/// Asks somebody in the meeting to be friends. Nothing for those who are.
class AddFriendButton extends StatelessWidget {
  final MaglisParticipant person;

  const AddFriendButton(this.person, {super.key});

  @override
  Widget build(BuildContext context) {
    final friends = MaglisFriends.instance;
    return ListenableBuilder(
      listenable: friends,
      builder: (context, _) {
        if (friends.friendBehind(person.id) != null) {
          return const SizedBox.shrink();
        }
        final isAsked = friends.isAsked(person.id);
        return IconButton(
          tooltip: isAsked ? context.l10n.friendAsked : context.l10n.friendAdd,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: EdgeInsets.zero,
          onPressed: isAsked ? null : () => friends.ask(person.id),
          icon: Icon(
            isAsked
                ? Icons.hourglass_top_rounded
                : Icons.person_add_alt_1_rounded,
            color: isAsked ? ZoomPalette.textSecondary : ZoomPalette.accent,
            size: 21,
          ),
        );
      },
    );
  }
}
