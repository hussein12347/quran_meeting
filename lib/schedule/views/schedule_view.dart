import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quran_meeting/core/helpers/adaptive_layout.dart';
import 'package:quran_meeting/core/helpers/show_message.dart';
import 'package:quran_meeting/meeting/views/meeting_view.dart';
import 'package:quran_meeting/schedule/models/schedule_meeting.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';
import 'package:quran_meeting/schedule/schedule_controller.dart';
import 'package:quran_meeting/schedule/views/widgets/desktop_layout.dart';
import 'package:quran_meeting/schedule/views/widgets/mobile_layout.dart';
import 'package:quran_meeting/schedule/views/widgets/schedule_card.dart';
import 'package:quran_meeting/schedule/views/widgets/tablet_layout.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:share_plus/share_plus.dart';

class ScheduleView extends StatefulWidget {
  const ScheduleView({super.key});

  @override
  State<ScheduleView> createState() => _ScheduleViewState();
}

class _ScheduleViewState extends State<ScheduleView> {
  final ScheduleController _schedule = ScheduleController.instance;
  StreamSubscription<String>? _errorsSubscription;

  @override
  void initState() {
    super.initState();
    _errorsSubscription = _schedule.errors.listen((message) {
      if (!mounted) return;
      ShowMessage.showToast(message, context: context);
    });
  }

  @override
  void dispose() {
    _errorsSubscription?.cancel();
    super.dispose();
  }

  void _handleCreateMeeting(BuildContext context, MeetingSchedule schedule) {
    final s = S.of(context);
    _schedule.createMeeting(
      title: '${s.meetings} ${_schedule.meetings.length + 1}',
      schedule: schedule,
    );
  }

  void _openMeeting(BuildContext context, ScheduledMeeting meeting) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MeetingView(meeting: meeting)),
    );
  }

  Future<void> _shareMeetingLink(
    BuildContext context,
    ScheduledMeeting meeting,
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
    await SharePlus.instance.share(ShareParams(text: shareText));
  }

  Future<void> _handleJoinByCode(BuildContext context) async {
    final s = S.of(context);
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
          decoration: InputDecoration(hintText: s.enterMeetingCodeOrLink),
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

    final parsed = ScheduledMeeting.tryFromShareInput(rawInput);
    if (parsed == null) {
      ShowMessage.showToast(s.invalidMeetingCode, context: context);
      return;
    }

    final result = await _schedule.importMeetingFromLink(parsed);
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
    ScheduledMeeting meeting,
  ) async {
    final controller = TextEditingController(text: meeting.title);
    final updatedMeeting = await showDialog<ScheduledMeeting>(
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
                  submitButtonText: MaterialLocalizations.of(dialogContext)
                      .saveButtonLabel,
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
    await _schedule.updateMeeting(updatedMeeting);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _schedule,
      builder: (context, _) {
        final meetings = _schedule.meetings;
        final isLoading = _schedule.isLoading;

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
                    _schedule.toggleMeetingNotifications(meeting),
                onMeetingEdit: (meeting) =>
                    _handleEditMeeting(context, meeting),
                onMeetingDelete: (meeting) => _schedule.deleteMeeting(meeting),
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
                    _schedule.toggleMeetingNotifications(meeting),
                onMeetingEdit: (meeting) =>
                    _handleEditMeeting(context, meeting),
                onMeetingDelete: (meeting) => _schedule.deleteMeeting(meeting),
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
                    _schedule.toggleMeetingNotifications(meeting),
                onMeetingEdit: (meeting) =>
                    _handleEditMeeting(context, meeting),
                onMeetingDelete: (meeting) => _schedule.deleteMeeting(meeting),
              ),
            ),
          ),
        );
      },
    );
  }
}
