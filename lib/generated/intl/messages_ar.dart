// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a ar locale. All the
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
  String get localeName => 'ar';

  static String m0(count) =>
      "${Intl.plural(count, zero: '0 اجتماعات', one: 'اجتماع واحد', two: 'اجتماعان', few: '${count} اجتماعات', other: '${count} اجتماع')}";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
        "addTime": MessageLookupByLibrary.simpleMessage("إضافة وقت"),
        "appColor": MessageLookupByLibrary.simpleMessage("لون التطبيق"),
        "appearance": MessageLookupByLibrary.simpleMessage("المظهر"),
        "arabic": MessageLookupByLibrary.simpleMessage("العربية"),
        "autoJoiningWhenHostStarts": MessageLookupByLibrary.simpleMessage(
            "سيتم دخولك تلقائياً فور بدء المعلم للاجتماع"),
        "camera": MessageLookupByLibrary.simpleMessage("الكاميرا"),
        "cameraOff": MessageLookupByLibrary.simpleMessage("إيقاف الكاميرا"),
        "cameraOn": MessageLookupByLibrary.simpleMessage("تشغيل الكاميرا"),
        "cameraStartFailed": MessageLookupByLibrary.simpleMessage(
            "تعذّر تشغيل الكاميرا. تأكد من منح الإذن وأنها غير مستخدمة في تطبيق آخر."),
        "chat": MessageLookupByLibrary.simpleMessage("المحادثة"),
        "chooseDaysOfWeek":
            MessageLookupByLibrary.simpleMessage("اختر أيام الأسبوع"),
        "clearLogs": MessageLookupByLibrary.simpleMessage("مسح"),
        "connectingToMeeting":
            MessageLookupByLibrary.simpleMessage("جاري الاتصال بالاجتماع..."),
        "connectionLog": MessageLookupByLibrary.simpleMessage("سجل الاتصال"),
        "copyLogs": MessageLookupByLibrary.simpleMessage("نسخ السجل"),
        "createMeeting": MessageLookupByLibrary.simpleMessage("إنشاء الاجتماع"),
        "createOrFollowQuranMeetings": MessageLookupByLibrary.simpleMessage(
            "أنشئ أو تابع اجتماعات القرآن"),
        "darkMode": MessageLookupByLibrary.simpleMessage("داكن"),
        "date": MessageLookupByLibrary.simpleMessage("التاريخ"),
        "delete": MessageLookupByLibrary.simpleMessage("حذف"),
        "devices": MessageLookupByLibrary.simpleMessage("الأجهزة"),
        "disableNotifications":
            MessageLookupByLibrary.simpleMessage("إيقاف الإشعارات"),
        "edit": MessageLookupByLibrary.simpleMessage("تعديل"),
        "enableNotifications":
            MessageLookupByLibrary.simpleMessage("تفعيل إشعارات الاجتماعات"),
        "endMeeting": MessageLookupByLibrary.simpleMessage("إنهاء للجميع"),
        "english": MessageLookupByLibrary.simpleMessage("English"),
        "enterMeetingCodeOrLink":
            MessageLookupByLibrary.simpleMessage("الصق كود أو رابط الاجتماع"),
        "enterYourName": MessageLookupByLibrary.simpleMessage("أدخل اسمك"),
        "flipCamera": MessageLookupByLibrary.simpleMessage("تبديل الكاميرا"),
        "friday": MessageLookupByLibrary.simpleMessage("الجمعة"),
        "home": MessageLookupByLibrary.simpleMessage("الرئيسية"),
        "hostBadge": MessageLookupByLibrary.simpleMessage("المضيف"),
        "invalidMeetingCode": MessageLookupByLibrary.simpleMessage(
            "كود أو رابط الاجتماع غير صالح"),
        "joinByCode": MessageLookupByLibrary.simpleMessage("انضمام بكود"),
        "joinMeeting": MessageLookupByLibrary.simpleMessage("دخول الاجتماع"),
        "language": MessageLookupByLibrary.simpleMessage("اللغة"),
        "leaveMeeting": MessageLookupByLibrary.simpleMessage("مغادرة"),
        "lightMode": MessageLookupByLibrary.simpleMessage("فاتح"),
        "linkCopied":
            MessageLookupByLibrary.simpleMessage("تم نسخ رابط الاجتماع"),
        "logsCopied":
            MessageLookupByLibrary.simpleMessage("تم نسخ سجل الاتصال"),
        "meetingSavedFromLink": MessageLookupByLibrary.simpleMessage(
            "تم حفظ الاجتماع وتفعيل إشعاراته"),
        "meetingUpdatedFromLink": MessageLookupByLibrary.simpleMessage(
            "تم تحديث موعد الاجتماع وإشعاراته"),
        "meetings": MessageLookupByLibrary.simpleMessage("الاجتماعات"),
        "meetingsCount": m0,
        "micOff": MessageLookupByLibrary.simpleMessage("كتم الميكروفون"),
        "micOn": MessageLookupByLibrary.simpleMessage("تشغيل الميكروفون"),
        "microphone": MessageLookupByLibrary.simpleMessage("الميكروفون"),
        "microphoneStartFailed": MessageLookupByLibrary.simpleMessage(
            "تعذّر تشغيل الميكروفون. تأكد من منح الإذن."),
        "monday": MessageLookupByLibrary.simpleMessage("الاثنين"),
        "nameRequired":
            MessageLookupByLibrary.simpleMessage("يرجى إدخال اسمك قبل الدخول"),
        "noDevicesFound":
            MessageLookupByLibrary.simpleMessage("لم يتم العثور على أجهزة"),
        "noMeetings":
            MessageLookupByLibrary.simpleMessage("لا توجد اجتماعات مجدولة"),
        "noMessagesYet":
            MessageLookupByLibrary.simpleMessage("لا توجد رسائل بعد"),
        "notifications": MessageLookupByLibrary.simpleMessage("الإشعارات"),
        "notificationsDescription": MessageLookupByLibrary.simpleMessage(
            "تلقي تنبيهات عند موعد الاجتماعات المجدولة"),
        "oneTime": MessageLookupByLibrary.simpleMessage("لمرة واحدة"),
        "participants": MessageLookupByLibrary.simpleMessage("المشاركون"),
        "quran": MessageLookupByLibrary.simpleMessage("القرآن"),
        "readyToJoin":
            MessageLookupByLibrary.simpleMessage("هل أنت مستعد للانضمام؟"),
        "reconnectingStatus":
            MessageLookupByLibrary.simpleMessage("جاري إعادة الاتصال..."),
        "recurring": MessageLookupByLibrary.simpleMessage("متكرر"),
        "retry": MessageLookupByLibrary.simpleMessage("إعادة المحاولة"),
        "saturday": MessageLookupByLibrary.simpleMessage("السبت"),
        "screenShare": MessageLookupByLibrary.simpleMessage("مشاركة الشاشة"),
        "selectAtLeastOneDay": MessageLookupByLibrary.simpleMessage(
            "يرجى اختيار يوم واحد على الأقل"),
        "selectAtLeastOneTime": MessageLookupByLibrary.simpleMessage(
            "يرجى إضافة وقت واحد على الأقل لكل يوم محدد"),
        "settings": MessageLookupByLibrary.simpleMessage("الإعدادات"),
        "settingsSubtitle": MessageLookupByLibrary.simpleMessage(
            "تخصيص المظهر واللغة والإشعارات"),
        "shareLink": MessageLookupByLibrary.simpleMessage("مشاركة الرابط"),
        "sharePaused":
            MessageLookupByLibrary.simpleMessage("مشاركة الشاشة متوقفة مؤقتاً"),
        "showAll": MessageLookupByLibrary.simpleMessage("عرض الكل"),
        "speaker": MessageLookupByLibrary.simpleMessage("مكبر الصوت"),
        "stopScreenShare":
            MessageLookupByLibrary.simpleMessage("إيقاف المشاركة"),
        "sunday": MessageLookupByLibrary.simpleMessage("الأحد"),
        "systemDefault":
            MessageLookupByLibrary.simpleMessage("الافتراضي للنظام"),
        "themeMode": MessageLookupByLibrary.simpleMessage("وضع العرض"),
        "thursday": MessageLookupByLibrary.simpleMessage("الخميس"),
        "time": MessageLookupByLibrary.simpleMessage("الوقت"),
        "tuesday": MessageLookupByLibrary.simpleMessage("الثلاثاء"),
        "typeMessage": MessageLookupByLibrary.simpleMessage("اكتب رسالة..."),
        "upcomingMeetings":
            MessageLookupByLibrary.simpleMessage("الاجتماعات القادمة"),
        "waitingForHost": MessageLookupByLibrary.simpleMessage(
            "بانتظار بدء المعلم للاجتماع..."),
        "wednesday": MessageLookupByLibrary.simpleMessage("الأربعاء"),
        "youLabel": MessageLookupByLibrary.simpleMessage("أنت")
      };
}
