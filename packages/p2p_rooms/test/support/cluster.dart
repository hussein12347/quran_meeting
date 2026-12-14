import 'dart:async';

import 'package:p2p_rooms/p2p_rooms.dart';

import 'memory_peer.dart';
import 'memory_signaling.dart';

/// Records every event of a room and lets tests wait for one.
final class Recorder {
  /// Starts recording [room].
  Recorder(Room room) {
    room.events.listen((RoomEvent event) {
      seen.add(event);
      _changed.add(null);
    });
  }

  /// Events in arrival order.
  final List<RoomEvent> seen = <RoomEvent>[];
  final StreamController<void> _changed = StreamController<void>.broadcast();

  /// Events of type [T] matching [test].
  List<T> all<T extends RoomEvent>([bool Function(T)? test]) => <T>[
        for (final event in seen)
          if (event is T && (test == null || test(event))) event,
      ];

  /// Waits until an event of type [T] matching [test] was seen.
  Future<T> next<T extends RoomEvent>(
    bool Function(T) test, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final found = all<T>(test);
      if (found.isNotEmpty) return found.first;
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) {
        throw TimeoutException(
            'No matching $T; saw ${seen.map((RoomEvent e) => e.runtimeType).toList()}');
      }
      await _changed.stream.first.timeout(
          left < const Duration(milliseconds: 200)
              ? left
              : const Duration(milliseconds: 200),
          onTimeout: () {});
    }
  }
}

/// Polls [condition] until it holds or [timeout] expires.
Future<void> eventually(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
  String what = 'condition',
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Timed out waiting for $what');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// A set of rooms wired through in-memory signaling and in-memory links.
final class Cluster {
  /// Signaling shared by every room.
  final MemorySignalingHub hub = MemorySignalingHub();

  /// Link factory shared by every room.
  final MemoryPeerNetwork net = MemoryPeerNetwork();

  /// Rooms created so far.
  final List<Room> rooms = <Room>[];

  /// Recorders of [rooms], same order.
  final List<Recorder> recorders = <Recorder>[];

  /// Configuration with short timers suitable for tests.
  P2PConfig config({
    DataConfig data = const DataConfig(),
    MediaConfig media = const MediaConfig(),
  }) =>
      P2PConfig(
        signaling: hub.adapter(),
        data: data,
        media: media,
        joinTimeout: const Duration(seconds: 5),
        connectTimeout: const Duration(seconds: 3),
        heartbeatInterval: const Duration(seconds: 1),
        heartbeatTimeout: const Duration(seconds: 3),
        retry: const RetryPolicy(
          maxAttempts: 2,
          initialDelay: Duration(milliseconds: 100),
          maxDelay: Duration(milliseconds: 200),
          iceRestartAttempts: 1,
        ),
      );

  /// Creates a room as host.
  Future<Room> host({
    RoomOptions options = const RoomOptions(),
    DataConfig data = const DataConfig(),
    MediaConfig media = const MediaConfig(),
    ScreenShareBackend? screenShareBackend,
    MediaBackend? mediaBackend,
  }) async {
    final room = await Room.createAsHost(
      config: config(data: data, media: media),
      options: options,
      onDisposed: (Room _) {},
      peerFactory: net.factory,
      screenShareBackend: screenShareBackend,
      mediaBackend: mediaBackend,
    );
    return _track(room);
  }

  /// Joins [host] as a new participant.
  Future<Room> join(
    Room host, {
    String? password,
    String? displayName,
    DataConfig data = const DataConfig(),
    String? token,
    ScreenShareBackend? screenShareBackend,
    MediaBackend? mediaBackend,
    bool audioEnabled = false,
    bool videoEnabled = false,
  }) async {
    final secret = password ?? token ?? host.invitation.token!;
    final room = await Room.joinAsGuest(
      config: config(data: data),
      roomId: host.id,
      hostId: host.hostId,
      secret: secret,
      secretIsPassword: password != null,
      hints: const <String, dynamic>{},
      options: JoinOptions(
          displayName: displayName,
          audioEnabled: audioEnabled,
          videoEnabled: videoEnabled),
      onDisposed: (Room _) {},
      peerFactory: net.factory,
      screenShareBackend: screenShareBackend,
      mediaBackend: mediaBackend,
    );
    return _track(room);
  }

  Room _track(Room room) {
    rooms.add(room);
    recorders.add(Recorder(room));
    return room;
  }

  /// Recorder of [room].
  Recorder of(Room room) => recorders[rooms.indexOf(room)];

  /// Makes [room] vanish: its links fail and its signaling goes silent.
  void crash(Room room) {
    hub.offline.add(room.selfId);
    net.crash(room.selfId);
  }

  /// The (single) link between two participants.
  MemoryPeer link(Room a, Room b) => net.between(a.selfId, b.selfId).first;

  /// Leaves every room that is still open.
  Future<void> dispose() async {
    for (final room in rooms) {
      try {
        await room.leave();
      } catch (_) {}
    }
  }
}
