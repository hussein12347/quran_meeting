import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/maglis_link_service.dart';
import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/system_bars.dart';
import '../design/ui_style.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'friend_layer.dart' show FriendButton;
import 'meeting_name.dart';
import 'room_door.dart';
import 'zoom_palette.dart';
import 'zoom_prejoin_sheets.dart' show meetingCodeText;
import 'zoom_sheet_chrome.dart';

const BorderSide _line = BorderSide(color: ZoomPalette.hairline);
const BorderSide _cardLine = BorderSide(color: ZoomPalette.tileBorder);
const BoxConstraints _touch = BoxConstraints(minWidth: 48, minHeight: 48);

/// The main button of the dark Zoom sheets. Uses [ZoomSolidButton] so red and
/// dark buttons keep their exact color instead of the theme's gradient.
class MeetingSheetButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color color;
  final Color? ink;
  final VoidCallback? onTap;

  const MeetingSheetButton({
    super.key,
    this.icon,
    required this.label,
    this.color = ZoomPalette.controlFill,
    this.ink,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ink = this.ink ?? ZoomPalette.inkOn(color);
    return ZoomSolidButton(
    backgroundColor: color,
    foregroundColor: ink,
    disabledBackgroundColor: color.withValues(alpha: 0.35),
    disabledForegroundColor: ink.withValues(alpha: 0.45),
    minHeight: 48,
    borderRadius: BorderRadius.circular(14),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    onPressed: onTap,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 19, color: ink),
            const SizedBox(width: 8),
          ],
          Text(label, maxLines: 1, style: UiType.button(ink, size: 15)),
        ],
      ),
    ),
    );
  }
}

/// The link of this meeting; a tap copies it.
class MeetingLinkField extends StatefulWidget {
  const MeetingLinkField({super.key});

  @override
  State<MeetingLinkField> createState() => _MeetingLinkFieldState();
}

