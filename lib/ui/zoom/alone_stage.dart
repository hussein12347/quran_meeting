import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/system_bars.dart';
import '../design/ui_style.dart';
import 'zoom_palette.dart';
import 'zoom_session_sheets.dart' show MeetingLinkField, MeetingSheetButton;
import 'zoom_sheet_chrome.dart';

/// Nobody else is in the meeting yet: our own picture, and how to bring
/// somebody in. Friends who have the app open can be called at once, and
/// everybody else gets the link.
class AloneStage extends StatefulWidget {
  final Widget me;
  final VoidCallback onClose;

  const AloneStage({super.key, required this.me, required this.onClose});

  @override
  State<AloneStage> createState() => _AloneStageState();
}

class _AloneStageState extends State<AloneStage> {
  @override
  void initState() {
    super.initState();
    MaglisFriends.instance.lookAround();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final bool isBeside = box.maxWidth > box.maxHeight;
      return Flex(
        direction: isBeside ? Axis.horizontal : Axis.vertical,
        spacing: 6,
        children: [
          Expanded(child: SizedBox.expand(child: widget.me)),
          ConstrainedBox(
            constraints: isBeside
                ? BoxConstraints(maxWidth: (box.maxWidth * 0.5).clamp(0, 380))
                : BoxConstraints(maxHeight: box.maxHeight * 0.68),
            child: _InvitePanel(onClose: widget.onClose),
          ),
        ],
      );
    },
  );
}

class _InvitePanel extends StatelessWidget {
  final VoidCallback onClose;

  const _InvitePanel({required this.onClose});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final maglis = MaglisController.instance;
    final friends = MaglisFriends.instance;
    return GestureDetector(
      // A press beside a button is not one on the stage, which hides the bars.
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: () {},
      child: Material(
        color: ZoomPalette.barBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiRadius.md),
          side: const BorderSide(color: ZoomPalette.tileBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 14, 14),
          child: ListenableBuilder(
            listenable: friends,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.roomAloneTitle,
                        style: UiType.title(ZoomPalette.textPrimary, size: 16),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.close,
                      onPressed: onClose,
                      padding: EdgeInsets.zero,
                      alignment: AlignmentDirectional.centerEnd,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: ZoomPalette.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                for (final friend in friends.friends)
                  if (friends.isOnline(friend) && !friends.isInMeeting(friend))
                    _FriendRow(
                      friend,
                      // One call at a time.
                      onRing: friends.call == null
                          ? () {
                              UiTouch.tick();
                              friends.ring(friend, staysHere: true);
                            }
                          : null,
                    ),
                const SizedBox(height: 4),
                const MeetingLinkField(),
                const SizedBox(height: 8),
                MeetingSheetButton(
                  icon: Icons.ios_share_rounded,
                  label: l10n.meetingInvite,
                  color: ZoomPalette.accent,
                  onTap: () => shareZoomInvite(
                    code: maglis.roomCode,
                    title: maglis.meetingTitle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FriendRow extends StatelessWidget {
  final MaglisFriend friend;
  final VoidCallback? onRing;

  const _FriendRow(this.friend, {required this.onRing});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = friend.title.isEmpty ? l10n.roomGuest : friend.title;
    final ink = onRing == null ? ZoomPalette.textSecondary : ZoomPalette.accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          MeetingAvatar(
            id: friend.id,
            name: friend.shortTitle,
            colorName: friend.name,
            radius: 19,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiType.display(ZoomPalette.textPrimary, size: 14.5),
                ),
                Text(
                  l10n.friendOnline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiType.body(
                    ZoomPalette.speakingGreen,
                    size: 12.5,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: Semantics(
              // Every row has this button.
              label: name,
              child: ZoomSolidButton(
                backgroundColor: ZoomPalette.controlFill,
                foregroundColor: ink,
                disabledForegroundColor: ink,
                minHeight: 48,
                borderRadius: BorderRadius.circular(UiRadius.pill),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                onPressed: onRing,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.call_rounded, size: 18, color: ink),
                      const SizedBox(width: 6),
                      Text(
                        l10n.friendRing,
                        maxLines: 1,
                        style: UiType.button(ink, size: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
