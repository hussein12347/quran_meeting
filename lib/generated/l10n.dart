// GENERATED CODE - DO NOT MODIFY BY HAND
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'intl/messages_all.dart';

// **************************************************************************
// Generator: Flutter Intl IDE plugin
// Made by Localizely
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, lines_longer_than_80_chars
// ignore_for_file: join_return_with_assignment, prefer_final_in_for_each
// ignore_for_file: avoid_redundant_argument_values, avoid_escaping_inner_quotes

class S {
  S();

  static S? _current;

  static S get current {
    assert(_current != null,
        'No instance of S was loaded. Try to initialize the S delegate before accessing S.current.');
    return _current!;
  }

  static const AppLocalizationDelegate delegate = AppLocalizationDelegate();

  static Future<S> load(Locale locale) {
    final name = (locale.countryCode?.isEmpty ?? false)
        ? locale.languageCode
        : locale.toString();
    final localeName = Intl.canonicalizedLocale(name);
    return initializeMessages(localeName).then((_) {
      Intl.defaultLocale = localeName;
      final instance = S();
      S._current = instance;

      return instance;
    });
  }

  static S of(BuildContext context) {
    final instance = S.maybeOf(context);
    assert(instance != null,
        'No instance of S present in the widget tree. Did you add S.delegate in localizationsDelegates?');
    return instance!;
  }

  static S? maybeOf(BuildContext context) {
    return Localizations.of<S>(context, S);
  }

  /// `Home`
  String get home {
    return Intl.message(
      'Home',
      name: 'home',
      desc: '',
      args: [],
    );
  }

  /// `Quran`
  String get quran {
    return Intl.message(
      'Quran',
      name: 'quran',
      desc: '',
      args: [],
    );
  }

  /// `One-time`
  String get oneTime {
    return Intl.message(
      'One-time',
      name: 'oneTime',
      desc: '',
      args: [],
    );
  }

  /// `Recurring`
  String get recurring {
    return Intl.message(
      'Recurring',
      name: 'recurring',
      desc: '',
      args: [],
    );
  }

  /// `Date`
  String get date {
    return Intl.message(
      'Date',
      name: 'date',
      desc: '',
      args: [],
    );
  }

  /// `Time`
  String get time {
    return Intl.message(
      'Time',
      name: 'time',
      desc: '',
      args: [],
    );
  }

  /// `Create Meeting`
  String get createMeeting {
    return Intl.message(
      'Create Meeting',
      name: 'createMeeting',
      desc: '',
      args: [],
    );
  }

  /// `Choose Days of Week`
  String get chooseDaysOfWeek {
    return Intl.message(
      'Choose Days of Week',
      name: 'chooseDaysOfWeek',
      desc: '',
      args: [],
    );
  }

  /// `Add Time`
  String get addTime {
    return Intl.message(
      'Add Time',
      name: 'addTime',
      desc: '',
      args: [],
    );
  }

  /// `Sunday`
  String get sunday {
    return Intl.message(
      'Sunday',
      name: 'sunday',
      desc: '',
      args: [],
    );
  }

  /// `Monday`
  String get monday {
    return Intl.message(
      'Monday',
      name: 'monday',
      desc: '',
      args: [],
    );
  }

  /// `Tuesday`
  String get tuesday {
    return Intl.message(
      'Tuesday',
      name: 'tuesday',
      desc: '',
      args: [],
    );
  }

  /// `Wednesday`
  String get wednesday {
    return Intl.message(
      'Wednesday',
      name: 'wednesday',
      desc: '',
      args: [],
    );
  }

  /// `Thursday`
  String get thursday {
    return Intl.message(
      'Thursday',
      name: 'thursday',
      desc: '',
      args: [],
    );
  }

  /// `Friday`
  String get friday {
    return Intl.message(
      'Friday',
      name: 'friday',
      desc: '',
      args: [],
    );
  }

  /// `Saturday`
  String get saturday {
    return Intl.message(
      'Saturday',
      name: 'saturday',
      desc: '',
      args: [],
    );
  }

  /// `Please select at least one day`
  String get selectAtLeastOneDay {
    return Intl.message(
      'Please select at least one day',
      name: 'selectAtLeastOneDay',
      desc: '',
      args: [],
    );
  }