class _MeetingLinkFieldState extends State<MeetingLinkField> {
  bool _isCopied = false;

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) setState(() => _isCopied = true);
  }

  @override
  Widget build(BuildContext context) {
    final url = MaglisLinkService.formatUrl(MaglisController.instance.roomCode);
    final l10n = context.l10n;
    return Material(
      color: ZoomPalette.controlFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: _cardLine,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _copy(url),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 12, 8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZoomPalette.accent.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.link_rounded,
                    size: 17,
                    color: ZoomPalette.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _isCopied ? l10n.meetingLinkCopied : url.split('//').last,
                    textDirection: _isCopied ? null : TextDirection.ltr,
                    textAlign: TextAlign.start,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                    style: UiType.display(ZoomPalette.textPrimary, size: 14.5),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: l10n.homeCopyLink,
                  child: Icon(
                    _isCopied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 19,
                    color: _isCopied
                        ? ZoomPalette.speakingGreen
                        : ZoomPalette.accent,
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

// ── People ───────────────────────────────────────────────────────────────────

class ZoomParticipantsSheet extends StatelessWidget {
  const ZoomParticipantsSheet({super.key});

  static Future<void> show(BuildContext context) => AppSheets.show<void>(
    context,
    builder: (_) => const ZoomParticipantsSheet(),
  );

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    return ListenableBuilder(
      listenable: maglis.sessionListenable,
      builder: (context, _) {
        final l10n = context.l10n;
        final requests = maglis.joinRequests;
        final people = [...maglis.participants]
          ..sort((a, b) {
            if (a.isHost != b.isHost) return a.isHost ? -1 : 1;
            if (a.handRaised != b.handRaised) return a.handRaised ? -1 : 1;
            if (a.isLocal != b.isLocal) return a.isLocal ? -1 : 1;
            return 0;
          });
        return ZoomSheetFrame(
          backgroundColor: ZoomPalette.barBg,
          padding: const EdgeInsets.only(top: 10),
          handleKeyboardInsets: false,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ZoomSheetHandle(),
              MeetingSheetHeader(
                '${l10n.roomPeople} (${l10n.digits(people.length)})',
                trailing: IconButton(
                  tooltip: l10n.meetingInvite,
                  constraints: _touch,
                  padding: EdgeInsets.zero,
                  onPressed: () => shareZoomInvite(
                    code: maglis.roomCode,
                    title: maglis.meetingTitle,
                  ),
                  icon: const Icon(
                    Icons.person_add_alt_1_outlined,
                    color: ZoomPalette.textPrimary,
                    size: 22,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 6),
                  children: [
                    if (requests.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        child: Material(
                          color: ZoomPalette.handAmber.withValues(alpha: 0.08),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: ZoomPalette.handAmber.withValues(
                                alpha: 0.22,
                              ),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  14,
                                  4,
                                  6,
                                  2,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${l10n.roomWaitingTitle} (${l10n.digits(requests.length)})',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: UiType.display(
                                          ZoomPalette.handAmber,
                                          size: 12.5,
                                        ),
                                      ),
                                    ),
                                    if (requests.length > 1)
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 140,
                                        ),
                                        child: TextButton(
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(48, 48),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                          ),
                                          onPressed: () {
                                            for (final req in List.of(
                                              requests,
                                            )) {
                                              maglis.answerJoinRequest(
                                                req.id,
                                                isWelcome: true,
                                              );
                                            }
                                          },
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              l10n.roomAdmitAll,
                                              maxLines: 1,
                                              style: UiType.button(
                                                ZoomPalette.accent,
                                                size: 12.5,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              for (final req in requests)
                                _WaitingRow(id: req.id, name: req.name),
                              const SizedBox(height: 6),
                            ],
                          ),
                        ),
                      ),
                    ],
                    for (final person in people) _PersonRow(person),
                  ],
                ),
              ),
              if (AskBeforeJoinTile.isOurs) const AskBeforeJoinTile(),
              Container(
                decoration: const BoxDecoration(border: Border(top: _line)),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: MeetingSheetButton(
                        icon: Icons.person_add_alt_1_rounded,
                        label: l10n.meetingInvite,
                        color: ZoomPalette.accent,
                        onTap: () => shareZoomInvite(
                          code: maglis.roomCode,
                          title: maglis.meetingTitle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: maglis.isHost
                          ? MeetingSheetButton(
                              icon: Icons.mic_off_rounded,
                              label: l10n.roomMuteAll,
                              onTap: people.length < 2
                                  ? null
                                  : maglis.muteAllParticipants,
                            )
                          : MeetingSheetButton(
                              icon: Icons.back_hand_rounded,
                              label: maglis.handRaised
                                  ? l10n.roomLowerHand
                                  : l10n.roomRaiseHand,
                              color: maglis.handRaised
                                  ? ZoomPalette.handAmber
                                  : ZoomPalette.controlFill,
                              ink: maglis.handRaised
                                  ? ZoomPalette.onAmber
                                  : ZoomPalette.textPrimary,
                              onTap: maglis.toggleHandRaise,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PersonRow extends StatelessWidget {
  final MaglisParticipant person;

  const _PersonRow(this.person);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = person;
    final roles = [
      if (p.isLocal && p.displayName.isNotEmpty) l10n.roomYou,
      if (p.isHost) l10n.roomHost,
      if (p.isReciting) l10n.roomReciting,
    ];
    final bool isUpToUs = MaglisController.instance.isHost && !p.isLocal;
    final microphone = Icon(
      p.micMuted ? Icons.mic_off_outlined : Icons.mic_none_rounded,
      color: p.micMuted ? ZoomPalette.mutedRed : ZoomPalette.textPrimary,
      size: 21,
    );
    final name = Row(
      children: [
        Flexible(
          child: Text(
            roles.isEmpty
                ? p.nameIn(l10n)
                : '${p.nameIn(l10n)} (${roles.join(', ')})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.4),
            style: UiType.rowTitle(ZoomPalette.textPrimary),
          ),
        ),
        if (p.isLocal) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: l10n.homeYourName,
            child: const Icon(
              Icons.edit_rounded,
              color: ZoomPalette.accent,
              size: 16,
            ),
          ),
        ],
      ],
    );
    // Below the name there is room for what the button says, in any language.
    final double vertical = p.isLocal ? 8 : 0;
    final row = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        16,
        vertical,
        isUpToUs ? 2 : 16,
        vertical,
      ),
      child: Row(
        children: [
          _PersonAvatar(person: p),
          const SizedBox(width: 12),
          Expanded(
            child: p.isLocal
                ? name
                : Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 42),
                        child: name,
                      ),
                      PositionedDirectional(
                        start: 0,
                        end: 0,
                        bottom: 0,
                        height: FriendButton.height,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FriendButton(p),
                        ),
                      ),
                    ],
                  ),
          ),
          if (p.handRaised) ...[
            const SizedBox(width: 4),
            const Icon(
              Icons.back_hand_rounded,
              color: ZoomPalette.handAmber,
              size: 18,
            ),
          ],
          // Nobody can be unmuted from here, only muted.
          if (isUpToUs && !p.micMuted)
            IconButton(
              tooltip: l10n.meetingMute,
              constraints: _touch,
              padding: EdgeInsets.zero,
              onPressed: () => MaglisController.instance.muteParticipant(p.id),
              icon: microphone,
            )
          else
            SizedBox(width: 40, height: 48, child: Center(child: microphone)),
          SizedBox(
            width: 32,
            height: 48,
            child: Center(
              child: Icon(
                p.videoOn
                    ? Icons.videocam_outlined
                    : Icons.videocam_off_outlined,
                color: p.videoOn ? ZoomPalette.textPrimary : ZoomPalette.mutedRed,
                size: 21,
              ),
            ),
          ),
          // In words: as a picture it looked like the end of a friendship.
          if (isUpToUs)
            PopupMenuButton<VoidCallback>(
              tooltip: l10n.homeMore,
              color: ZoomPalette.controlFill,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(UiRadius.md),
              ),
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.more_vert_rounded,
                color: ZoomPalette.textSecondary,
                size: 20,
              ),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => unawaited(removeFromMeeting(context, p)),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.logout_rounded,
                        color: ZoomPalette.mutedRed,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          l10n.roomRemove,
                          style: UiType.rowTitle(ZoomPalette.mutedRed),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
    return p.isLocal
        ? InkWell(
            onTap: () => unawaited(showMeetingNameDialog(context)),
            child: row,
          )
        : row;
  }
}

