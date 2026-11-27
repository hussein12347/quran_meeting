import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:quran_meeting/core/utiles/helper/show_messages.dart';
import 'package:quran_meeting/core/widgets/custom_button.dart';
import 'package:quran_meeting/core/widgets/custom_segmented_button.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/day_schedule_box.dart';
import 'package:quran_meeting/features/schedule/presentation/views/widgets/schedule_picker_field.dart';
import 'package:quran_meeting/generated/l10n.dart';

class ScheduleCard extends StatefulWidget {
  const ScheduleCard({
    super.key,
    required this.onMeetingCreate,
    this.initialType = MeetingScheduleType.oneTime,
    this.initialSchedule,
    this.submitButtonText,
    this.isLoading = false,
  });

  final ValueChanged<ScheduleMeetingModel> onMeetingCreate;
  final MeetingScheduleType initialType;
  final ScheduleMeetingModel? initialSchedule;
  final String? submitButtonText;
  final bool isLoading;

  @override
  State<ScheduleCard> createState() => _ScheduleCardState();
}

class _ScheduleCardState extends State<ScheduleCard> {
  static const List<int> _orderedWeekdays = [
    DateTime.sunday,
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
    DateTime.saturday,
  ];

  late MeetingScheduleType _scheduleType;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = const TimeOfDay(hour: 16, minute: 30);
  final Map<int, List<TimeOfDay>> _recurringSchedule = {};

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSchedule;
    if (initial != null) {
      _scheduleType = initial.type;
      if (initial.date != null) {
        _selectedDate = initial.date!;
      }
      if (initial.time != null) {
        _selectedTime = initial.time!;
      }
      for (final entry in initial.recurringSchedule.entries) {
        _recurringSchedule[entry.key] = List<TimeOfDay>.from(entry.value);
      }
    } else {
      _scheduleType = widget.initialType;
    }
  }

  String _weekdayLabel(S s, int weekday) {
    return switch (weekday) {
      DateTime.sunday => s.sunday,
      DateTime.monday => s.monday,
      DateTime.tuesday => s.tuesday,
      DateTime.wednesday => s.wednesday,
      DateTime.thursday => s.thursday,
      DateTime.friday => s.friday,
      DateTime.saturday => s.saturday,
      _ => '',
    };
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(now) ? now : _selectedDate,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _pickOneTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (picked != null) {
      setState(() => _selectedTime = picked);
    }
  }

  void _toggleWeekday(int weekday) {
    setState(() {
      if (_recurringSchedule.containsKey(weekday)) {
        _recurringSchedule.remove(weekday);
      } else {
        _recurringSchedule[weekday] = [];
      }
    });
  }

  Future<void> _editTimeForDay(int weekday, TimeOfDay oldTime) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: oldTime,
    );
    if (picked == null) return;

    final times = _recurringSchedule[weekday];
    if (times == null) return;

    final alreadyExists = times.any(
      (t) =>
          t.hour == picked.hour &&
          t.minute == picked.minute &&
          (t.hour != oldTime.hour || t.minute != oldTime.minute),
    );
    if (alreadyExists) return;

    setState(() {
      final index = times.indexWhere(
        (t) => t.hour == oldTime.hour && t.minute == oldTime.minute,
      );
      if (index != -1) {
        times[index] = picked;
      }
    });
  }

  Future<void> _addTimeForDay(int weekday) async {
    final existingTimes = _recurringSchedule[weekday] ?? [];
    final picked = await showTimePicker(
      context: context,
      initialTime: existingTimes.isNotEmpty
          ? existingTimes.last
          : _selectedTime,
    );
    if (picked == null) return;

    final alreadyExists = existingTimes.any(
      (t) => t.hour == picked.hour && t.minute == picked.minute,
    );
    if (alreadyExists) return;

    setState(() {
      _recurringSchedule.putIfAbsent(weekday, () => []).add(picked);
    });
  }

  void _removeTimeForDay(int weekday, TimeOfDay time) {
    setState(() {
      final times = _recurringSchedule[weekday];
      if (times == null) return;
      times.removeWhere((t) => t.hour == time.hour && t.minute == time.minute);
    });
  }

  void _handleCreateMeeting() {
    final s = S.of(context);
    if (_scheduleType == MeetingScheduleType.oneTime) {
      widget.onMeetingCreate(
        ScheduleMeetingModel(
          type: MeetingScheduleType.oneTime,
          date: _selectedDate,
          time: _selectedTime,
        ),
      );
      return;
    }

    if (_recurringSchedule.isEmpty) {
      ShowMessage.showToast(s.selectAtLeastOneDay, context: context);
      return;
    }

    final hasEmptyTimes = _recurringSchedule.values.any((times) => times.isEmpty);
    if (hasEmptyTimes) {
      ShowMessage.showToast(s.selectAtLeastOneTime, context: context);
      return;
    }

    final unmodifiableSchedule = <int, List<TimeOfDay>>{
      for (final day in _orderedWeekdays)
        if (_recurringSchedule.containsKey(day))
          day: List<TimeOfDay>.unmodifiable(_recurringSchedule[day]!),
    };

    widget.onMeetingCreate(
      ScheduleMeetingModel(
        type: MeetingScheduleType.recurring,
        recurringSchedule: Map<int, List<TimeOfDay>>.unmodifiable(
          unmodifiableSchedule,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.25 : 0.45,
          ),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CustomSegmentedButton<MeetingScheduleType>(
            selectedValue: _scheduleType,
            onChanged: (value) => setState(() => _scheduleType = value),
            items: [
              CustomSegmentItem(
                value: MeetingScheduleType.oneTime,
                label: s.oneTime,
              ),
              CustomSegmentItem(
                value: MeetingScheduleType.recurring,
                label: s.recurring,
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_scheduleType == MeetingScheduleType.oneTime)
            _buildOneTimeSection(context, s)
          else
            _buildRecurringSection(context, s),
          const SizedBox(height: 22),
          CustomButton(
            text: widget.submitButtonText ?? s.createMeeting,
            isLoading: widget.isLoading,
            onPressed: _handleCreateMeeting,
          ),
        ],
      ),
    );
  }

  Widget _buildOneTimeSection(BuildContext context, S s) {
    final theme = Theme.of(context);
    final formattedDate = DateFormat('MM/dd/yyyy').format(_selectedDate);
    final formattedTime = _selectedTime.format(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.date, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        SchedulePickerField(
          text: formattedDate,
          icon: Icons.calendar_today_outlined,
          onTap: _pickDate,
        ),
        const SizedBox(height: 16),
        Text(s.time, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        SchedulePickerField(
          text: formattedTime,
          icon: Icons.access_time_rounded,
          onTap: _pickOneTime,
        ),
      ],
    );
  }

  Widget _buildRecurringSection(BuildContext context, S s) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final selectedDays = _orderedWeekdays
        .where(_recurringSchedule.containsKey)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.chooseDaysOfWeek, style: theme.textTheme.labelLarge),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: _orderedWeekdays.map((weekday) {
            final isSelected = _recurringSchedule.containsKey(weekday);
            return InkWell(
              onTap: () => _toggleWeekday(weekday),
              borderRadius: BorderRadius.circular(24),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.surfaceContainerHighest.withValues(
                          alpha: isDark ? 0.35 : 0.5,
                        ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isSelected
                        ? colorScheme.primary
                        : colorScheme.outlineVariant.withValues(
                            alpha: isDark ? 0.25 : 0.45,
                          ),
                  ),
                ),
                child: Text(
                  _weekdayLabel(s, weekday),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: isSelected
                        ? colorScheme.onPrimary
                        : colorScheme.onSurface.withValues(alpha: 0.78),
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        if (selectedDays.isNotEmpty) ...[
          const SizedBox(height: 18),
          ...selectedDays.map(
            (weekday) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DayScheduleBox(
                dayLabel: _weekdayLabel(s, weekday),
                addTimeLabel: s.addTime,
                times: _recurringSchedule[weekday] ?? const [],
                onAddTime: () => _addTimeForDay(weekday),
                onEditTime: (time) => _editTimeForDay(weekday, time),
                onRemoveTime: (time) => _removeTimeForDay(weekday, time),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
