part of 'schedule_cubit.dart';

@immutable
sealed class ScheduleState {}

final class ScheduleInitial extends ScheduleState {}

final class ScheduleLoading extends ScheduleState {}

final class ScheduleLoaded extends ScheduleState {
  ScheduleLoaded(this.meetings);

  final List<ScheduledMeetingItemModel> meetings;
}

final class ScheduleFailure extends ScheduleState {
  ScheduleFailure(this.errMessage);

  final String errMessage;
}
