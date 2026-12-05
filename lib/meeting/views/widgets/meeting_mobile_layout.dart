import 'package:flutter/material.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/interactive_mushaf_board.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/teacher_recitation_assistant_sheet.dart';
import 'package:quran_meeting/meeting/meeting_controller.dart';
import 'package:quran_meeting/meeting/meeting_session.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_chat_panel.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_controls_bar.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_devices_sheet.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_logs_sheet.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_participants_panel.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_top_bar.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_video_grid.dart';

class MeetingMobileLayout extends StatelessWidget {
  const MeetingMobileLayout({
    super.key,
    required this.session,
    required this.controller,
    required this.meetingTitle,
    required this.onShareLink,
  });

  final MeetingSession session;
  final MeetingController controller;
  final String meetingTitle;
  final VoidCallback onShareLink;

  void _openChatSheet(BuildContext context) {
    controller.setChatOpen(true);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return MeetingChatPanel(
              messages:
                  controller.session?.chatMessages ?? session.chatMessages,
              onSend: controller.sendChatMessage,
              onClose: () => Navigator.pop(context),
            );
          },
        ),
      ),
    ).whenComplete(() => controller.setChatOpen(false));
  }

  void _openParticipantsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.65,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            return MeetingParticipantsPanel(
              participants:
                  controller.session?.participants ?? session.participants,
              onClose: () => Navigator.pop(context),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMushafFullScreen =
        session.isInteractiveMushafOpen && controller.isMushafFullScreen;
    return Column(
      children: [
        if (!isMushafFullScreen)
          MeetingTopBar(
            title: meetingTitle,
            participantCount: session.participants.length,
            connectionState: session.connectionState,
            onShareLink: onShareLink,
            onOpenLogs: () => showMeetingLogsSheet(context, controller),
          ),
        Expanded(
          child: session.isInteractiveMushafOpen
              ? InteractiveMushafBoard(
                  controller: controller,
                  session: session,
                )
              : MeetingVideoGrid(
                  participants: session.participants,
                  localRenderer: controller.localRenderer,
                  remoteRenderers: controller.remoteRenderers,
                  screenRenderers: controller.screenRenderers,
                  activeShares: session.activeShares,
                  focus: session.focus,
                  onFocusShare: controller.focusShare,
                  onFocusParticipant: controller.focusParticipant,
                  onClearFocus: controller.clearFocus,
                ),
        ),
        if (!isMushafFullScreen)
          MeetingControlsBar(
            audioMuted: session.audioMuted,
            audioEnabled: session.audioEnabled,
            videoEnabled: session.videoEnabled,
            isScreenSharing: session.isScreenSharing,
            isHost: session.room.isHost,
            unreadChatCount: session.unreadChatCount,
            onToggleMic: controller.toggleMic,
            onToggleCamera: controller.toggleCamera,
            onFlipCamera: controller.flipCamera,
            onToggleScreenShare: controller.toggleScreenShare,
            onToggleChat: () => _openChatSheet(context),
            onToggleParticipants: () => _openParticipantsSheet(context),
            onOpenDevices: () => showMeetingDevicesSheet(context, controller),
            onOpenTeacherAssistant: () =>
                showTeacherAssistantMenu(context, controller),
            onLeave: controller.leaveMeeting,
            onEndForAll: controller.endMeetingForAll,
          ),
      ],
    );
  }
}
