import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:quran_meeting/features/meeting/presentation/manger/cubit/meeting_cubit.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_chat_panel.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_controls_bar.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_devices_sheet.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_logs_sheet.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_participants_panel.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_top_bar.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_video_grid.dart';

class MeetingMobileLayout extends StatelessWidget {
  const MeetingMobileLayout({
    super.key,
    required this.state,
    required this.meetingTitle,
    required this.onShareLink,
  });

  final MeetingConnected state;
  final String meetingTitle;
  final VoidCallback onShareLink;

  void _openChatSheet(BuildContext context) {
    final cubit = context.read<MeetingCubit>();
    cubit.setChatOpen(true);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: BlocBuilder<MeetingCubit, MeetingState>(
            builder: (context, sheetState) {
              final messages = sheetState is MeetingConnected
                  ? sheetState.chatMessages
                  : state.chatMessages;
              return MeetingChatPanel(
                messages: messages,
                onSend: cubit.sendChatMessage,
                onClose: () => Navigator.pop(context),
              );
            },
          ),
        ),
      ),
    ).whenComplete(() => cubit.setChatOpen(false));
  }

  void _openParticipantsSheet(BuildContext context) {
    final cubit = context.read<MeetingCubit>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.65,
          child: BlocBuilder<MeetingCubit, MeetingState>(
            builder: (context, sheetState) {
              final participants = sheetState is MeetingConnected
                  ? sheetState.participants
                  : state.participants;
              return MeetingParticipantsPanel(
                participants: participants,
                onClose: () => Navigator.pop(context),
              );
            },
          ),
        ),
      ),
    );
  }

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
          onToggleChat: () => _openChatSheet(context),
          onToggleParticipants: () => _openParticipantsSheet(context),
          onOpenDevices: () => showMeetingDevicesSheet(context),
          onLeave: cubit.leaveMeeting,
          onEndForAll: cubit.endMeetingForAll,
        ),
      ],
    );
  }
}
