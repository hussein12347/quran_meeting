import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;

import '../models/enums.dart';
import '../models/participant_info.dart';
import '../peer/peer_link.dart';
import '../util/async_lock.dart';

/// Mutable bookkeeping of one participant inside a room.
final class Member {
  Member({
    required this.id,
    required this.order,
    required this.joinedAt,
    this.displayName,
    this.metadata = const <String, dynamic>{},
  });

  final String id;
  int order;
  final DateTime joinedAt;
  String? displayName;
  Map<String, dynamic> metadata;

  PeerChannel? link;
  int generation = 0;
  ParticipantConnectionState state = ParticipantConnectionState.idle;
  DateTime stateSince = DateTime.now();
  bool everConnected = false;
  bool recovering = false;
  bool removed = false;
  bool pendingWelcome = false;
  int failedAttempts = 0;
  Map<String, MediaStream> streams = <String, MediaStream>{};
  Completer<bool>? connectedWaiter;
  Timer? graceTimer;

  /// Until then, signals to this member also travel over the signaling
  /// server: the direct connection is suspected dead (recovery or a network
  /// change) and in-band messages may silently vanish.
  DateTime outOfBandUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// The link only counts as healthy again once control traffic arrived
  /// after this moment.
  DateTime healthCheckSince = DateTime.fromMillisecondsSinceEpoch(0);

  /// Last time an immediate ICE restart was triggered for this member.
  DateTime lastRestartKick = DateTime.fromMillisecondsSinceEpoch(0);
  MediaStream? remoteStream;
  final AsyncLock sendLock = AsyncLock();

  bool audioEnabled = false;
  bool audioMuted = false;
  bool videoEnabled = false;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'n': displayName,
        'x': metadata,
        'o': order,
        'j': joinedAt.millisecondsSinceEpoch,
        'a': audioEnabled,
        'am': audioMuted,
        'v': videoEnabled,
      };

  ParticipantInfo toInfo({required String hostId, required String selfId}) =>
      ParticipantInfo(
        id: id,
        displayName: displayName,
        metadata: metadata,
        isHost: id == hostId,
        isSelf: id == selfId,
        joinOrder: order,
        joinedAt: joinedAt,
        connectionState:
            id == selfId ? ParticipantConnectionState.connected : state,
        audioEnabled: audioEnabled,
        audioMuted: audioMuted,
        videoEnabled: videoEnabled,
      );
}
