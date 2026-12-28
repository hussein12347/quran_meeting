import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'meeting_name.dart';
import 'zoom_list_row.dart';
import 'zoom_palette.dart';
import 'zoom_sheet_chrome.dart';

/// The friends of the home page. The button of each does what is possible right
/// now: calling whoever is here, asking to join whoever is in a meeting, and
/// sending a link to whoever is away.
class FriendsTab extends StatefulWidget {
  final ValueChanged<MaglisFriend> onMeet;
  final ValueChanged<MaglisFriend> onJoin;
  final VoidCallback onInvite;

  const FriendsTab({
    super.key,
    required this.onMeet,
    required this.onJoin,
    required this.onInvite,
  });

  @override
  State<FriendsTab> createState() => _FriendsTabState();
}

class _FriendsTabState extends State<FriendsTab> {
  final MaglisFriends _friends = MaglisFriends.instance;

  @override
  void initState() {
    super.initState();
    _friends.lookAround();
  }

  Future<void> _rename(MaglisFriend friend) async {
    final l10n = context.l10n;
    final alias = await showNameDialog(
      context,
      title: l10n.friendRename,
      name: friend.alias,
      hint: friend.name,
      help: l10n.friendRenameHint,
      isOptional: true,
    );
    if (alias != null) _friends.setAlias(friend, alias);
  }

  Future<void> _remove(MaglisFriend friend, String name) async {
    final l10n = context.l10n;
    final isSure = await showDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        icon: Icons.person_remove_rounded,
        title: l10n.friendRemove,
        subtitle: l10n.friendRemoveAsk(name),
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
    if (isSure ?? false) _friends.remove(friend);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _friends,
    builder: (context, _) {
      final l10n = context.l10n;
      final friends = _friends.friends;
      if (friends.isEmpty) {
        return ZoomEmptyPage(
          icon: Icons.people_outline_rounded,
          title: l10n.friendNone,
          body: l10n.friendNoneBody,
        );
      }
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              for (final friend in friends)
                _row(
                  friend,
                  friend.title.isEmpty ? l10n.roomGuest : friend.title,
                  isOnline: _friends.isOnline(friend),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _row(MaglisFriend friend, String name, {required bool isOnline}) {
    final l10n = context.l10n;
    final c = ZoomSurfaceColors.of(context);
    final isInMeeting = _friends.isInMeeting(friend);
    return ZoomListRow(
      key: ValueKey(friend.id),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          MeetingAvatar(
            id: friend.id,
            name: friend.shortTitle,
            colorName: friend.name,
            radius: 22,
          ),
          // Whoever is away has no mark: a grey one looks like a green one.
          if (isOnline)
            PositionedDirectional(
              end: -4,
              bottom: -4,
              child: Container(
                width: isInMeeting ? 20 : 15,
                height: isInMeeting ? 20 : 15,
                decoration: BoxDecoration(
                  color: isInMeeting ? c.accent : c.green,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bg, width: 2),
                ),
                child: isInMeeting
                    ? Icon(Icons.videocam_rounded, size: 11, color: c.onAccent)
                    : null,
              ),
            ),
        ],
      ),
      title: name,
      titleLines: 2,
      subtitle: isInMeeting
          ? l10n.friendInMeeting
          : isOnline
          ? l10n.friendOnline
          : l10n.friendOffline,
      subtitleColor: isInMeeting
          ? c.accent
          : isOnline
          ? c.green
          : null,
      buttonLabel: isInMeeting
          ? l10n.meetingJoin
          : isOnline
          ? l10n.friendMeet
          : l10n.meetingInvite,
      isPrimary: isOnline,
      isTappable: false, // Nobody is called by accident.
      onPressed: isInMeeting
          ? () => widget.onJoin(friend)
          : isOnline
          ? () => widget.onMeet(friend)
          : widget.onInvite,
      menu: {
        if (isOnline) l10n.homeSendInvite: widget.onInvite,
        l10n.friendRename: () => unawaited(_rename(friend)),
      },
      deleteLabel: l10n.friendRemove,
      onDelete: () => unawaited(_remove(friend, name)),
    );
  }
}