class _WaitingRow extends StatelessWidget {
  final String id;
  final String name;

  const _WaitingRow({required this.id, required this.name});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final maglis = MaglisController.instance;
    final label = name.isEmpty ? l10n.roomGuest : name;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Material(
        color: ZoomPalette.controlFill.withValues(alpha: 0.72),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: ZoomPalette.handAmber.withValues(alpha: 0.18),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 4, 6),
          child: Row(
            children: [
              MeetingAvatar(id: id, name: label, radius: 16),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                  style: UiType.rowTitle(ZoomPalette.textPrimary),
                ),
              ),
              IconButton(
                tooltip: l10n.roomDecline,
                constraints: _touch,
                padding: EdgeInsets.zero,
                onPressed: () =>
                    maglis.answerJoinRequest(id, isWelcome: false),
                icon: const Icon(
                  Icons.close_rounded,
                  color: ZoomPalette.textSecondary,
                  size: 20,
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 104),
                child: ZoomSolidButton(
                  backgroundColor: ZoomPalette.accent,
                  borderRadius: BorderRadius.circular(999),
                  minHeight: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  onPressed: () =>
                      maglis.answerJoinRequest(id, isWelcome: true),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      l10n.roomLetIn,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                      style: UiType.button(ZoomPalette.textPrimary, size: 12.5),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonAvatar extends StatelessWidget {
  final MaglisParticipant person;

  const _PersonAvatar({required this.person});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
    valueListenable: MaglisController.instance.speakers,
    builder: (context, speakers, _) {
      final isLive = person.isReciting || speakers.contains(person.id);
      return Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(UiRadius.sm),
          border: Border.all(
            color: isLive ? ZoomPalette.speakingGreen : Colors.transparent,
            width: 2,
          ),
        ),
        child: MeetingAvatar(
          id: person.id,
          name: person.displayName,
          radius: 18,
        ),
      );
    },
  );
}

// ── Chat ─────────────────────────────────────────────────────────────────────

class ZoomChatSheet extends StatefulWidget {
  const ZoomChatSheet({super.key});

  static Future<void> show(BuildContext context) {
    MaglisController.instance.markChatRead();
    return AppSheets.show<void>(
      context,
      builder: (_) => const ZoomChatSheet(),
    );
  }

  @override
  State<ZoomChatSheet> createState() => _ZoomChatSheetState();
}

