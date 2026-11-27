import 'package:dartz/dartz.dart';
import 'package:quran_meeting/core/utiles/error/failure.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';

abstract class ScheduleRepo {
  Future<Either<Failure, List<ScheduledMeetingItemModel>>> getMeetings();

  Future<Either<Failure, ScheduledMeetingItemModel>> saveMeeting(
    ScheduledMeetingItemModel meeting,
  );

  Future<Either<Failure, ScheduledMeetingItemModel>> updateMeeting(
    ScheduledMeetingItemModel meeting,
  );

  Future<Either<Failure, ({ScheduledMeetingItemModel meeting, bool isUpdated})>>
      upsertMeetingFromLink(ScheduledMeetingItemModel meeting);

  Future<Either<Failure, void>> deleteMeeting(
    ScheduledMeetingItemModel meeting,
  );
}
