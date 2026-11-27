import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:quran_meeting/features/meeting/presentation/manger/cubit/meeting_cubit.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_chat_panel.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_controls_bar.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_devices_sheet.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_logs_sheet.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_participants_panel.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_tablet_layout.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_top_bar.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_video_grid.dart';

class MeetingDesktopLayout extends StatelessWidget {
  const MeetingDesktopLayout({
    super.key,
    required this.state,
    required this.meetingTitle,
    required this.activePanel,
    required this.onPanelChanged,
    required this.onShareLink,
  });

  final MeetingConnected state;
  final String meetingTitle;
  final MeetingSidePanel activePanel;
  final ValueChanged<MeetingSidePanel> onPanelChanged;
  final VoidCallback onShareLink;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MeetingCubit>();

    return Column(
      children: [
        MeetingTopBar(
          title: meetingTitle,
          participantCount: state.participants.length,
          connectionState: state.connectionState,
          onShareLink: onShareLink,
          onOpenLogs: () => showMeetingLogsSheet(context),
        ),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: MeetingVideoGrid(
                  participants: state.participants,
                  localRenderer: cubit.localRenderer,
                  remoteRenderers: cubit.remoteRenderers,
                  screenRenderers: cubit.screenRenderers,
                  activeShares: state.activeShares,
                  focus: state.focus,
                  onFocusShare: cubit.focusShare,
                  onFocusParticipant: cubit.focusParticipant,
                  onClearFocus: cubit.clearFocus,
                ),
              ),
              if (activePanel != MeetingSidePanel.none)
                SizedBox(
                  width: 340,
                  child: activePanel == MeetingSidePanel.chat
                      ? MeetingChatPanel(
                          messages: state.chatMessages,
                          onSend: cubit.sendChatMessage,
                          onClose: () => onPanelChanged(MeetingSidePanel.none),
                        )
                      : MeetingParticipantsPanel(
                          participants: state.participants,
                          onClose: () => onPanelChanged(MeetingSidePanel.none),
                        ),
                ),
            ],
          ),
        ),
        MeetingControlsBar(
          audioMuted: state.audioMuted,
          audioEnabled: state.audioEnabled,
          videoEnabled: state.videoEnabled,
          isScreenSharing: state.isScreenSharing,
          isHost: state.room.isHost,
          unreadChatCount: state.unreadChatCount,
          onToggleMic: cubit.toggleMic,
          onToggleCamera: cubit.toggleCamera,
          onFlipCamera: cubit.flipCamera,
          onToggleScreenShare: cubit.toggleScreenShare,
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
            onOpenDevices: () => showMeetingDevicesSheet(context),
          onLeave: cubit.leaveMeeting,
          onEndForAll: cubit.endMeetingForAll,
        ),
      ],
    );
  }
}

