import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:quran_meeting/meeting/views/widgets/camera_grid.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_join_lobby.dart';
import 'package:quran_meeting/meeting/views/widgets/participant_video_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Golden coverage for the meeting tile states.
///
/// A decoded video frame cannot exist in a headless test, so the video surface
/// is a labelled rectangle supplied through [ParticipantTileView.videoSurface].
/// Everything else is the real widget: the avatar placeholder, the name pill,
/// the host star, the microphone badge and the borders. What is being compared
/// is the decision "video or avatar", which is exactly what the reported bugs
/// get wrong.
Future<void> _loadFonts() async {
  final cacheDir = File(Platform.resolvedExecutable).parent.parent.parent;
  final flutterFontsDir = Directory(
    '${cacheDir.path}${Platform.pathSeparator}artifacts'
    '${Platform.pathSeparator}material_fonts',
  );

  final loader = FontLoader('Roboto');
  final candidatePairs = <List<String>>[
    <String>[
      '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
      '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
    ],
    <String>[
      'C:\\Windows\\Fonts\\arial.ttf',
      'C:\\Windows\\Fonts\\arialbd.ttf',
    ],
    <String>[
      '${flutterFontsDir.path}${Platform.pathSeparator}roboto-regular.ttf',
      '${flutterFontsDir.path}${Platform.pathSeparator}roboto-bold.ttf',
    ],
  ];
  for (final pair in candidatePairs) {
    if (pair.every((String p) => File(p).existsSync())) {
      for (final String path in pair) {
        final bytes = File(path).readAsBytesSync();
        loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
      break;
    }
  }

  // Material glyphs (the host star) come from the SDK, not from a package.
  final icons = FontLoader('MaterialIcons');
  final iconCandidates = <String>[
    '${flutterFontsDir.path}${Platform.pathSeparator}materialicons-regular.otf',
    '${Platform.environment['HOME']}'
        '/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  for (final iconPath in iconCandidates) {
    if (File(iconPath).existsSync()) {
      final bytes = File(iconPath).readAsBytesSync();
      icons.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
      await icons.load();
      break;
    }
  }
}

Widget _app(Widget child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.teal,
        fontFamily: 'Roboto',
      ),
      home: Scaffold(
        backgroundColor: const Color(0xFF0E1014),
        body: child,
      ),
    );

ParticipantInfo _participant({
  required String id,
  String? name,
  bool self = false,
  bool host = false,
  bool video = false,
  bool audio = true,
  bool muted = false,
}) =>
    ParticipantInfo(
      id: id,
      displayName: name,
      isHost: host,
      isSelf: self,
      joinOrder: 0,
      joinedAt: DateTime(2026, 12, 13, 20),
      connectionState: ParticipantConnectionState.connected,
      audioEnabled: audio,
      audioMuted: muted,
      videoEnabled: video,
    );

Widget _surface(String label, Color color) => Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(color: Colors.white70, fontSize: 13),
      ),
    );

/// A tile with the given state, sized like the desktop grid cell.
Widget _tile(
  ParticipantInfo participant, {
  required bool showVideo,
  String? surfaceLabel,
  bool compact = false,
}) {
  final Widget child = ParticipantTileView(
    participant: participant,
    showVideo: showVideo,
    videoSurface: showVideo
        ? _surface(surfaceLabel ?? 'camera frame', const Color(0xFF243447))
        : null,
    compact: compact,
  );
  return SizedBox(
    width: compact ? 150 : 380,
    height: compact ? 108 : 236,
    child: child,
  );
}

/// A tile that fills its grid cell, the way the real grid uses it.
Widget _cell(ParticipantInfo participant,
    {required bool showVideo, String? surfaceLabel}) {
  return ParticipantTileView(
    participant: participant,
    showVideo: showVideo,
    videoSurface: showVideo
        ? _surface(surfaceLabel ?? 'camera frame', const Color(0xFF243447))
        : null,
  );
}

final class _TolerantGoldenComparator extends LocalFileComparator {
  _TolerantGoldenComparator(super.testFile, {required this.precisionTolerance});

