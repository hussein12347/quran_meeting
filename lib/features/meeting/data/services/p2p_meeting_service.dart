import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:quran_meeting/core/utiles/const/const.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';

class P2PMeetingService {
  static const String _envTurnUser = String.fromEnvironment('TURN_USER');
  static const String _envTurnPass = String.fromEnvironment('TURN_PASS');
  static const String _envTurnUrl = String.fromEnvironment('TURN_URL');
  static const String _envTurnProvider = String.fromEnvironment(
    'TURN_PROVIDER',
    defaultValue: kTurnProvider,
  );

  static final List<Uri> defaultNostrRelays = [
    Uri.parse('wss://quran-maglis.recitequrankarem.workers.dev'),
    Uri.parse('wss://relay.damus.io'),
    Uri.parse('wss://relay.primal.net'),
    Uri.parse('wss://relay.snort.social'),
    Uri.parse('wss://nos.lol'),
    Uri.parse('wss://relay.nostr.band'),
  ];

  static Uint8List deriveNostrSecret(ScheduledMeetingItemModel meeting) {
    final digest = sha256.convert(
      utf8.encode(
        'quran_meeting|nostr|${meeting.id}|${meeting.effectivePassword}',
      ),
    );
    return Uint8List.fromList(digest.bytes);
  }

  static String get _resolvedTurnUser => _envTurnUser.trim().isNotEmpty
      ? _envTurnUser.trim()
      : kTurnUsername.trim();

  static String get _resolvedTurnPass => _envTurnPass.trim().isNotEmpty
      ? _envTurnPass.trim()
      : kTurnCredential.trim();

  static String get _resolvedTurnUrl => _envTurnUrl.trim().isNotEmpty
      ? _envTurnUrl.trim()
      : kTurnCustomUrl.trim();

  static IceConfig buildIceConfig() {
    var ice = IceConfig(servers: [...PublicStun.all, PublicStun.googleExtra]);
    final user = _resolvedTurnUser;
    final pass = _resolvedTurnPass;

    if (user.isNotEmpty && pass.isNotEmpty) {
      final turnServers = switch (_envTurnProvider.toLowerCase()) {
        'expressturn' => TurnServers.expressTurn(
          username: user,
          credential: pass,
        ),
        'custom' when _resolvedTurnUrl.isNotEmpty => TurnServers.custom(
          urls: [_resolvedTurnUrl],
          username: user,
          credential: pass,
        ),
        _ => TurnServers.metered(username: user, credential: pass),
      };
      ice = ice.withServers(turnServers);
    }

    if (kFallbackTurnUsername.isNotEmpty &&
        kFallbackTurnCredential.isNotEmpty) {
      ice = ice.withServers(
        TurnServers.expressTurn(
          username: kFallbackTurnUsername,
          credential: kFallbackTurnCredential,
        ),
      );
    }

    return ice;
  }

  static bool get hasTurnCredentials =>
      (_resolvedTurnUser.isNotEmpty && _resolvedTurnPass.isNotEmpty) ||
      kIceCredentialsUrl.trim().isNotEmpty;

  Future<({P2PRooms p2p, Room room})> connect({
    required ScheduledMeetingItemModel meeting,
    required String displayName,
    bool audioEnabled = true,
    bool videoEnabled = false,
    Duration? joinTimeout,
    P2PLogger? logger,
  }) async {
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
        retry: const RetryPolicy(
          maxAttempts: 12,
          initialDelay: Duration(seconds: 1),
          maxDelay: Duration(seconds: 15),
          iceRestartAttempts: 4,
        ),
        joinTimeout: joinTimeout ?? const Duration(seconds: 45),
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
              ),
            );
      return (p2p: p2p, room: room);
    } catch (_) {
      await p2p.dispose();
      rethrow;
    }
  }
}