  /// `Please add at least one time for each selected day`
  String get selectAtLeastOneTime {
    return Intl.message(
      'Please add at least one time for each selected day',
      name: 'selectAtLeastOneTime',
      desc: '',
      args: [],
    );
  }

  /// `No scheduled meetings`
  String get noMeetings {
    return Intl.message(
      'No scheduled meetings',
      name: 'noMeetings',
      desc: '',
      args: [],
    );
  }

  /// `Meetings`
  String get meetings {
    return Intl.message(
      'Meetings',
      name: 'meetings',
      desc: '',
      args: [],
    );
  }

  /// `Create or follow Quran meetings`
  String get createOrFollowQuranMeetings {
    return Intl.message(
      'Create or follow Quran meetings',
      name: 'createOrFollowQuranMeetings',
      desc: '',
      args: [],
    );
  }

  /// `Upcoming Meetings`
  String get upcomingMeetings {
    return Intl.message(
      'Upcoming Meetings',
      name: 'upcomingMeetings',
      desc: '',
      args: [],
    );
  }

  /// `{count, plural, =0{0 meetings} =1{1 meeting} other{{count} meetings}}`
  String meetingsCount(num count) {
    return Intl.plural(
      count,
      zero: '0 meetings',
      one: '1 meeting',
      other: '$count meetings',
      name: 'meetingsCount',
      desc: '',
      args: [count],
    );
  }

  /// `Settings`
  String get settings {
    return Intl.message(
      'Settings',
      name: 'settings',
      desc: '',
      args: [],
    );
  }

  /// `Customize appearance, language, and notifications`
  String get settingsSubtitle {
    return Intl.message(
      'Customize appearance, language, and notifications',
      name: 'settingsSubtitle',
      desc: '',
      args: [],
    );
  }

  /// `Appearance`
  String get appearance {
    return Intl.message(
      'Appearance',
      name: 'appearance',
      desc: '',
      args: [],
    );
  }

  /// `Theme Mode`
  String get themeMode {
    return Intl.message(
      'Theme Mode',
      name: 'themeMode',
      desc: '',
      args: [],
    );
  }

  /// `Light`
  String get lightMode {
    return Intl.message(
      'Light',
      name: 'lightMode',
      desc: '',
      args: [],
    );
  }

  /// `Dark`
  String get darkMode {
    return Intl.message(
      'Dark',
      name: 'darkMode',
      desc: '',
      args: [],
    );
  }

  /// `App Color`
  String get appColor {
    return Intl.message(
      'App Color',
      name: 'appColor',
      desc: '',
      args: [],
    );
  }

  /// `Language`
  String get language {
    return Intl.message(
      'Language',
      name: 'language',
      desc: '',
      args: [],
    );
  }

  /// `العربية`
  String get arabic {
    return Intl.message(
      'العربية',
      name: 'arabic',
      desc: '',
      args: [],
    );
  }

  /// `English`
  String get english {
    return Intl.message(
      'English',
      name: 'english',
      desc: '',
      args: [],
    );
  }

  /// `Notifications`
  String get notifications {
    return Intl.message(
      'Notifications',
      name: 'notifications',
      desc: '',
      args: [],
    );
  }

  /// `Enable meeting notifications`
  String get enableNotifications {
    return Intl.message(
      'Enable meeting notifications',
      name: 'enableNotifications',
      desc: '',
      args: [],
    );
  }

  /// `Disable notifications`
  String get disableNotifications {
    return Intl.message(
      'Disable notifications',
      name: 'disableNotifications',
      desc: '',
      args: [],
    );
  }

  /// `Edit`
  String get edit {
    return Intl.message(
      'Edit',
      name: 'edit',
      desc: '',
      args: [],
    );
  }

  /// `Delete`
  String get delete {
    return Intl.message(
      'Delete',
      name: 'delete',
      desc: '',
      args: [],
    );
  }

  /// `Share Link`
  String get shareLink {
    return Intl.message(
      'Share Link',
      name: 'shareLink',
      desc: '',
      args: [],
    );
  }

  /// `Join Meeting`
  String get joinMeeting {
    return Intl.message(
      'Join Meeting',
      name: 'joinMeeting',
      desc: '',
      args: [],
    );
  }

  /// `Meeting link copied`
  String get linkCopied {
    return Intl.message(
      'Meeting link copied',
      name: 'linkCopied',
      desc: '',
      args: [],
    );
  }