class _ZoomChatSheetState extends State<ZoomChatSheet> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    MaglisController.instance.sendChatMessage(text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    return ZoomSheetFrame(
      backgroundColor: ZoomPalette.barBg,
      padding: const EdgeInsets.only(top: 10),
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        children: [
          const ZoomSheetHandle(),
          MeetingSheetHeader(l10n.roomChat),
          Expanded(
            child: ListenableBuilder(
              listenable: maglis.sessionListenable,
              builder: (context, _) {
                maglis.markChatRead();
                final messages = maglis.chatMessages;
                if (messages.isEmpty) {
                  return Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: ZoomPalette.controlFill,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.forum_rounded,
                              size: 25,
                              color: ZoomPalette.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.roomChatEmpty,
                            textAlign: TextAlign.center,
                            style: UiType.body(ZoomPalette.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                // From the bottom up, so the newest is always in view.
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(14),
                  itemCount: messages.length,
                  itemBuilder: (_, i) =>
                      _Message(messages[messages.length - 1 - i]),
                );
              },
            ),
          ),
          Container(
            decoration: const BoxDecoration(border: Border(top: _line)),
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    style: UiType.body(ZoomPalette.textPrimary, height: 1.35),
                    cursorColor: ZoomPalette.accent,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: l10n.roomChatHint,
                      hintStyle: UiType.body(
                        ZoomPalette.textSecondary,
                        height: 1.35,
                      ),
                      counterText: '',
                      filled: true,
                      fillColor: ZoomPalette.controlFill,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: _cardLine,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: _cardLine,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: const BorderSide(
                          color: ZoomPalette.accent,
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: l10n.roomChatHint,
                  constraints: _touch,
                  padding: EdgeInsets.zero,
                  style: IconButton.styleFrom(
                    backgroundColor: ZoomPalette.accent,
                    fixedSize: const Size.square(48),
                  ),
                  onPressed: _send,
                  icon: const UiMirrorInRtl(
                    child: Icon(
                      Icons.send_rounded,
                      size: 20,
                      color: ZoomPalette.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatefulWidget {
  final MaglisChatMessage message;

  const _Message(this.message);

  @override
  State<_Message> createState() => _MessageState();
}

class _MessageState extends State<_Message> {
  bool _copied = false;
  Timer? _copyTimer;

  @override
  void dispose() {
    _copyTimer?.cancel();
    super.dispose();
  }

  void _copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    _copyTimer?.cancel();
    setState(() => _copied = true);
    _copyTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final l10n = context.l10n;
    final time = TimeOfDay.fromDateTime(
      DateTime.fromMillisecondsSinceEpoch(m.ts),
    ).format(context);
    final bool isReaction = ZoomMoreSheet.reactions.contains(m.text);
    final senderName = m.isLocal
        ? l10n.roomYou
        : m.senderName.isEmpty
        ? l10n.roomGuest
        : m.senderName;
    final bubble = Column(
      crossAxisAlignment: m.isLocal
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          _copied ? '$senderName · ${l10n.roomCopied}' : '$senderName · $time',
          style: UiType.body(
            _copied ? ZoomPalette.speakingGreen : ZoomPalette.textSecondary,
            size: 12,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 4),
        if (isReaction)
          Text(m.text, style: const TextStyle(fontSize: 34))
        else
          InkWell(
            onTap: () => _copy(m.text),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: m.isLocal
                    ? ZoomPalette.accent.withValues(alpha: 0.34)
                    : ZoomPalette.controlFill,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                m.text,
                style: UiType.body(ZoomPalette.textPrimary, height: 1.4),
              ),
            ),
          ),
      ],
    );
    return Align(
      alignment: m.isLocal
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(0, 640) * 0.80,
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: m.isLocal
              ? bubble
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MeetingAvatar(
                      id: m.senderId,
                      name: senderName,
                      radius: 13,
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: bubble),
                  ],
                ),
        ),
      ),
    );
  }
}

// ── More ─────────────────────────────────────────────────────────────────────

/// Reactions and the hand, and below them everything that has no button of its
/// own.
class ZoomMoreSheet extends StatelessWidget {
  final VoidCallback onBringEveryone;
  final bool isSpeakerView;

  /// Between the gallery and the speaker. Null where there is nothing to choose.
  final VoidCallback? onChangeView;

  const ZoomMoreSheet({
    super.key,
    required this.onBringEveryone,
    this.isSpeakerView = false,
    this.onChangeView,
  });

  /// Who asks to come in or has a hand up: the list of people shows them.
  static int get alertCount {
    final maglis = MaglisController.instance;
    return maglis.joinRequests.length +
        maglis.participants.where((p) => p.handRaised).length;
  }

