import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_tarteel/quran_tarteel.dart'
    show MatchingStrictness;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/core/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final app = AppState.instance;
  late SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  /// Opens the app with only [saved] on the device.
  Future<void> openWith(Map<String, Object> saved) async {
    await prefs.clear();
    for (final MapEntry(:key, :value) in saved.entries) {
      await switch (value) {
        final bool v => prefs.setBool(key, v),
        final int v => prefs.setInt(key, v),
        final double v => prefs.setDouble(key, v),
        final String v => prefs.setString(key, v),
        _ => prefs.setStringList(key, (value as List).cast<String>()),
      };
    }
    await app.load();
  }

  test('everything the reader sets is there at the next opening', () async {
    await openWith({});
    app
      ..setLanguage(AppLanguage.fr)
      ..setTheme(AppTheme.sepia)
      ..setMode(AppMode.tajweed)
      ..setTajweedConfig(
        AppState.defaultTajweedConfig.copyWith(checkMadd: true),
      )
      ..toggleBlurMode();
    await app.setMatchingStrictness(MatchingStrictness.strict);
    await app.saveMushafPage(300);
    await app.saveLastPosition(18, 40);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final saved = {for (final key in prefs.getKeys()) key: prefs.get(key)!};

    await openWith({});
    expect((app.lastSurah, app.lastAyah), (1, 1));

    await openWith(saved);
    expect(app.lang, AppLanguage.fr);
    expect(app.theme, AppTheme.sepia);
    expect(app.currentMode, AppMode.tajweed);
    expect(app.tajweedConfig.checkMadd, isTrue);
    expect(app.tajweedConfig.checkTashkeel, isFalse);
    expect(app.isBlurMode, isTrue);
    expect(app.matchingStrictness, MatchingStrictness.strict);
    expect(app.currentMushafPage.value, 300);
    expect((app.lastSurah, app.lastAyah), (18, 40));
  });

  testWidgets('the theme follows the device until one is chosen', (
    tester,
  ) async {
    final device = tester.platformDispatcher;
    addTearDown(device.clearPlatformBrightnessTestValue);
    void becomes(Brightness brightness) {
      device.platformBrightnessTestValue = brightness;
      app.onDeviceBrightnessChanged();
    }

    device.platformBrightnessTestValue = Brightness.dark;
    await openWith({});
    expect([app.theme, app.followsDeviceTheme.value], [AppTheme.black, true]);
    becomes(Brightness.light);
    expect(app.theme, AppTheme.white);

    app.setTheme(AppTheme.sepia);
    await tester.pump();
    becomes(Brightness.dark);
    expect([app.theme, app.followsDeviceTheme.value], [AppTheme.sepia, false]);
    expect(prefs.getString('theme'), 'sepia');

    app.followDeviceTheme();
    await tester.pump();
    expect([app.theme, app.followsDeviceTheme.value], [AppTheme.black, true]);
    expect(prefs.containsKey('theme'), isFalse);

    await openWith({'theme': 'white'});
    expect([app.theme, app.followsDeviceTheme.value], [AppTheme.white, false]);
  });

  group('tajweed', () {
    test('is off for a new reader, and for one who never set it', () async {
      await openWith({'theme': 'black', 'last_mushaf_page': 20});
      expect(app.currentMode, AppMode.wordChecker);
      expect(app.tajweedConfig, AppState.defaultTajweedConfig);
      expect(app.tajweedConfig.isAnyCheckEnabled, isFalse);
    });

    test('stays as readers of version 1.2 left it', () async {
      // Rules were chosen; the mode was on already and so was never saved.
      await openWith({
        'tajweed_has_custom_config': true,
        'tajweed_check_tashkeel': true,
        'tajweed_check_ghunnah': true,
      });
      expect(app.currentMode, AppMode.tajweed);
      expect(app.tajweedConfig.checkGhunnah, isTrue);

      // Turned off and on again, with the rule it came with.
      await openWith({'app_mode': 'tajweed'});
      expect(app.currentMode, AppMode.tajweed);
      expect(
        app.tajweedConfig,
        AppState.defaultTajweedConfig.copyWith(checkTashkeel: true),
      );

      // Turned off, with rules kept for later.
      await openWith({
        'app_mode': 'wordChecker',
        'tajweed_check_madd': true,
      });
      expect(app.currentMode, AppMode.wordChecker);
      expect(app.tajweedConfig.checkMadd, isTrue);
    });
  });
}
