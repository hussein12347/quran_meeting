import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class LocalNotificationServices {
  // ✅ Singleton setup

  static final LocalNotificationServices _instance =
      LocalNotificationServices._internal();

  factory LocalNotificationServices() => _instance;

  LocalNotificationServices._internal();

  static final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static String? _timeZone;

  static StreamController<NotificationResponse> streamController =
      StreamController();

  @pragma('vm:entry-point')
  static Future<void> onTap(NotificationResponse notificationResponse) async {
    debugPrint(
      "🔔 Notification tapped with payload: ${notificationResponse.payload}",
    );

    if (notificationResponse.id != null) {
      // await  LocalNotificationServices.cancelNotification(id: notificationResponse.id!);
    }

    streamController.add(notificationResponse);
  }

  static Future<void> init() async {
    tz.initializeTimeZones();

    try {
      final tzInfo = await FlutterTimezone.getLocalTimezone();
      _timeZone = tzInfo.identifier;
      tz.setLocalLocation(tz.getLocation(_timeZone!));
    } catch (e) {
      debugPrint('Timezone fallback to UTC: $e');
      _timeZone = 'UTC';
      tz.setLocalLocation(tz.UTC);
    }

    final settings = InitializationSettings(
      android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: const DarwinInitializationSettings(),
      windows: const WindowsInitializationSettings(
        appName: 'Quran Meeting',
        appUserModelId: 'com.quranmeeting.app',
        guid: 'd49b0314-ee7a-4626-bf79-97cdb8a991bb',
      ),
    );

    await flutterLocalNotificationsPlugin.initialize(
      settings: settings,

      onDidReceiveNotificationResponse: onTap,

      onDidReceiveBackgroundNotificationResponse: onTap,
    );

    // FirebaseMessaging.onMessage.listen((RemoteMessage message) {

    //   print('🔔 Foreground message: ${message.notification?.title} - ${message.notification?.body}');

    //

    //   // ممكن تحوله لإشعار محلي

    //   LocalNotificationServices.showBasicNotification(

    //     title: message.notification?.title ?? '',

    //     body: message.notification?.body ?? '',

    //   );

    // });

    //

    // FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {

    //   print('🔔 User tapped notification: ${message.data}');

    // });

    if (Platform.isAndroid) {
      final granted = await flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();

      if (granted == true) {
        debugPrint('✅ تم منح إذن الإشعارات');
      }
    }
  }

  static Future<bool> isNotificationScheduled(int id) async {
    final List<PendingNotificationRequest> pendingNotifications =
        await flutterLocalNotificationsPlugin.pendingNotificationRequests();

    return pendingNotifications.any((notification) => notification.id == id);
  }

  static Future<void> showBasicNotification({
    String title = "title",

    String body = "body",

    int id = 0,

    String? payload,

    String? soundPath,
  }) async {
    final notificationDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        //soundPathشيل منه assets/

        'id_0',

        'basic notification',

        sound: (soundPath != null)
            ? RawResourceAndroidNotificationSound(soundPath.split('.').first)
            : null,

        importance: Importance.max,

        priority: Priority.high,

        visibility: NotificationVisibility.public,

        autoCancel: false, // ما يختفيش لو الشاشة اتقفلت
      ),

      iOS: const DarwinNotificationDetails(),
      windows: const WindowsNotificationDetails(),
    );

    await flutterLocalNotificationsPlugin.show(
      id: id,

      title: title,

      body: body,

      notificationDetails: notificationDetails,

      payload: payload,
    );
  }

  static Future<void> showRepeatedNotification({
    String title = "title",

    String body = "body",

    int id = 1,

    String? payload,

    String? soundPath,

    RepeatInterval interval = RepeatInterval.everyMinute,
  }) async {
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestExactAlarmsPermission();

    final notificationDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        'id_1',

        'repeated notification',

        //soundPathشيل منه assets/
        sound: (soundPath != null)
            ? RawResourceAndroidNotificationSound(soundPath.split('.').first)
            : null,

        importance: Importance.max,

        priority: Priority.high,

        visibility: NotificationVisibility.public,

        autoCancel: false, // ما يختفيش لو الشاشة اتقفلت
      ),

      iOS: DarwinNotificationDetails(),
    );

    await flutterLocalNotificationsPlugin.periodicallyShow(
      id: id,

      title: title,

      body: body,

      repeatInterval: interval,

      notificationDetails: notificationDetails,

      payload: payload,

      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  static Future<void> showScheduledNotification({
    required bool isDaily,
    DateTimeComponents? matchDateTimeComponents,
    int id = 2,
    String title = "title",
    String body = "body",
    int hour = 12,
    int minute = 0,
    int? day,
    int? month,
    int? year,
    int? weekday,
    String? soundPath,
    String? payload,
  }) async {
    final tzInfo = await FlutterTimezone.getLocalTimezone();

    final location = tz.getLocation(_timeZone ?? tzInfo.identifier);

    final now = tz.TZDateTime.now(location);

    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestExactAlarmsPermission();

    final notificationDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        'id_2',

        'scheduled notification',

        //soundPathشيل منه assets/
        sound: (soundPath != null)
            ? RawResourceAndroidNotificationSound(soundPath.split('.').first)
            : null,

        importance: Importance.max,

        priority: Priority.high,

        playSound: true,

        visibility: NotificationVisibility.public,

        autoCancel: false, // ما يختفيش لو الشاشة اتقفلت
      ),

      iOS: const DarwinNotificationDetails(),
      windows: const WindowsNotificationDetails(),
    );

    final scheduleTime = weekday != null
        ? await _nextInstanceOfWeekdayTime(hour, minute, weekday)
        : await _nextInstanceOfTime(
            hour,
            minute,
            day ?? now.day,
            month ?? now.month,
            year ?? now.year,
          );

    // 🟢 احسب المدة الباقية

    final nowTime = tz.TZDateTime.now(
      tz.getLocation(_timeZone ?? tzInfo.identifier),
    );

    final remaining = scheduleTime.difference(nowTime);

    // 🟢 اعمل log للمدة الباقية

    debugPrint(
      "⏱️ المدة الباقية قبل إشعار ID $id: "
      "${remaining.inHours} ساعة و ${remaining.inMinutes % 60} دقيقة و ${remaining.inSeconds % 60} ثانية",
    );

    await flutterLocalNotificationsPlugin.zonedSchedule(
      id: id,

      title: title,

      body: body,

      scheduledDate: scheduleTime,

      notificationDetails: notificationDetails,

      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,

      matchDateTimeComponents:
          matchDateTimeComponents ?? (isDaily ? DateTimeComponents.time : null),

      payload: payload,
    );
  }

  static Future<void> cancelNotification({required int id}) async {
    await flutterLocalNotificationsPlugin.cancel(id: id);
  }

  static Future<void> cancelAllNotification() async {
    await flutterLocalNotificationsPlugin.cancelAll();
  }

  static Future<void> startScreenShareForegroundService({
    String title = 'Quran Meeting',
    String body = 'Screen sharing is active',
  }) async {
    if (!Platform.isAndroid) return;
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.startForegroundService(
          id: 999,
          title: title,
          body: body,
          notificationDetails: const AndroidNotificationDetails(
            'screen_share_channel',
            'Screen Share',
            importance: Importance.low,
            priority: Priority.low,
          ),
          foregroundServiceTypes: {
            AndroidServiceForegroundType.foregroundServiceTypeMediaProjection,
          },
        );
  }

  static Future<void> stopScreenShareForegroundService() async {
    if (!Platform.isAndroid) return;
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.stopForegroundService();
  }

  static Future<tz.TZDateTime> _nextInstanceOfTime(
    int hour,
    int minute,

    int day,
    int month,
    int year,
  ) async {
    final tzInfo = await FlutterTimezone.getLocalTimezone();

    final location = tz.getLocation(_timeZone ?? tzInfo.identifier);

    final now = tz.TZDateTime.now(location);

    var scheduledDate = tz.TZDateTime(location, year, month, day, hour, minute);

    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(Duration(days: 1));
    }

    return scheduledDate;
  }

  static Future<tz.TZDateTime> _nextInstanceOfWeekdayTime(
    int hour,
    int minute,
    int weekday,
  ) async {
    final tzInfo = await FlutterTimezone.getLocalTimezone();
    final location = tz.getLocation(_timeZone ?? tzInfo.identifier);
    final now = tz.TZDateTime.now(location);

    var scheduledDate = tz.TZDateTime(
      location,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );

    while (scheduledDate.weekday != weekday || scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }

    return scheduledDate;
  }
}
