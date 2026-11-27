import 'dart:async';
import 'dart:io' show Platform, Process;

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';

class DeepLinkService {
  DeepLinkService._();

  static final AppLinks _appLinks = AppLinks();
  static StreamSubscription<Uri>? _subscription;

  static Future<void> init({
    required ValueChanged<ScheduledMeetingItemModel> onMeetingLink,
  }) async {
    await _registerWindowsSchemeIfNeeded();

    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        final meeting = ScheduledMeetingItemModel.tryFromShareUri(initialUri);
        if (meeting != null) {
          onMeetingLink(meeting);
        }
      }
    } catch (e) {
      debugPrint('DeepLink getInitialLink error: $e');
    }

    await _subscription?.cancel();
    _subscription = _appLinks.uriLinkStream.listen(
      (uri) {
        final meeting = ScheduledMeetingItemModel.tryFromShareUri(uri);
        if (meeting != null) {
          onMeetingLink(meeting);
        }
      },
      onError: (Object err) {
        debugPrint('DeepLink stream error: $err');
      },
    );
  }

  static Future<void> _registerWindowsSchemeIfNeeded() async {
    if (!Platform.isWindows) return;
    try {
      final exePath = Platform.resolvedExecutable;
      const baseKey = r'HKCU\Software\Classes\quranmeeting';
      await Process.run('reg', [
        'add',
        baseKey,
        '/ve',
        '/d',
        'URL:Quran Meeting Protocol',
        '/f',
      ]);
      await Process.run('reg', [
        'add',
        baseKey,
        '/v',
        'URL Protocol',
        '/d',
        '',
        '/f',
      ]);
      await Process.run('reg', [
        'add',
        '$baseKey\\shell\\open\\command',
        '/ve',
        '/d',
        '"$exePath" "%1"',
        '/f',
      ]);
    } catch (e) {
      debugPrint('Failed to register Windows URL scheme: $e');
    }
  }

  static Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

