import 'dart:convert';
import 'dart:io';

import '../relay_protocol.dart';

/// Receives signals routed to one relay participant.
typedef RelayDeliver = void Function(String from, Map<String, dynamic> data);

final class _Member {
  _Member(this.deliver, this.close);

  final RelayDeliver deliver;
  final void Function() close;
}

/// In-process relay used by the LAN adapter's host: forwards signals between
/// WebSocket clients and the host's own adapter.
final class RelayHub {
  /// Creates a hub allowing [maxPeersPerRoom] participants per room.
  RelayHub({this.maxPeersPerRoom = 64, this.maxMessagesPerSecond = 200});

  /// Participant limit of a room.
  final int maxPeersPerRoom;

  /// Per-socket rate limit.
  final int maxMessagesPerSecond;

  final Map<String, Map<String, _Member>> _rooms =
      <String, Map<String, _Member>>{};

  /// Registers an in-process participant; returns false if the id is taken.
  bool registerLocal(String room, String id, RelayDeliver deliver) {
    final members = _rooms.putIfAbsent(room, () => <String, _Member>{});
    if (members.containsKey(id) || members.length >= maxPeersPerRoom) {
      return false;
    }
    members[id] = _Member(deliver, () {});
    return true;
  }

  /// Removes an in-process participant.
  void unregister(String room, String id) {
    final members = _rooms[room];
    members?.remove(id);
    if (members != null && members.isEmpty) _rooms.remove(room);
  }

  /// Routes a signal from [from] to [to] (or everybody else for `*`).
  void route(String room, String from, String to, Map<String, dynamic> data) {
    final members = _rooms[room];
    if (members == null) return;
    if (to == '*') {
      for (final entry in members.entries) {
        if (entry.key != from) entry.value.deliver(from, data);
      }
    } else {
      members[to]?.deliver(from, data);
    }
  }

  /// Serves one accepted WebSocket until it closes.
  void serve(WebSocket socket) {
    String? room;
    String? id;
    var windowStart = DateTime.now();
    var windowCount = 0;

    void reject(String reason) {
      socket
          .add(jsonEncode(<String, dynamic>{'op': 'error', 'reason': reason}));
      socket.close(WebSocketStatus.policyViolation);
    }

    socket.listen(
      (Object? raw) {
        if (raw is! String || raw.length > relayMaxMessageBytes) {
          socket.close(WebSocketStatus.messageTooBig);
          return;
        }
        final now = DateTime.now();
        if (now.difference(windowStart) > const Duration(seconds: 1)) {
          windowStart = now;
          windowCount = 0;
        }
        if (++windowCount > maxMessagesPerSecond) {
          socket.close(WebSocketStatus.policyViolation);
          return;
        }
        final Object? decoded;
        try {
          decoded = jsonDecode(raw);
        } catch (_) {
          return;
        }
        if (decoded is! Map) return;
        if (room == null) {
          final wantedRoom = decoded['room'];
          final wantedId = decoded['id'];
          if (decoded['op'] != 'join' ||
              wantedRoom is! String ||
              wantedId is! String ||
              wantedRoom.isEmpty ||
              wantedRoom.length > 64 ||
              wantedId.isEmpty ||
              wantedId.length > 64 ||
              wantedId == '*') {
            reject('bad join');
            return;
          }
          final members =
              _rooms.putIfAbsent(wantedRoom, () => <String, _Member>{});
          if (members.containsKey(wantedId) ||
              members.length >= maxPeersPerRoom) {
            if (members.isEmpty) _rooms.remove(wantedRoom);
            reject('id taken or room full');
            return;
          }
          members[wantedId] = _Member(
            (String from, Map<String, dynamic> data) => socket.add(jsonEncode(
                <String, dynamic>{'op': 'signal', 'from': from, 'data': data})),
            () => socket.close(),
          );
          room = wantedRoom;
          id = wantedId;
          socket.add(jsonEncode(<String, dynamic>{'op': 'joined'}));
          return;
        }
        if (decoded['op'] == 'signal') {
          final to = decoded['to'];
          final data = decoded['data'];
          if (to is String && data is Map) {
            route(room!, id!, to, Map<String, dynamic>.from(data));
          }
        }
      },
      onDone: () {
        if (room != null && id != null) unregister(room!, id!);
      },
      onError: (Object _) {
        if (room != null && id != null) unregister(room!, id!);
      },
      cancelOnError: true,
    );
  }

  /// Disconnects every participant.
  void closeAll() {
    for (final members in _rooms.values) {
      for (final member in members.values) {
        member.close();
      }
    }
    _rooms.clear();
  }
}