  /// Sent as a message, so people on older versions see them in the chat.
  static const List<String> reactions = ['🤲', '❤️', '👍', '✨', '👏', '😊'];

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onBringEveryone,
    bool isSpeakerView = false,
    VoidCallback? onChangeView,
  }) => AppSheets.show<void>(
    context,
    builder: (_) => ZoomMoreSheet(
      onBringEveryone: onBringEveryone,
      isSpeakerView: isSpeakerView,
      onChangeView: onChangeView,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    return ListenableBuilder(
      listenable: maglis.sessionListenable,
      builder: (context, _) {
        final l10n = context.l10n;
        void run(VoidCallback action) {
          Navigator.pop(context);
          action();
        }

        final bool isSharing = maglis.isScreenSharing;
        final buttons = [
          _MoreButton(
            Icons.people_outline_rounded,
            l10n.roomPeople,
            count: l10n.digits(maglis.participants.length),
            hasAlert: alertCount > 0,
            onTap: () => run(() => ZoomParticipantsSheet.show(context)),
          ),
          if (maglis.isScreenShareSupported)
            _MoreButton(
              isSharing
                  ? Icons.stop_screen_share_outlined
                  : Icons.screen_share_outlined,
              isSharing ? l10n.roomStopShare : l10n.roomShareScreen,
              color: isSharing ? ZoomPalette.speakingGreen : ZoomPalette.textPrimary,
              onTap: () => run(() => unawaited(maglis.toggleScreenShare())),
            ),
          _MoreButton(
            Icons.info_outline_rounded,
            l10n.roomDetails,
            onTap: () => run(() => showZoomMeetingInfoSheet(context)),
          ),
          _MoreButton(
            Icons.auto_stories_outlined,
            l10n.roomSyncPage,
            onTap: () => run(onBringEveryone),
          ),
          _MoreButton(
            Icons.person_add_alt_1_outlined,
            l10n.homeSendInvite,
            onTap: () => run(
              () => shareZoomInvite(
                code: maglis.roomCode,
                title: maglis.meetingTitle,
              ),
            ),
          ),
          if (onChangeView case final onChangeView?)
            _MoreButton(
              isSpeakerView
                  ? Icons.grid_view_rounded
                  : Icons.crop_landscape_rounded,
              isSpeakerView ? l10n.roomGalleryView : l10n.roomSpeakerView,
              onTap: () => run(onChangeView),
            ),
        ];
        return ZoomSheetFrame(
          backgroundColor: ZoomPalette.barBg,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
          handleKeyboardInsets: false,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ZoomSheetHandle(),
                Container(
                  decoration: BoxDecoration(
                    color: ZoomPalette.controlFill,
                    borderRadius: BorderRadius.circular(UiRadius.pill),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      for (final reaction in reactions)
                        Expanded(
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () =>
                                run(() => maglis.sendChatMessage(reaction)),
                            child: SizedBox(
                              height: 52,
                              child: Center(
                                child: Text(
                                  reaction,
                                  textScaler: TextScaler.noScaling,
                                  style: const TextStyle(fontSize: 25),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                MeetingSheetButton(
                  icon: Icons.back_hand_rounded,
                  label: maglis.handRaised
                      ? l10n.roomLowerHand
                      : l10n.roomRaiseHand,
                  color: maglis.handRaised
                      ? ZoomPalette.handAmber
                      : ZoomPalette.controlFill,
                  onTap: () {
                    UiTouch.tick();
                    run(maglis.toggleHandRaise);
                  },
                ),
                const SizedBox(height: 14),
                _MoreGrid(buttons),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Three beside each other, without borders, as under More in Zoom.
class _MoreGrid extends StatelessWidget {
  final List<Widget> buttons;

  const _MoreGrid(this.buttons);

  @override
  Widget build(BuildContext context) {
    const int columns = 3;
    return Column(
      spacing: 8,
      children: [
        for (int i = 0; i < buttons.length; i += columns)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final button in buttons.skip(i).take(columns))
                Expanded(child: button),
              for (
                int pad = 0;
                pad < columns - buttons.skip(i).take(columns).length;
                pad++
              )
                const Expanded(child: SizedBox.shrink()),
            ],
          ),
      ],
    );
  }
}

class _MoreButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final String? count;
  final bool hasAlert;
  final VoidCallback onTap;

  const _MoreButton(
    this.icon,
    this.label, {
    this.color = ZoomPalette.textPrimary,
    this.count,
    this.hasAlert = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(UiRadius.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 80),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 13, 6, 10),
          child: Column(
            // Icons in one line, however long the names are.
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, color: color, size: 27),
                  if (hasAlert)
                    const PositionedDirectional(
                      start: -5,
                      top: -3,
                      child: AlertDot(),
                    ),
                  if (count case final count?)
                    PositionedDirectional(
                      start: 31,
                      top: -2,
                      child: Text(
                        count,
                        textScaler: TextScaler.noScaling,
                        style: UiType.display(
                          ZoomPalette.textSecondary,
                          size: 12.5,
                          height: 1.0,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.4),
                style: UiType.body(
                  ZoomPalette.textPrimary,
                  size: 13,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ── Leaving ──────────────────────────────────────────────────────────────────

class ZoomEndLeaveSheet extends StatefulWidget {
  final VoidCallback onLeave;

  /// Only the host can end the meeting for everyone.
  final VoidCallback? onEndForAll;

  const ZoomEndLeaveSheet({
    super.key,
    required this.onLeave,
    this.onEndForAll,
  });

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onLeave,
    VoidCallback? onEndForAll,
  }) => AppSheets.show<void>(
    context,
    builder: (_) =>
        ZoomEndLeaveSheet(onLeave: onLeave, onEndForAll: onEndForAll),
  );

  @override
  State<ZoomEndLeaveSheet> createState() => _ZoomEndLeaveSheetState();
}

class _ZoomEndLeaveSheetState extends State<ZoomEndLeaveSheet> {
  @override
  void initState() {
    super.initState();
    MaglisController.instance.sessionListenable.addListener(_closeIfOver);
  }

  @override
  void dispose() {
    MaglisController.instance.sessionListenable.removeListener(_closeIfOver);
    super.dispose();
  }

  /// The host can end the meeting while we are still being asked.
  void _closeIfOver() {
    if (!mounted || MaglisController.instance.inSession) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final onLeave = widget.onLeave;
    final onEndForAll = widget.onEndForAll;
    final l10n = context.l10n;
    void run(VoidCallback action) {
      Navigator.pop(context);
      action();
    }

    return ZoomSheetFrame(
      backgroundColor: ZoomPalette.barBg,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      handleKeyboardInsets: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ZoomSheetHandle(),
          if (onEndForAll case final onEndForAll?) ...[
            MeetingSheetButton(
              label: l10n.roomEndForAll,
              color: ZoomPalette.endRed,
              onTap: () => run(onEndForAll),
            ),
            const SizedBox(height: 10),
          ],
          MeetingSheetButton(
            label: l10n.dockLeaveMeeting,
            color: onEndForAll == null
                ? ZoomPalette.endRed
                : ZoomPalette.controlFill,
            ink: onEndForAll == null ? null : ZoomPalette.mutedRed,
            onTap: () => run(onLeave),
          ),
          const SizedBox(height: 10),
          MeetingSheetButton(
            label: l10n.cancel,
            color: ZoomPalette.controlFill,
            ink: ZoomPalette.accent,
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}

// ── Details ──────────────────────────────────────────────────────────────────

void showZoomMeetingInfoSheet(BuildContext context) {
  final maglis = MaglisController.instance;
  unawaited(
    AppSheets.show<void>(
      context,
      builder: (context) {
        final l10n = context.l10n;
        final host = maglis.participants
            .where((p) => p.isHost)
            .firstOrNull
            ?.nameIn(l10n);
        return ZoomSheetFrame(
          backgroundColor: ZoomPalette.barBg,
          padding: const EdgeInsets.only(top: 10, bottom: 18),
          handleKeyboardInsets: false,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ZoomSheetHandle(),
                MeetingSheetHeader(
                  maglis.meetingTitle.isEmpty
                      ? l10n.roomDetails
                      : maglis.meetingTitle,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (host != null) _InfoRow(l10n.roomHost, host),
                      _InfoRow(
                        l10n.meetingId,
                        meetingCodeText(l10n, maglis.roomCode),
                      ),
                      _InfoRow(
                        l10n.roomPeople,
                        l10n.digits('${maglis.participantCount} / 4'),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.roomLink,
                        style: UiType.body(
                          ZoomPalette.textSecondary,
                          size: 13.5,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const MeetingLinkField(),
                      const SizedBox(height: 16),
                      MeetingSheetButton(
                        icon: Icons.ios_share_rounded,
                        label: l10n.roomShare,
                        color: ZoomPalette.accent,
                        onTap: () => shareZoomInvite(
                          code: maglis.roomCode,
                          title: maglis.meetingTitle,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: UiType.body(
              ZoomPalette.textSecondary,
              size: 14,
              height: 1.35,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                style: UiType.display(ZoomPalette.textPrimary, size: 15),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
