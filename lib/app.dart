import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:quran_meeting/core/app_state.dart';
import 'package:quran_meeting/core/helpers/show_message.dart';
import 'package:quran_meeting/core/services/deep_link_service.dart';
import 'package:quran_meeting/core/theme/app_themes.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:quran_meeting/home/home_view.dart';
import 'package:quran_meeting/meeting/views/meeting_view.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';
import 'package:quran_meeting/schedule/schedule_controller.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Root widget. Rebuilds the whole app when [AppState] changes and routes
/// incoming deep links to the meeting screen.
class MeetingApp extends StatefulWidget {
  const MeetingApp({super.key});

  @override
  State<MeetingApp> createState() => _MeetingAppState();
}

class _MeetingAppState extends State<MeetingApp> {
  final ScheduleController _schedule = ScheduleController.instance;

  @override
  void initState() {
    super.initState();
    _schedule.load();
    DeepLinkService.init(onMeetingLink: _handleIncomingMeetingLink);
  }

  Future<void> _handleIncomingMeetingLink(ScheduledMeeting incoming) async {
    final result = await _schedule.importMeetingFromLink(incoming);
    if (result == null) return;

    final navContext = appNavigatorKey.currentContext;
    if (navContext != null && navContext.mounted) {
      final s = S.of(navContext);
      ShowMessage.showToast(
        result.isUpdated ? s.meetingUpdatedFromLink : s.meetingSavedFromLink,
        backgroundColor: Colors.green,
        context: navContext,
      );
    }

    for (var i = 0; i < 20 && appNavigatorKey.currentState == null; i++) {
      await WidgetsBinding.instance.endOfFrame;
    }

    final navigator = appNavigatorKey.currentState;
    if (navigator == null) return;

    navigator.popUntil((route) => route.isFirst);
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => MeetingView(meeting: result.meeting),
      ),
    );
  }

  @override
  void dispose() {
    DeepLinkService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final appState = AppState.instance;
        return MaterialApp(
          navigatorKey: appNavigatorKey,
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: ShowMessage.messengerKey,
          locale: Locale(appState.locale),
          title: 'Quran Meeting',
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          theme:
              AppThemes.lightThemes[appState.theme] ??
              AppThemes.lightThemes['blue']!,
          darkTheme:
              AppThemes.darkThemes[appState.theme] ??
              AppThemes.darkThemes['blue']!,
          themeMode: appState.isDark ? ThemeMode.dark : ThemeMode.light,
          home: const HomeScreen(),
        );
      },
    );
  }
}
