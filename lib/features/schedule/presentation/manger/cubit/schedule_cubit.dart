import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:quran_meeting/features/schedule/data/models/schedule_meeting_model.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/features/schedule/data/repos/schedule_repo.dart';

part 'schedule_state.dart';

class ScheduleCubit extends Cubit<ScheduleState> {
  ScheduleCubit(this._scheduleRepo) : super(ScheduleInitial());

  final ScheduleRepo _scheduleRepo;
  final List<ScheduledMeetingItemModel> _meetings = [];

  List<ScheduledMeetingItemModel> get meetings => List.unmodifiable(_meetings);

  Future<void> fetchMeetings() async {
    emit(ScheduleLoading());
    final result = await _scheduleRepo.getMeetings();
    result.fold((failure) => emit(ScheduleFailure(failure.errMessage)), (
      loadedMeetings,
    ) {
      _meetings
        ..clear()
        ..addAll(loadedMeetings);
      emit(ScheduleLoaded(meetings));
    });
  }

  Future<void> createMeeting({
    required String title,
    required ScheduleMeetingModel schedule,
  }) async {
    emit(ScheduleLoading());
    final newMeeting = ScheduledMeetingItemModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title,
      schedule: schedule,
      roomPassword: ScheduledMeetingItemModel.generateRoomPassword(),
      isHost: true,
      createdAt: DateTime.now(),
    );

    final result = await _scheduleRepo.saveMeeting(newMeeting);
    result.fold((failure) => emit(ScheduleFailure(failure.errMessage)), (
      savedMeeting,
    ) {
      _meetings.insert(0, savedMeeting);
      emit(ScheduleLoaded(meetings));
    });
  }

  Future<void> updateMeeting(ScheduledMeetingItemModel meeting) async {
    emit(ScheduleLoading());
    final result = await _scheduleRepo.updateMeeting(meeting);
    result.fold((failure) => emit(ScheduleFailure(failure.errMessage)), (
      updatedMeeting,
    ) {
      final index = _meetings.indexWhere((m) => m.id == updatedMeeting.id);
      if (index != -1) {
        _meetings[index] = updatedMeeting;
      }
      emit(ScheduleLoaded(meetings));
    });
  }

  Future<void> toggleMeetingNotifications(
    ScheduledMeetingItemModel meeting,
  ) async {
    await updateMeeting(
      meeting.copyWith(notificationsEnabled: !meeting.notificationsEnabled),
    );
  }

  Future<({ScheduledMeetingItemModel meeting, bool isUpdated})?>
      importMeetingFromLink(ScheduledMeetingItemModel incoming) async {
    final result = await _scheduleRepo.upsertMeetingFromLink(incoming);
    return result.fold(
      (failure) {
        emit(ScheduleFailure(failure.errMessage));
        return null;
      },
      (res) {
        final index = _meetings.indexWhere((m) => m.id == res.meeting.id);
        if (index != -1) {
          _meetings[index] = res.meeting;
        } else {
          _meetings.insert(0, res.meeting);
        }
        emit(ScheduleLoaded(meetings));
        return res;
      },
    );
  }

  Future<void> deleteMeeting(ScheduledMeetingItemModel meeting) async {
    emit(ScheduleLoading());
    final result = await _scheduleRepo.deleteMeeting(meeting);
    result.fold((failure) => emit(ScheduleFailure(failure.errMessage)), (_) {
      _meetings.removeWhere((m) => m.id == meeting.id);
      emit(ScheduleLoaded(meetings));
    });
  }
}
