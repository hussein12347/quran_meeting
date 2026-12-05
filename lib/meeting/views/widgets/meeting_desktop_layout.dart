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

class MeetingDesktopLayout extends StatelessWidget {
  const MeetingDesktopLayout({
    super.key,
    required this.session,
    required this.controller,
    required this.meetingTitle,
    required this.activePanel,
    required this.onPanelChanged,
    required this.onShareLink,
  });

  final MeetingSession session;
  final MeetingController controller;
  final String meetingTitle;
  final MeetingSidePanel activePanel;
  final ValueChanged<MeetingSidePanel> onPanelChanged;
  final VoidCallback onShareLink;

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
          child: Row(
            children: [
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
              if (!isMushafFullScreen && activePanel != MeetingSidePanel.none)
                SizedBox(
                  width: 340,
                  child: activePanel == MeetingSidePanel.chat
                      ? MeetingChatPanel(
                          messages: session.chatMessages,
                          onSend: controller.sendChatMessage,
                          onClose: () => onPanelChanged(MeetingSidePanel.none),
                        )
                      : MeetingParticipantsPanel(
                          participants: session.participants,
                          onClose: () => onPanelChanged(MeetingSidePanel.none),
                        ),
                ),
            ],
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
            onToggleChat: () => onPanelChanged(
              activePanel == MeetingSidePanel.chat
                  ? MeetingSidePanel.none
                  : MeetingSidePanel.chat,
            ),
            onToggleParticipants: () => onPanelChanged(
              activePanel == MeetingSidePanel.participants
                  ? MeetingSidePanel.none
                  : MeetingSidePanel.participants,
            ),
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
