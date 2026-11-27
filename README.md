# quran_meeting

تطبيق اجتماعات قرآني مبني بـ Flutter ويعمل على Windows.

## التشغيل على Windows

المتطلبات: Flutter (مع دعم Windows desktop) و Visual Studio مع workloads الخاصة بـ C++ desktop و Windows 10 SDK.

```powershell
flutter pub get
flutter run -d windows
```

أو بناء نسخة مستقلة:

```powershell
flutter build windows --debug
.\build\windows\x64\runner\Debug\quran_meeting.exe
```

## ملاحظات

- تم تعطيل `firebase_core` / `firebase_messaging` و `permission_handler` مؤقتاً لأنها غير مستخدمة حالياً وتُسبب مشاكل في بناء Windows (Firebase لا يدعم Windows، و `permission_handler_windows` يحتاج NuGet أثناء البناء). يمكن إعادة تفعيلها عند استهداف Android/iOS.
- للتحقق من سلامة الكود: `flutter analyze`.