  /// `Meeting saved and notifications enabled`
  String get meetingSavedFromLink {
    return Intl.message(
      'Meeting saved and notifications enabled',
      name: 'meetingSavedFromLink',
      desc: '',
      args: [],
    );
  }

  /// `Meeting schedule and notifications updated`
  String get meetingUpdatedFromLink {
    return Intl.message(
      'Meeting schedule and notifications updated',
      name: 'meetingUpdatedFromLink',
      desc: '',
      args: [],
    );
  }

  /// `Connecting to meeting...`
  String get connectingToMeeting {
    return Intl.message(
      'Connecting to meeting...',
      name: 'connectingToMeeting',
      desc: '',
      args: [],
    );
  }

  /// `Waiting for host to start the meeting...`
  String get waitingForHost {
    return Intl.message(
      'Waiting for host to start the meeting...',
      name: 'waitingForHost',
      desc: '',
      args: [],
    );
  }

  /// `Retry`
  String get retry {
    return Intl.message(
      'Retry',
      name: 'retry',
      desc: '',
      args: [],
    );
  }

  /// `Host`
  String get hostBadge {
    return Intl.message(
      'Host',
      name: 'hostBadge',
      desc: '',
      args: [],
    );
  }

  /// `You`
  String get youLabel {
    return Intl.message(
      'You',
      name: 'youLabel',
      desc: '',
      args: [],
    );
  }

  /// `Unmute mic`
  String get micOn {
    return Intl.message(
      'Unmute mic',
      name: 'micOn',
      desc: '',
      args: [],
    );
  }

  /// `Mute mic`
  String get micOff {
    return Intl.message(
      'Mute mic',
      name: 'micOff',
      desc: '',
      args: [],
    );
  }

  /// `Turn on camera`
  String get cameraOn {
    return Intl.message(
      'Turn on camera',
      name: 'cameraOn',
      desc: '',
      args: [],
    );
  }

  /// `Turn off camera`
  String get cameraOff {
    return Intl.message(
      'Turn off camera',
      name: 'cameraOff',
      desc: '',
      args: [],
    );
  }

  /// `Flip camera`
  String get flipCamera {
    return Intl.message(
      'Flip camera',
      name: 'flipCamera',
      desc: '',
      args: [],
    );
  }

  /// `Share screen`
  String get screenShare {
    return Intl.message(
      'Share screen',
      name: 'screenShare',
      desc: '',
      args: [],
    );
  }

  /// `Stop sharing`
  String get stopScreenShare {
    return Intl.message(
      'Stop sharing',
      name: 'stopScreenShare',
      desc: '',
      args: [],
    );
  }

  /// `Chat`
  String get chat {
    return Intl.message(
      'Chat',
      name: 'chat',
      desc: '',
      args: [],
    );
  }

  /// `Participants`
  String get participants {
    return Intl.message(
      'Participants',
      name: 'participants',
      desc: '',
      args: [],
    );
  }

  /// `Leave`
  String get leaveMeeting {
    return Intl.message(
      'Leave',
      name: 'leaveMeeting',
      desc: '',
      args: [],
    );
  }

  /// `End for all`
  String get endMeeting {
    return Intl.message(
      'End for all',
      name: 'endMeeting',
      desc: '',
      args: [],
    );
  }

  /// `Type a message...`
  String get typeMessage {
    return Intl.message(
      'Type a message...',
      name: 'typeMessage',
      desc: '',
      args: [],
    );
  }

  /// `No messages yet`
  String get noMessagesYet {
    return Intl.message(
      'No messages yet',
      name: 'noMessagesYet',
      desc: '',
      args: [],
    );
  }

  /// `Enter your name`
  String get enterYourName {
    return Intl.message(
      'Enter your name',
      name: 'enterYourName',
      desc: '',
      args: [],
    );
  }

  /// `Please enter your name before joining`
  String get nameRequired {
    return Intl.message(
      'Please enter your name before joining',
      name: 'nameRequired',
      desc: '',
      args: [],
    );
  }

  /// `Ready to join?`
  String get readyToJoin {
    return Intl.message(
      'Ready to join?',
      name: 'readyToJoin',
      desc: '',
      args: [],
    );
  }

  /// `Join by Code`
  String get joinByCode {
    return Intl.message(
      'Join by Code',
      name: 'joinByCode',
      desc: '',
      args: [],
    );
  }

