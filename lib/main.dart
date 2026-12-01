import 'package:flutter/material.dart';

import 'core/app_state.dart';
import 'core/services/notification_service.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await NotificationService.init();
  } catch (e) {
    debugPrint('NotificationService init error: $e');
  }

  await AppState.instance.load();

  runApp(const MeetingApp());
}
