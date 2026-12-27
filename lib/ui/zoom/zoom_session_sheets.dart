import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/maglis_link_service.dart';
import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../design/ui_style.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'meeting_name.dart';
import 'room_door.dart';
import 'zoom_palette.dart';
import 'zoom_prejoin_sheets.dart' show meetingCodeText;
import 'zoom_sheet_chrome.dart';

const BorderSide _line = BorderSide(color: Color(0x1FFFFFFF));
const BoxConstraints _touch = BoxConstraints(minWidth: 48, minHeight: 48);

/// The main button of the dark Zoom sheets. Uses [ZoomSolidButton] so red and
/// dark buttons keep their exact color instead of the theme's gradient.
class MeetingSheetButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color color;
  final Color ink;
  final VoidCallback? onTap;

  const MeetingSheetButton({
    super.key,
    this.icon,
    required this.label,
    this.color = ZoomPalette.pillBg,
    this.ink = Colors.white,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => ZoomSolidButton(
    backgroundColor: color,
    foregroundColor: ink,
    disabledBackgroundColor: color.withValues(alpha: 0.35),
    disabledForegroundColor: ink.withValues(alpha: 0.45),
    minHeight: 48,
    borderRadius: BorderRadius.circular(12),
    padding: const EdgeInsets.symmetric(horizontal: 16),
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
      color: ZoomPalette.pillBg,
      borderRadius: BorderRadius.circular(UiRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _copy(url),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _isCopied ? l10n.meetingLinkCopied : url.split('//').last,
                  textDirection: _isCopied ? null : TextDirection.ltr,
                  textAlign: TextAlign.start,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiType.display(Colors.white, size: 14.5),
                ),
              ),
              const SizedBox(width: 10),
              Tooltip(
                message: l10n.homeCopyLink,
                child: Icon(
                  _isCopied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 20,
                  color: _isCopied
                      ? ZoomPalette.speakingGreen
                      : ZoomPalette.blueBright,
                ),
              ),
            ],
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
          backgroundColor: ZoomPalette.sheetBg,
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
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 8),
                  children: [
                    if (requests.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          18,
                          4,
                          12,
                          4,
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
                              TextButton(
                                onPressed: () {
                                  for (final req in List.of(requests)) {
                                    maglis.answerJoinRequest(
                                      req.id,
                                      isWelcome: true,
                                    );
                                  }
                                },
                                child: Text(
                                  l10n.roomAdmitAll,
                                  style: UiType.button(
                                    ZoomPalette.blueBright,
                                    size: 12.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      for (final req in requests)
                        _WaitingRow(id: req.id, name: req.name),
                      const Divider(
                        height: 12,
                        thickness: 0.7,
                        color: Color(0x1FFFFFFF),
                      ),
                    ],
                    for (final person in people) _PersonRow(person),
                  ],
                ),
              ),
              if (AskBeforeJoinTile.isOurs) const AskBeforeJoinTile(),
              Container(
                decoration: const BoxDecoration(border: Border(top: _line)),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: MeetingSheetButton(
                        icon: Icons.person_add_alt_1_rounded,
                        label: l10n.meetingInvite,
                        color: ZoomPalette.blue,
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
                                  : ZoomPalette.pillBg,
                              ink: maglis.handRaised
                                  ? Colors.black87
                                  : Colors.white,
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
      p.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
      color: p.micMuted ? ZoomPalette.textMuted : Colors.white,
      size: 21,
    );
    final row = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(18, 6, isUpToUs ? 6 : 18, 6),
      child: Row(
        children: [
          _PersonAvatar(person: p),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        p.nameIn(l10n),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiType.rowTitle(Colors.white),
                      ),
                    ),
                    if (p.isLocal) ...[
                      const SizedBox(width: 7),
                      Tooltip(
                        message: l10n.homeYourName,
                        child: const Icon(
                          Icons.edit_rounded,
                          color: ZoomPalette.blueBright,
                          size: 16,
                        ),
                      ),
                    ],
                  ],
                ),
                if (roles.isNotEmpty)
                  Text(
                    roles.join(' · '),
                    style: UiType.body(
                      p.isReciting
                          ? ZoomPalette.speakingGreen
                          : ZoomPalette.textMuted,
                      size: 13,
                      height: 1.35,
                    ),
                  ),
              ],
            ),
          ),
          if (p.handRaised) ...[
            const Icon(
              Icons.back_hand_rounded,
              color: ZoomPalette.handAmber,
              size: 20,
            ),
            const SizedBox(width: 8),
          ],
          // Nobody can be unmuted from here, only muted.
          if (isUpToUs && !p.micMuted)
            IconButton(
              tooltip: l10n.meetingMute,
              style: IconButton.styleFrom(
                backgroundColor: ZoomPalette.pillBg,
                fixedSize: const Size.square(38),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.standard,
              ),
              onPressed: () => MaglisController.instance.muteParticipant(p.id),
              icon: microphone,
            )
          else
            SizedBox(width: 48, height: 48, child: Center(child: microphone)),
          Icon(
            p.videoOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
            color: p.videoOn ? Colors.white : ZoomPalette.textMuted,
            size: 21,
          ),
          if (isUpToUs)
            IconButton(
              tooltip: l10n.roomRemove,
              constraints: _touch,
              onPressed: () => unawaited(removeFromMeeting(context, p)),
              icon: const Icon(
                Icons.person_remove_rounded,
                color: ZoomPalette.textMuted,
                size: 21,
              ),
            ),
        ],
      ),
    );
    if (!p.isLocal) return row;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => unawaited(showMeetingNameDialog(context)),
        child: row,
      ),
    );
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
      padding: const EdgeInsetsDirectional.fromSTEB(18, 4, 12, 4),
      child: Row(
        children: [
          MeetingAvatar(id: id, name: label, radius: 18),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiType.rowTitle(Colors.white),
            ),
          ),
          IconButton(
            tooltip: l10n.roomDecline,
            constraints: _touch,
            onPressed: () => maglis.answerJoinRequest(id, isWelcome: false),
            icon: const Icon(
              Icons.close_rounded,
              color: ZoomPalette.textMuted,
              size: 20,
            ),
          ),
          ZoomSolidButton(
            backgroundColor: ZoomPalette.blue,
            borderRadius: BorderRadius.circular(8),
            minHeight: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onPressed: () => maglis.answerJoinRequest(id, isWelcome: true),
            child: Text(
              l10n.roomLetIn,
              maxLines: 1,
              style: UiType.button(Colors.white, size: 12.5),
            ),
          ),
        ],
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
          shape: BoxShape.circle,
          border: Border.all(
            color: isLive ? ZoomPalette.speakingGreen : Colors.transparent,
            width: 2,
          ),
        ),
        child: MeetingAvatar(
          id: person.id,
          name: person.displayName,
          radius: 19,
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
      backgroundColor: ZoomPalette.sheetBg,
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
                          const Icon(
                            Icons.forum_rounded,
                            size: 44,
                            color: ZoomPalette.textMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.roomChatEmpty,
                            textAlign: TextAlign.center,
                            style: UiType.body(ZoomPalette.textMuted),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                // From the bottom up, so the newest is always in view.
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (_, i) =>
                      _Message(messages[messages.length - 1 - i]),
                );
              },
            ),
          ),
          Container(
            decoration: const BoxDecoration(border: Border(top: _line)),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  _QuickChip(
                    icon: Icons.menu_book_rounded,
                    label: l10n.roomSendPage,
                    onTap: () {
                      final page = AppState.instance.currentMushafPage.value;
                      maglis.sendChatMessage(
                        l10n.digits(l10n.pageNumber(page)),
                      );
                    },
                  ),
                  _QuickChip(
                    label: l10n.roomQuickSalam,
                    onTap: () => maglis.sendChatMessage(l10n.roomQuickSalam),
                  ),
                  _QuickChip(
                    label: l10n.roomQuickReady,
                    onTap: () => maglis.sendChatMessage(l10n.roomQuickReady),
                  ),
                  _QuickChip(
                    label: l10n.roomQuickRepeat,
                    onTap: () => maglis.sendChatMessage(l10n.roomQuickRepeat),
                  ),
                  _QuickChip(
                    label: l10n.roomQuickJazakallah,
                    onTap: () =>
                        maglis.sendChatMessage(l10n.roomQuickJazakallah),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    style: UiType.body(Colors.white, height: 1.35),
                    cursorColor: ZoomPalette.blueBright,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: l10n.roomChatHint,
                      hintStyle: UiType.body(
                        ZoomPalette.textMuted,
                        height: 1.35,
                      ),
                      counterText: '',
                      filled: true,
                      fillColor: ZoomPalette.pillBg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: l10n.roomChatHint,
                  style: IconButton.styleFrom(
                    backgroundColor: ZoomPalette.blue,
                    fixedSize: const Size.square(46),
                  ),
                  onPressed: _send,
                  icon: const UiMirrorInRtl(
                    child: Icon(
                      Icons.send_rounded,
                      size: 21,
                      color: Colors.white,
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

class _QuickChip extends StatelessWidget {
  final IconData? icon;
  final String label;
  final VoidCallback onTap;

  const _QuickChip({this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: ZoomPalette.pillBg,
    borderRadius: BorderRadius.circular(999),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon case final icon?) ...[
              Icon(icon, size: 14, color: ZoomPalette.mushafTeal),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              maxLines: 1,
              style: UiType.display(
                Colors.white,
                size: 12,
                weight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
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
            _copied ? ZoomPalette.speakingGreen : ZoomPalette.textMuted,
            size: 12.5,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 4),
        if (isReaction)
          Text(m.text, style: const TextStyle(fontSize: 34))
        else
          InkWell(
            onTap: () => _copy(m.text),
            borderRadius: BorderRadius.circular(UiRadius.lg),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: m.isLocal ? ZoomPalette.blue : ZoomPalette.pillBg,
                borderRadius: BorderRadius.circular(UiRadius.lg),
              ),
              child: Text(
                m.text,
                style: UiType.body(Colors.white, height: 1.4),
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
          if (maglis.isScreenShareSupported)
            _MoreButton(
              isSharing
                  ? Icons.stop_screen_share_rounded
                  : Icons.screen_share_rounded,
              isSharing ? l10n.roomStopShare : l10n.roomShareScreen,
              color: isSharing ? ZoomPalette.speakingGreen : Colors.white,
              onTap: () => run(() => unawaited(maglis.toggleScreenShare())),
            ),
          _MoreButton(
            Icons.auto_stories_rounded,
            l10n.roomSyncPage,
            onTap: () => run(onBringEveryone),
          ),
          _MoreButton(
            Icons.person_add_alt_1_rounded,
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
          backgroundColor: ZoomPalette.sheetBg,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
                Row(
                  children: [
                    for (final reaction in reactions)
                      Expanded(
                        child: Center(
                          child: Material(
                            color: ZoomPalette.pillBg,
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () =>
                                  run(() => maglis.sendChatMessage(reaction)),
                              child: SizedBox.square(
                                dimension: 48,
                                child: Center(
                                  child: Text(
                                    reaction,
                                    textScaler: TextScaler.noScaling,
                                    style: const TextStyle(fontSize: 24),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                MeetingSheetButton(
                  icon: Icons.back_hand_rounded,
                  label: maglis.handRaised
                      ? l10n.roomLowerHand
                      : l10n.roomRaiseHand,
                  color: maglis.handRaised
                      ? ZoomPalette.handAmber
                      : ZoomPalette.pillBg,
                  ink: maglis.handRaised ? Colors.black87 : Colors.white,
                  onTap: () => run(maglis.toggleHandRaise),
                ),
                const SizedBox(height: 20),
                _MoreGrid(buttons),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Equal buttons, as high as the longest text in their row needs: in some
/// languages, or with large text, one word becomes three lines.
class _MoreGrid extends StatelessWidget {
  final List<Widget> buttons;

  const _MoreGrid(this.buttons);

  @override
  Widget build(BuildContext context) {
    final bool isWide = MediaQuery.sizeOf(context).width >= 600;
    final int columns = DialogTokens.isTight(context)
        ? 2
        : isWide || buttons.length == 3
        ? buttons.length
        : 2;
    return Column(
      spacing: 10,
      children: [
        for (int i = 0; i < buttons.length; i += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                for (final button in buttons.skip(i).take(columns))
                  Expanded(child: button),
              ],
            ),
          ),
      ],
    );
  }
}

class _MoreButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _MoreButton(
    this.icon,
    this.label, {
    this.color = Colors.white,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: ZoomPalette.pillBg,
      borderRadius: BorderRadius.circular(UiRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 92),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 26),
                const SizedBox(height: 8),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: UiType.body(
                    color,
                    size: 13.5,
                    height: 1.25,
                    weight: FontWeight.w500,
                  ),
                ),
              ],
            ),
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
      backgroundColor: ZoomPalette.sheetBg,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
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
                : ZoomPalette.pillBg,
            onTap: () => run(onLeave),
          ),
          const SizedBox(height: 4),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.pop(context),
            child: Text(
              l10n.cancel,
              style: UiType.button(ZoomPalette.blueBright, size: 15),
            ),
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
          backgroundColor: ZoomPalette.sheetBg,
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
                  padding: const EdgeInsets.symmetric(horizontal: 20),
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
                      const SizedBox(height: 10),
                      Text(
                        l10n.roomLink,
                        style: UiType.body(
                          ZoomPalette.textMuted,
                          size: 14,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const MeetingLinkField(),
                      const SizedBox(height: 16),
                      MeetingSheetButton(
                        icon: Icons.ios_share_rounded,
                        label: l10n.roomShare,
                        color: ZoomPalette.blue,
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
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Text(
          label,
          style: UiType.body(ZoomPalette.textMuted, size: 14, height: 1.35),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiType.display(Colors.white, size: 15),
          ),
        ),
      ],
    ),
  );
}
