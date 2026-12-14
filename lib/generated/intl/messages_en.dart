// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a en locale. All the
// messages from the main program should be duplicated here with the same
// function name.

// Ignore issues from commonly used lints in this file.
// ignore_for_file:unnecessary_brace_in_string_interps, unnecessary_new
// ignore_for_file:prefer_single_quotes,comment_references, directives_ordering
// ignore_for_file:annotate_overrides,prefer_generic_function_type_aliases
// ignore_for_file:unused_import, file_names, avoid_escaping_inner_quotes
// ignore_for_file:unnecessary_string_interpolations, unnecessary_string_escapes

import 'package:intl/intl.dart';
import 'package:intl/message_lookup_by_library.dart';

final messages = new MessageLookup();

typedef String MessageIfAbsent(String messageStr, List<dynamic> args);

class MessageLookup extends MessageLookupByLibrary {
  String get localeName => 'en';

  static String m0(count) =>
      "${Intl.plural(count, zero: '0 meetings', one: '1 meeting', other: '${count} meetings')}";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
        "addTime": MessageLookupByLibrary.simpleMessage("Add Time"),
        "appColor": MessageLookupByLibrary.simpleMessage("App Color"),
        "appearance": MessageLookupByLibrary.simpleMessage("Appearance"),
        "arabic": MessageLookupByLibrary.simpleMessage("العربية"),
        "autoJoiningWhenHostStarts": MessageLookupByLibrary.simpleMessage(
            "You will join automatically once the host starts"),
        "camera": MessageLookupByLibrary.simpleMessage("Camera"),
        "cameraOff": MessageLookupByLibrary.simpleMessage("Turn off camera"),
        "cameraOn": MessageLookupByLibrary.simpleMessage("Turn on camera"),
        "cameraStartFailed": MessageLookupByLibrary.simpleMessage(
            "Couldn\'t start the camera. Check the permission and that no other app is using it."),
        "chat": MessageLookupByLibrary.simpleMessage("Chat"),
        "chooseDaysOfWeek":
            MessageLookupByLibrary.simpleMessage("Choose Days of Week"),
        "clearLogs": MessageLookupByLibrary.simpleMessage("Clear"),
        "connectingToMeeting":
            MessageLookupByLibrary.simpleMessage("Connecting to meeting..."),
        "connectionLog": MessageLookupByLibrary.simpleMessage("Connection Log"),
        "copyLogs": MessageLookupByLibrary.simpleMessage("Copy Log"),
        "createMeeting": MessageLookupByLibrary.simpleMessage("Create Meeting"),
        "createOrFollowQuranMeetings": MessageLookupByLibrary.simpleMessage(
            "Create or follow Quran meetings"),
        "darkMode": MessageLookupByLibrary.simpleMessage("Dark"),
        "date": MessageLookupByLibrary.simpleMessage("Date"),
        "delete": MessageLookupByLibrary.simpleMessage("Delete"),
        "devices": MessageLookupByLibrary.simpleMessage("Devices"),
        "disableNotifications":
            MessageLookupByLibrary.simpleMessage("Disable notifications"),
        "edit": MessageLookupByLibrary.simpleMessage("Edit"),
        "enableNotifications": MessageLookupByLibrary.simpleMessage(
            "Enable meeting notifications"),
        "endMeeting": MessageLookupByLibrary.simpleMessage("End for all"),
        "english": MessageLookupByLibrary.simpleMessage("English"),
        "enterMeetingCodeOrLink":
            MessageLookupByLibrary.simpleMessage("Paste meeting code or link"),
        "enterYourName":
            MessageLookupByLibrary.simpleMessage("Enter your name"),
        "flipCamera": MessageLookupByLibrary.simpleMessage("Flip camera"),
        "friday": MessageLookupByLibrary.simpleMessage("Friday"),
        "home": MessageLookupByLibrary.simpleMessage("Home"),
        "hostBadge": MessageLookupByLibrary.simpleMessage("Host"),
        "invalidMeetingCode": MessageLookupByLibrary.simpleMessage(
            "Invalid meeting code or link"),
        "joinByCode": MessageLookupByLibrary.simpleMessage("Join by Code"),
        "joinMeeting": MessageLookupByLibrary.simpleMessage("Join Meeting"),
        "language": MessageLookupByLibrary.simpleMessage("Language"),
        "leaveMeeting": MessageLookupByLibrary.simpleMessage("Leave"),
        "lightMode": MessageLookupByLibrary.simpleMessage("Light"),
        "linkCopied":
            MessageLookupByLibrary.simpleMessage("Meeting link copied"),
        "logsCopied":
            MessageLookupByLibrary.simpleMessage("Connection log copied"),
        "meetingSavedFromLink": MessageLookupByLibrary.simpleMessage(
            "Meeting saved and notifications enabled"),
        "meetingUpdatedFromLink": MessageLookupByLibrary.simpleMessage(
            "Meeting schedule and notifications updated"),
        "meetings": MessageLookupByLibrary.simpleMessage("Meetings"),
        "meetingsCount": m0,
        "micOff": MessageLookupByLibrary.simpleMessage("Mute mic"),
        "micOn": MessageLookupByLibrary.simpleMessage("Unmute mic"),
        "microphone": MessageLookupByLibrary.simpleMessage("Microphone"),
        "microphoneStartFailed": MessageLookupByLibrary.simpleMessage(
            "Couldn\'t start the microphone. Check the permission."),
        "monday": MessageLookupByLibrary.simpleMessage("Monday"),
        "nameRequired": MessageLookupByLibrary.simpleMessage(
            "Please enter your name before joining"),
        "noDevicesFound":
            MessageLookupByLibrary.simpleMessage("No devices found"),
        "noMeetings":
            MessageLookupByLibrary.simpleMessage("No scheduled meetings"),
        "noMessagesYet":
            MessageLookupByLibrary.simpleMessage("No messages yet"),
        "notifications": MessageLookupByLibrary.simpleMessage("Notifications"),
        "notificationsDescription": MessageLookupByLibrary.simpleMessage(
            "Receive alerts for scheduled meetings"),
        "oneTime": MessageLookupByLibrary.simpleMessage("One-time"),
        "participants": MessageLookupByLibrary.simpleMessage("Participants"),
        "quran": MessageLookupByLibrary.simpleMessage("Quran"),
        "readyToJoin": MessageLookupByLibrary.simpleMessage("Ready to join?"),
        "reconnectingStatus":
            MessageLookupByLibrary.simpleMessage("Reconnecting..."),
        "recurring": MessageLookupByLibrary.simpleMessage("Recurring"),
        "retry": MessageLookupByLibrary.simpleMessage("Retry"),
        "saturday": MessageLookupByLibrary.simpleMessage("Saturday"),
        "screenShare": MessageLookupByLibrary.simpleMessage("Share screen"),
        "selectAtLeastOneDay": MessageLookupByLibrary.simpleMessage(
            "Please select at least one day"),
        "selectAtLeastOneTime": MessageLookupByLibrary.simpleMessage(
            "Please add at least one time for each selected day"),
        "settings": MessageLookupByLibrary.simpleMessage("Settings"),
        "settingsSubtitle": MessageLookupByLibrary.simpleMessage(
            "Customize appearance, language, and notifications"),
        "shareLink": MessageLookupByLibrary.simpleMessage("Share Link"),
        "sharePaused":
            MessageLookupByLibrary.simpleMessage("Screen share paused"),
        "showAll": MessageLookupByLibrary.simpleMessage("Show all"),
        "speaker": MessageLookupByLibrary.simpleMessage("Speaker"),
        "stopScreenShare": MessageLookupByLibrary.simpleMessage("Stop sharing"),
        "sunday": MessageLookupByLibrary.simpleMessage("Sunday"),
        "systemDefault": MessageLookupByLibrary.simpleMessage("System default"),
        "themeMode": MessageLookupByLibrary.simpleMessage("Theme Mode"),
        "thursday": MessageLookupByLibrary.simpleMessage("Thursday"),
        "time": MessageLookupByLibrary.simpleMessage("Time"),
        "tuesday": MessageLookupByLibrary.simpleMessage("Tuesday"),
        "typeMessage":
            MessageLookupByLibrary.simpleMessage("Type a message..."),
        "upcomingMeetings":
            MessageLookupByLibrary.simpleMessage("Upcoming Meetings"),
        "waitingForHost": MessageLookupByLibrary.simpleMessage(
            "Waiting for host to start the meeting..."),
        "wednesday": MessageLookupByLibrary.simpleMessage("Wednesday"),
        "youLabel": MessageLookupByLibrary.simpleMessage("You")
      };
}