  final double precisionTolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= precisionTolerance) {
      return true;
    }
    if (!result.passed) {
      final error = await generateFailureOutput(result, golden, basedir);
      throw FlutterError(error);
    }
    return result.passed;
  }
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    if (!Platform.isLinux && goldenFileComparator is LocalFileComparator) {
      final current = goldenFileComparator as LocalFileComparator;
      goldenFileComparator = _TolerantGoldenComparator(
        Uri.parse('${current.basedir}meeting_states_golden_test.dart'),
        precisionTolerance: 0.01,
      );
    }
  });

  // The lobby reads the last display name from preferences.
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('golden: own tile with the camera on', (WidgetTester tester) async {
    await tester.pumpWidget(_app(
      Center(
        child: _tile(
          _participant(id: 'self-1', name: 'Hussein', self: true, video: true),
          showVideo: true,
          surfaceLabel: 'own camera frame',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(ParticipantTileView),
        matchesGoldenFile('goldens/tile_self_camera_on.png'));
  });

  testWidgets('golden: own tile after the camera was turned off',
      (WidgetTester tester) async {
    // The bug case: the camera is off, so the tile must show the avatar
    // placeholder and not a frozen frame.
    await tester.pumpWidget(_app(
      Center(
        child: _tile(
          _participant(id: 'self-1', name: 'Hussein', self: true, video: false),
          showVideo: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(ParticipantTileView),
        matchesGoldenFile('goldens/tile_self_camera_off.png'));
  });

  testWidgets('golden: a peer who never turned the camera on',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(
      Center(
        child: _tile(
          _participant(id: 'peer-aaa111', name: 'Abdullah'),
          showVideo: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(ParticipantTileView),
        matchesGoldenFile('goldens/tile_peer_no_video.png'));
  });

  testWidgets('golden: a muted peer with the camera on',
      (WidgetTester tester) async {
    await tester.pumpWidget(_app(
      Center(
        child: _tile(
          _participant(
              id: 'peer-bbb222', name: 'Youssef', video: true, muted: true),
          showVideo: true,
          surfaceLabel: 'peer camera frame',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(ParticipantTileView),
        matchesGoldenFile('goldens/tile_peer_muted_video_on.png'));
  });

  testWidgets('golden: three participants with mixed media',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tiles = <Widget>[
      _cell(
        _participant(
            id: 'self-1', name: 'Hussein', self: true, host: true, video: true),
        showVideo: true,
        surfaceLabel: 'host camera',
      ),
      _cell(
        _participant(id: 'peer-aaa111', name: 'Abdullah', video: false),
        showVideo: false,
      ),
      _cell(
        _participant(
            id: 'peer-bbb222', name: 'Youssef', video: true, muted: true),
        showVideo: true,
        surfaceLabel: 'peer camera',
      ),
    ];

    await tester.pumpWidget(_app(
      // The real grid widget: cells grow to fill the stage.
      CameraGrid(children: tiles),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(CameraGrid),
        matchesGoldenFile('goldens/grid_three_mixed_media.png'));
  });

  testWidgets('golden: a share on the stage with a three camera rail',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final rail = <Widget>[
      _tile(
        _participant(id: 'self-1', name: 'Hussein', self: true, video: true),
        showVideo: true,
        compact: true,
        surfaceLabel: 'host camera',
      ),
      _tile(
        _participant(id: 'peer-aaa111', name: 'Abdullah', video: true),
        showVideo: true,
        compact: true,
        surfaceLabel: 'peer camera',
      ),
      _tile(
        _participant(id: 'peer-bbb222', name: 'Youssef', video: false),
        showVideo: false,
        compact: true,
      ),
    ];

    await tester.pumpWidget(_app(
      Column(
        children: <Widget>[
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.teal, width: 1.5),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _surface('Abdullah is sharing the screen',
                        const Color(0xFF1B2430)),
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'Abdullah',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            height: 120,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              children: <Widget>[
                for (final Widget tile in rail)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: tile,
                  ),
              ],
            ),
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Column).first,
        matchesGoldenFile('goldens/stage_share_with_three_cameras.png'));
  });

  testWidgets('golden: a rail tile at the real 150 px width keeps the name',
      (WidgetTester tester) async {
    // The rail cell is 150 x 108 in the desktop layout, which is where the name
    // used to be clipped to two characters.
    await tester.pumpWidget(_app(
      Center(
        child: _tile(
          _participant(
              id: 'peer-aaa111', name: 'Abdullah', video: true, muted: true),
          showVideo: true,
          compact: true,
          surfaceLabel: 'camera',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(ParticipantTileView),
        matchesGoldenFile('goldens/rail_tile_full_name.png'));
  });

  testWidgets('golden: the join lobby', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app(
      MeetingJoinLobby(
        meetingTitle: 'Quran circle',
        onJoin: ({
          required String displayName,
          required bool audioEnabled,
          required bool videoEnabled,
        }) {},
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MeetingJoinLobby),
        matchesGoldenFile('goldens/lobby_join.png'));
  });
}
