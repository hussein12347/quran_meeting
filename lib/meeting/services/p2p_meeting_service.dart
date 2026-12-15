import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:p2p_rooms/meeting_ui.dart';
import 'package:p2p_rooms/p2p_rooms.dart' hide MeetingSession;
import 'package:quran_meeting/core/constants/app_constants.dart';
import 'package:quran_meeting/meeting/services/meeting_ice_config_manager.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';

class P2PMeetingService {
  static const String _envTurnUser = String.fromEnvironment('TURN_USER');
  static const String _envTurnPass = String.fromEnvironment('TURN_PASS');
  static const String _envTurnUrl = String.fromEnvironment('TURN_URL');
  static const String _envTurnProvider = String.fromEnvironment(
    'TURN_PROVIDER',
    defaultValue: kTurnProvider,
  );

  static List<Uri> get defaultNostrRelays => MeetingIceConfigManager.relays;

  static Uint8List deriveNostrSecret(ScheduledMeeting meeting) {
    final digest = sha256.convert(
      utf8.encode(
        'quran_meeting|nostr|${meeting.id}|${meeting.effectivePassword}',
      ),
    );
    return Uint8List.fromList(digest.bytes);
  }

  static IceConfig buildIceConfig() {
    final user = _envTurnUser.trim();
    final pass = _envTurnPass.trim();
    final customUrl = _envTurnUrl.trim();

    if (user.isNotEmpty && pass.isNotEmpty) {
      var ice = IceConfig(
        servers: [...PublicStun.all, PublicStun.googleExtra],
        relayFallbackAfter: 2,
      );
      final turnServers = switch (_envTurnProvider.toLowerCase()) {
        'expressturn' => TurnServers.expressTurn(
          username: user,
          credential: pass,
          host: 'free.expressturn.com',
        ),
        'custom' when customUrl.isNotEmpty => TurnServers.custom(
          urls: [customUrl],
          username: user,
          credential: pass,
        ),
        _ => TurnServers.metered(username: user, credential: pass),
      };
      ice = ice.withServers(turnServers);
      return ice;
    }

    return IceConfig(
      servers: MeetingIceConfigManager.iceServers,
      relayFallbackAfter: 2,
    );
  }

  static bool get hasTurnCredentials =>
      buildIceConfig().hasTurn || kIceCredentialsUrl.trim().isNotEmpty;

  /// Connector for `MeetingRoomController`: creates the room for the
  /// teacher, joins it for students.
  MeetingConnector connectorFor(ScheduledMeeting meeting) =>
      (request) => connect(meeting, request);

  Future<MeetingConnection> connect(
    ScheduledMeeting meeting,
    MeetingJoinRequest request,
  ) async {
    final displayName = request.displayName;
    final audioEnabled = request.audioEnabled;
    final videoEnabled = request.videoEnabled;
    final joinTimeout = request.joinTimeout;
    final logger = request.logger;
    // Lets the host replace this device's stale entry at once when it
    // rejoins after losing its connection.
    final metadata = request.metadata;
    await MeetingIceConfigManager.syncRemoteConfig();

    final p2p = P2PRooms();
    final adapter = NostrSignalingAdapter(
      relays: defaultNostrRelays,
      initialSecret: deriveNostrSecret(meeting),
    );

    final iceProviders = <IceServerProvider>[
      if (kIceCredentialsUrl.trim().isNotEmpty)
        HttpIceServerProvider(Uri.parse(kIceCredentialsUrl.trim())),
    ];

    await p2p.initialize(
      config: P2PConfig(
        signaling: adapter,
        ice: buildIceConfig(),
        iceProviders: iceProviders,
        media: const MediaConfig(
          video: VideoConfig(
            width: 640,
            height: 480,
            frameRate: 20,
            maxBitrateKbps: 450,
          ),
        ),
        retry: const RetryPolicy(
          maxAttempts: 12,
          initialDelay: Duration(milliseconds: 500),
          maxDelay: Duration(seconds: 4),
          iceRestartAttempts: 4,
        ),
        connectTimeout: const Duration(seconds: 10),
        joinTimeout: joinTimeout,
        // The teacher is the host. If the teacher's connection is lost,
        // students rejoin and wait for the teacher instead of promoting one
        // of themselves, which would split the class.
        hostMigration: false,
        logger: logger,
      ),
    );

    try {
      final room = meeting.isHost
          ? await p2p.createRoom(
              options: RoomOptions(
                roomId: meeting.id,
                password: meeting.effectivePassword,
                maxParticipants: 12,
                audioEnabled: audioEnabled,
                videoEnabled: videoEnabled,
                displayName: displayName,
                metadata: metadata,
                requireApproval: false,
                screenShare: const ScreenShareSettings(
                  policy: ScreenSharePolicy.anyone,
                  maxConcurrent: 4,
                ),
              ),
            )
          : await p2p.joinRoom(
              roomId: meeting.id,
              password: meeting.effectivePassword,
              options: JoinOptions(
                displayName: displayName,
                audioEnabled: audioEnabled,
                videoEnabled: videoEnabled,
                metadata: metadata,
              ),
            );
      return MeetingConnection(p2p: p2p, room: room);
    } catch (_) {
      await p2p.dispose();
      rethrow;
    }
  }
}
