import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p2p_rooms/meeting_ui.dart';
import 'package:quran_meeting/core/helpers/show_message.dart';
import 'package:quran_meeting/core/services/notification_service.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/interactive_mushaf_board.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/teacher_recitation_assistant_sheet.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:quran_meeting/meeting/quran_meeting_feature.dart';
import 'package:quran_meeting/meeting/services/p2p_meeting_service.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_join_lobby.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';
import 'package:share_plus/share_plus.dart';

/// The meeting screen: the package's ready-made `MeetingRoomView`, with the
/// Quran board and the teacher assistant plugged in.
class MeetingView extends StatefulWidget {
  const MeetingView({super.key, required this.meeting});

  final ScheduledMeeting meeting;

  @override
  State<MeetingView> createState() => _MeetingViewState();
}

class _MeetingViewState extends State<MeetingView> {
  MeetingRoomController? _controller;
  late final QuranMeetingFeature _quran = QuranMeetingFeature(
    meeting: widget.meeting,
  );

  @override
  void dispose() {
    _controller?.dispose();
    _quran.dispose();
    super.dispose();
  }

  void _join({
    required String displayName,
    required bool audioEnabled,
    required bool videoEnabled,
  }) {
    final controller = MeetingRoomController(
      connector: P2PMeetingService().connectorFor(widget.meeting),
      expectHost: widget.meeting.isHost,
      // Same id as earlier app versions, so they can still chat together.
      chatExtensionId: 'quran_meeting_chat',
      extensions: (room) => [_quran.createExtension(room)],
      onScreenShareStarting: () =>
          NotificationService.startScreenShareForegroundService(
            title: widget.meeting.title,
          ),
      onScreenShareStopped: NotificationService.stopScreenShareForegroundService,
    );
    _quran.bind(controller);
    setState(() => _controller = controller);
    unawaited(
      controller.join(
        displayName: displayName,
        audioEnabled: audioEnabled,
        videoEnabled: videoEnabled,
      ),
    );
  }

  Future<void> _shareLink(BuildContext context) async {
    final s = S.of(context);
    final shareText = widget.meeting.toShareText();
    await Clipboard.setData(ClipboardData(text: shareText));
    if (context.mounted) {
      ShowMessage.showToast(
        s.linkCopied,
        backgroundColor: Colors.green,
        context: context,
      );
    }
    await SharePlus.instance.share(ShareParams(text: shareText));
  }

  /// The app's own SVG artwork for the icons it has; Material icons for
  /// the rest.
  static Widget? _appIcon(MeetingIconKind kind, Color color, double size) {
    final asset = switch (kind) {
      MeetingIconKind.micOn => AppIcons.micOn,
      MeetingIconKind.micOff => AppIcons.micOff,
      MeetingIconKind.cameraOn => AppIcons.cameraOn,
      MeetingIconKind.cameraOff => AppIcons.cameraOff,
      MeetingIconKind.screenShare => AppIcons.screenShare,
      MeetingIconKind.screenShareStop => AppIcons.screenShareStop,
      MeetingIconKind.chat => AppIcons.chatBubble,
      MeetingIconKind.participants => AppIcons.participants,
      MeetingIconKind.hangUp => AppIcons.endCall,
      _ => null,
    };
    return asset == null ? null : AppSvgIcon(asset, size: size, color: color);
  }

  void _showNotice(BuildContext context, MeetingNotice notice) {
    final s = S.of(context);
    final message = switch (notice.kind) {
      MeetingNoticeKind.cameraFailed => s.cameraStartFailed,
      MeetingNoticeKind.microphoneFailed => s.microphoneStartFailed,
      _ => notice.detail ?? '',
    };
    if (message.isNotEmpty) ShowMessage.showToast(message, context: context);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return MeetingJoinLobby(
        meetingTitle: widget.meeting.title,
        onJoin:
            ({
              required String displayName,
              required bool audioEnabled,
              required bool videoEnabled,
            }) => _join(
              displayName: displayName,
              audioEnabled: audioEnabled,
              videoEnabled: videoEnabled,
            ),
      );
    }

    final s = S.of(context);
    return MeetingRoomView(
      controller: controller,
      title: widget.meeting.title,
      leading: const AppSvgIcon(
        AppIcons.quranLogo,
        size: 22,
        color: Colors.white,
      ),
      icons: const MeetingIcons(builder: _appIcon),
      // Tooltips only; the screen itself shows icons, no text.
      labels: MeetingLabels(
        micOn: s.micOn,
        micOff: s.micOff,
        cameraOn: s.cameraOn,
        cameraOff: s.cameraOff,
        flipCamera: s.flipCamera,
        screenShare: s.screenShare,
        stopScreenShare: s.stopScreenShare,
        chat: s.chat,
        participants: s.participants,
        devices: s.devices,
        leave: s.leaveMeeting,
        endForAll: s.endMeeting,
        connectionLog: s.connectionLog,
        retry: s.retry,
      ),
      listenables: [_quran],
      onNotice: _showNotice,
      topBarActions: (context, _) => [
        MeetingAction(
          icon: const AppSvgIcon(
            AppIcons.shareLink,
            size: 19,
            color: Colors.white,
          ),
          tooltip: s.shareLink,
          onPressed: () => _shareLink(context),
        ),
      ],
      controlActions: (context, room) => [
        if (room.isHost)
          MeetingAction(
            icon: const AppSvgIcon(
              AppIcons.quranLogo,
              size: 20,
              color: Colors.white,
            ),
            active: true,
            onPressed: () => showTeacherAssistantMenu(context, _quran),
          ),
      ],
      stageBuilder: (context, room) {
        // Students tell the teacher whether their screen fits two pages.
        final canTwoPage = MediaQuery.sizeOf(context).width >= 820;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _quran.reportSelfTwoPageCapability(canTwoPage);
        });
        if (!_quran.isMushafOpen) return null;
        return MeetingStage(
          child: InteractiveMushafBoard(feature: _quran),
          immersive: _quran.isMushafFullScreen,
        );
      },
      phaseBuilder: (context, room) {
        // Students waiting for the teacher get an explanation above the
        // package's icon-only status view.
        if (room.phase != MeetingPhase.waitingForHost) return null;
        return Column(
          children: [
            const Spacer(),
            Text(
              s.waitingForHost,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                s.autoJoiningWhenHostStarts,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
            ),
            SizedBox(height: 260, child: MeetingStatusView(controller: room)),
            const Spacer(),
          ],
        );
      },
    );
  }
}
