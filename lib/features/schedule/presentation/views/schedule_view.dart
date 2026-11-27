import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:quran_meeting/core/utiles/helper/adaptive_layout_widget.dart';
import 'package:quran_meeting/core/utiles/helper/show_messages.dart';
import 'package:quran_meeting/features/meeting/presentation/views/meeting_view.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/features/schedule/presentation/manger/cubit/schedule_cubit.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/desktop_layout.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/mobile_layout.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/schedual_card.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/tablet_layout.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:share_plus/share_plus.dart';

class ScheduleView extends StatelessWidget {
  const ScheduleView({super.key});

  void _handleCreateMeeting(
    BuildContext context,
    ScheduleMeetingModel schedule,
  ) {
    final cubit = context.read<ScheduleCubit>();
    final s = S.of(context);
    cubit.createMeeting(
      title: '${s.meetings} ${cubit.meetings.length + 1}',
      schedule: schedule,
    );
  }

  void _openMeeting(
    BuildContext context,
    ScheduledMeetingItemModel meeting,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MeetingView(meeting: meeting),
      ),
    );
  }

  Future<void> _shareMeetingLink(
    BuildContext context,
    ScheduledMeetingItemModel meeting,
  ) async {
    final s = S.of(context);
    final shareText = meeting.toShareText();
    await Clipboard.setData(ClipboardData(text: shareText));
    if (context.mounted) {
      ShowMessage.showToast(
        s.linkCopied,
        backgroundColor: Colors.green,
        context: context,
      );
    }
    await SharePlus.instance.share(
      ShareParams(text: shareText),
    );
  }

  Future<void> _handleJoinByCode(BuildContext context) async {
    final s = S.of(context);
    final cubit = context.read<ScheduleCubit>();
    final controller = TextEditingController();

    final rawInput = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.joinByCode),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: s.enterMeetingCodeOrLink,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(s.joinMeeting),
          ),
        ],
      ),
    );
    controller.dispose();

    if (rawInput == null || rawInput.isEmpty || !context.mounted) return;

    final parsed = ScheduledMeetingItemModel.tryFromShareInput(rawInput);
    if (parsed == null) {
      ShowMessage.showToast(s.invalidMeetingCode, context: context);
      return;
    }

    final result = await cubit.importMeetingFromLink(parsed);
    if (result == null || !context.mounted) return;

    ShowMessage.showToast(
      result.isUpdated ? s.meetingUpdatedFromLink : s.meetingSavedFromLink,
      backgroundColor: Colors.green,
      context: context,
    );
    _openMeeting(context, result.meeting);
  }

  Future<void> _handleEditMeeting(
    BuildContext context,
    ScheduledMeetingItemModel meeting,
  ) async {
    final cubit = context.read<ScheduleCubit>();
    final controller = TextEditingController(text: meeting.title);
    final updatedMeeting = await showDialog<ScheduledMeetingItemModel>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      S.of(dialogContext).meetings,
                      style: Theme.of(dialogContext).textTheme.titleLarge,
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    labelText: S.of(dialogContext).meetings,
                  ),
                ),
                const SizedBox(height: 16),
                ScheduleCard(
                  initialSchedule: meeting.schedule,
                  submitButtonText: MaterialLocalizations.of(
                    dialogContext,
                  ).saveButtonLabel,
                  onMeetingCreate: (newSchedule) {
                    final newTitle = controller.text.trim();
                    Navigator.pop(
                      dialogContext,
                      meeting.copyWith(
                        title: newTitle.isEmpty ? meeting.title : newTitle,
                        schedule: newSchedule,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.dispose();

    if (updatedMeeting == null) return;
    await cubit.updateMeeting(updatedMeeting);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ScheduleCubit, ScheduleState>(
      listener: (context, state) {
        if (state is ScheduleFailure) {
          ShowMessage.showToast(state.errMessage, context: context);
        }
      },
      builder: (context, state) {
        final cubit = context.read<ScheduleCubit>();
        final meetings = state is ScheduleLoaded
            ? state.meetings
            : cubit.meetings;
        final isLoading = state is ScheduleLoading;

        return Scaffold(
          body: SafeArea(
            child: AdaptiveLayout(
              mobileLayout: (context) => ScheduleMobileLayout(
                meetings: meetings,
                isLoading: isLoading,
                onMeetingCreate: (schedule) =>
                    _handleCreateMeeting(context, schedule),
                onJoinByCode: () => _handleJoinByCode(context),
                onMeetingTap: (meeting) => _openMeeting(context, meeting),
                onShareLink: (meeting) => _shareMeetingLink(context, meeting),
                onToggleNotification: (meeting) =>
                    cubit.toggleMeetingNotifications(meeting),
                onMeetingEdit: (meeting) =>
                    _handleEditMeeting(context, meeting),
                onMeetingDelete: (meeting) => cubit.deleteMeeting(meeting),
              ),
              tabletLayout: (context) => ScheduleTabletLayout(
                meetings: meetings,
                isLoading: isLoading,
                onMeetingCreate: (schedule) =>
                    _handleCreateMeeting(context, schedule),
                onJoinByCode: () => _handleJoinByCode(context),
                onMeetingTap: (meeting) => _openMeeting(context, meeting),
                onShareLink: (meeting) => _shareMeetingLink(context, meeting),
                onToggleNotification: (meeting) =>
                    cubit.toggleMeetingNotifications(meeting),
                onMeetingEdit: (meeting) =>
                    _handleEditMeeting(context, meeting),
                onMeetingDelete: (meeting) => cubit.deleteMeeting(meeting),
              ),
              desktopLayout: (context) => ScheduleDesktopLayout(
                meetings: meetings,
                isLoading: isLoading,
                onMeetingCreate: (schedule) =>
                    _handleCreateMeeting(context, schedule),
                onJoinByCode: () => _handleJoinByCode(context),
                onMeetingTap: (meeting) => _openMeeting(context, meeting),
                onShareLink: (meeting) => _shareMeetingLink(context, meeting),
                onToggleNotification: (meeting) =>
                    cubit.toggleMeetingNotifications(meeting),
                onMeetingEdit: (meeting) =>
                    _handleEditMeeting(context, meeting),
                onMeetingDelete: (meeting) => cubit.deleteMeeting(meeting),
              ),
            ),
          ),
        );
      },
    );
  }
}
