import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:quran_meeting/core/utiles/data_base/my_sql_data_base.dart';
import 'package:quran_meeting/core/utiles/deep_link/deep_link_service.dart';
import 'package:quran_meeting/features/home/presentation/views/home.dart';
import 'package:quran_meeting/features/meeting/presentation/views/meeting_view.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/features/schedule/data/repos/schedule_repo_impl.dart';
import 'package:quran_meeting/features/schedule/presentation/manger/cubit/schedule_cubit.dart';
import 'package:quran_meeting/generated/l10n.dart';

import 'core/utiles/helper/show_messages.dart';
import 'core/utiles/notification/local_notification_services.dart';
import 'core/utiles/theme_and_local/app_themes.dart';
import 'core/utiles/theme_and_local/theme_and_local_cubit.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await LocalNotificationServices.init();
  } catch (e) {
    debugPrint('LocalNotificationServices init error: $e');
  }

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final ScheduleCubit _scheduleCubit;

  @override
  void initState() {
    super.initState();
    _scheduleCubit = ScheduleCubit(ScheduleRepoImpl(MySqlDataBase()))
      ..fetchMeetings();
    DeepLinkService.init(onMeetingLink: _handleIncomingMeetingLink);
  }

  Future<void> _handleIncomingMeetingLink(
    ScheduledMeetingItemModel incoming,
  ) async {
    final result = await _scheduleCubit.importMeetingFromLink(incoming);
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
    _scheduleCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<ThemeAndLocalCubit>(
          create: (context) => ThemeAndLocalCubit()..loadPreferences(),
        ),
        BlocProvider<ScheduleCubit>.value(value: _scheduleCubit),
      ],
      child: BlocBuilder<ThemeAndLocalCubit, ThemeAndLocalState>(
        builder: (context, state) => MaterialApp(
          navigatorKey: appNavigatorKey,
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: ShowMessage.messengerKey,
          locale: Locale(state.locale),
          title: 'Quran Meeting',
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          theme:
              AppThemes.lightThemes[state.theme] ??
              AppThemes.lightThemes['blue']!,
          darkTheme:
              AppThemes.darkThemes[state.theme] ??
              AppThemes.darkThemes['blue']!,
          themeMode: state.isDark ? ThemeMode.dark : ThemeMode.light,
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