  /// `Paste meeting code or link`
  String get enterMeetingCodeOrLink {
    return Intl.message(
      'Paste meeting code or link',
      name: 'enterMeetingCodeOrLink',
      desc: '',
      args: [],
    );
  }

  /// `Invalid meeting code or link`
  String get invalidMeetingCode {
    return Intl.message(
      'Invalid meeting code or link',
      name: 'invalidMeetingCode',
      desc: '',
      args: [],
    );
  }

  /// `Devices`
  String get devices {
    return Intl.message(
      'Devices',
      name: 'devices',
      desc: '',
      args: [],
    );
  }

  /// `Microphone`
  String get microphone {
    return Intl.message(
      'Microphone',
      name: 'microphone',
      desc: '',
      args: [],
    );
  }

  /// `Speaker`
  String get speaker {
    return Intl.message(
      'Speaker',
      name: 'speaker',
      desc: '',
      args: [],
    );
  }

  /// `Camera`
  String get camera {
    return Intl.message(
      'Camera',
      name: 'camera',
      desc: '',
      args: [],
    );
  }

  /// `No devices found`
  String get noDevicesFound {
    return Intl.message(
      'No devices found',
      name: 'noDevicesFound',
      desc: '',
      args: [],
    );
  }

  /// `System default`
  String get systemDefault {
    return Intl.message(
      'System default',
      name: 'systemDefault',
      desc: '',
      args: [],
    );
  }

  /// `Screen share paused`
  String get sharePaused {
    return Intl.message(
      'Screen share paused',
      name: 'sharePaused',
      desc: '',
      args: [],
    );
  }

  /// `Show all`
  String get showAll {
    return Intl.message(
      'Show all',
      name: 'showAll',
      desc: '',
      args: [],
    );
  }

  /// `You will join automatically once the host starts`
  String get autoJoiningWhenHostStarts {
    return Intl.message(
      'You will join automatically once the host starts',
      name: 'autoJoiningWhenHostStarts',
      desc: '',
      args: [],
    );
  }

  /// `Couldn't start the camera. Check the permission and that no other app is using it.`
  String get cameraStartFailed {
    return Intl.message(
      'Couldn\'t start the camera. Check the permission and that no other app is using it.',
      name: 'cameraStartFailed',
      desc: '',
      args: [],
    );
  }

  /// `Couldn't start the microphone. Check the permission.`
  String get microphoneStartFailed {
    return Intl.message(
      'Couldn\'t start the microphone. Check the permission.',
      name: 'microphoneStartFailed',
      desc: '',
      args: [],
    );
  }

  /// `Reconnecting...`
  String get reconnectingStatus {
    return Intl.message(
      'Reconnecting...',
      name: 'reconnectingStatus',
      desc: '',
      args: [],
    );
  }

  /// `Connection Log`
  String get connectionLog {
    return Intl.message(
      'Connection Log',
      name: 'connectionLog',
      desc: '',
      args: [],
    );
  }

  /// `Copy Log`
  String get copyLogs {
    return Intl.message(
      'Copy Log',
      name: 'copyLogs',
      desc: '',
      args: [],
    );
  }

  /// `Clear`
  String get clearLogs {
    return Intl.message(
      'Clear',
      name: 'clearLogs',
      desc: '',
      args: [],
    );
  }

  /// `Connection log copied`
  String get logsCopied {
    return Intl.message(
      'Connection log copied',
      name: 'logsCopied',
      desc: '',
      args: [],
    );
  }

  /// `Receive alerts for scheduled meetings`
  String get notificationsDescription {
    return Intl.message(
      'Receive alerts for scheduled meetings',
      name: 'notificationsDescription',
      desc: '',
      args: [],
    );
  }
}

class AppLocalizationDelegate extends LocalizationsDelegate<S> {
  const AppLocalizationDelegate();

  List<Locale> get supportedLocales {
    return const <Locale>[
      Locale.fromSubtags(languageCode: 'en'),
      Locale.fromSubtags(languageCode: 'ar'),
    ];
  }

  @override
  bool isSupported(Locale locale) => _isSupported(locale);
  @override
  Future<S> load(Locale locale) => S.load(locale);
  @override
  bool shouldReload(AppLocalizationDelegate old) => false;

  bool _isSupported(Locale locale) {
    for (var supportedLocale in supportedLocales) {
      if (supportedLocale.languageCode == locale.languageCode) {
        return true;
      }
    }
    return false;
  }
}
