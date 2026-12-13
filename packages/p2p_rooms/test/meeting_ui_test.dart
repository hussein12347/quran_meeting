import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/meeting_ui.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

import 'support/cluster.dart';

/// Answers the WebRTC plugin calls the meeting screen makes, so it can run
/// without a device: renderers get a texture id, everything else succeeds
/// with no result.
void _stubWebRtc() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('FlutterWebRTC.Method'),
    (call) async => call.method == 'createVideoRenderer'
        ? <String, dynamic>{'textureId': 1}
        : null,
  );
  // Event channels (renderer textures, device changes) just need a listener.
  for (final name in ['FlutterWebRTC/Texture1', 'FlutterWebRTC.Event']) {
    messenger.setMockMethodCallHandler(
      MethodChannel(name),
      (call) async => null,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Cluster cluster;

  setUp(() {
    _stubWebRtc();
    cluster = Cluster();
  });
  tearDown(() => cluster.dispose());

  /// A controller already in the room (as host), without camera or mic.
  Future<MeetingRoomController> connected(WidgetTester tester) async {
    final controller = MeetingRoomController(
      connector: (request) async => MeetingConnection(
        p2p: P2PRooms(),
        room: await cluster.host(
          options: RoomOptions(
            displayName: request.displayName,
            audioEnabled: false,
          ),
        ),
      ),
      expectHost: true,
    );
    await tester.runAsync(() => controller.join(
          displayName: 'Teacher',
          audioEnabled: false,
        ));
    expect(controller.phase, MeetingPhase.connected);
    return controller;
  }

  Future<void> show(WidgetTester tester, Widget view) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    await tester.pumpWidget(MaterialApp(home: view));
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester, MeetingRoomController c) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(c.close);
    await tester.binding.setSurfaceSize(null);
  }

  testWidgets('buttons are icons; titles are English by default',
      (tester) async {
    final controller = await connected(tester);
    await show(tester, MeetingRoomView(controller: controller));

    // No text on the control buttons.
    expect(
      find.descendant(
        of: find.byType(MeetingControlsBar),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
    expect(find.text('Connected'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    for (final title in ['Devices', 'Microphone', 'Speaker', 'Camera']) {
      expect(find.text(title), findsOneWidget);
    }
    Navigator.of(tester.element(find.text('Devices'))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(Tooltip), findsNothing,
        reason: 'no tooltips unless labels are given');
    await finish(tester, controller);
  });

  testWidgets('features turn built-in buttons off', (tester) async {
    final controller = await connected(tester);
    const icons = MeetingIcons();
    await show(
      tester,
      MeetingRoomView(
        controller: controller,
        icons: icons,
        features: const MeetingFeatures(
          screenShare: false,
          chat: false,
          deviceSettings: false,
        ),
      ),
    );
    expect(find.byIcon(Icons.screen_share_rounded), findsNothing);
    expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsNothing);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(find.byIcon(Icons.call_end_rounded), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('custom actions, panels and stage plug in', (tester) async {
    final controller = await connected(tester);
    var pressed = 0;
    final board = ValueNotifier<bool>(false);
    await show(
      tester,
      MeetingRoomView(
        controller: controller,
        listenables: [board],
        controlActions: (_, __) => [
          MeetingAction(
            icon: const Icon(Icons.menu_book_rounded),
            onPressed: () => pressed++,
          ),
        ],
        panels: (_, __) => [
          MeetingPanel(
            id: 'notes',
            icon: const Icon(Icons.note_alt_rounded),
            builder: (_, close) => const Center(child: Icon(Icons.edit_note)),
          ),
        ],
        stageBuilder: (_, __) => board.value
            ? const MeetingStage(
                child: Center(child: Icon(Icons.draw_rounded)),
                immersive: true,
              )
            : null,
      ),
    );

    await tester.tap(find.byIcon(Icons.menu_book_rounded));
    expect(pressed, 1);

    // Wide screen: the panel opens beside the stage.
    await tester.tap(find.byIcon(Icons.note_alt_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.edit_note), findsOneWidget);

    // A custom immersive stage replaces the grid and hides the bars.
    board.value = true;
    await tester.pump();
    expect(find.byIcon(Icons.draw_rounded), findsOneWidget);
    expect(find.byType(MeetingControlsBar), findsNothing);
    expect(find.byType(MeetingVideoStage), findsNothing);

    board.value = false;
    await tester.pump();
    expect(find.byType(MeetingVideoStage), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('texts can be translated', (tester) async {
    final controller = await connected(tester);
    await show(
      tester,
      MeetingRoomView(
        controller: controller,
        texts: const MeetingTexts(participants: 'المشاركون'),
      ),
    );
    await tester.tap(find.byIcon(Icons.people_alt_rounded).last);
    await tester.pump();
    expect(find.text('المشاركون (1)'), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('labels become tooltips when given', (tester) async {
    final controller = await connected(tester);
    await show(
      tester,
      MeetingRoomView(
        controller: controller,
        labels: const MeetingLabels(endForAll: 'End'),
      ),
    );
    expect(find.byTooltip('End'), findsOneWidget);
    await finish(tester, controller);
  });
}
