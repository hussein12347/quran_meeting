import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'zoom_list_row.dart';
import 'zoom_palette.dart';
import 'zoom_sheet_chrome.dart';

/// The friends of the home page: who has the app open, and calling them.
class FriendsTab extends StatefulWidget {
  final ValueChanged<MaglisFriend> onCall;

  const FriendsTab({super.key, required this.onCall});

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
                  friend.name.isEmpty ? l10n.roomGuest : friend.name,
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
    return ZoomListRow(
      key: ValueKey(friend.id),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          MeetingAvatar(id: friend.id, name: name, radius: 20),
          PositionedDirectional(
            end: -3,
            bottom: -3,
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: isOnline ? ZoomPalette.speakingGreen : c.sub,
                shape: BoxShape.circle,
                border: Border.all(color: c.bg, width: 2),
              ),
            ),
          ),
        ],
      ),
      title: name,
      subtitle: isOnline ? l10n.friendOnline : l10n.friendOffline,
      buttonLabel: l10n.friendCall,
      isPrimary: isOnline,
      onPressed: () => widget.onCall(friend),
      menu: const {},
      onDelete: () => unawaited(_remove(friend, name)),
    );
  }
}
