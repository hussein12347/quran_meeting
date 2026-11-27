import 'dart:async';
import 'dart:convert';
import 'dart:io';

const int maxMessageBytes = 128 * 1024;
const int maxPeersPerRoom = 64;
const int maxRoomsPerServer = 10000;
const int maxMessagesPerSecond = 200;

final Map<String, Map<String, WebSocket>> rooms = <String, Map<String, WebSocket>>{};

Future<void> main(List<String> arguments) async {
  var port = 8080;
  var host = '0.0.0.0';
  for (var i = 0; i < arguments.length; i++) {
    if (arguments[i] == '--port' && i + 1 < arguments.length) {
      port = int.parse(arguments[++i]);
    } else if (arguments[i] == '--host' && i + 1 < arguments.length) {
      host = arguments[++i];
    } else if (arguments[i] == '--help') {
      stdout.writeln('Usage: dart run bin/p2p_rooms_signaling.dart [--host 0.0.0.0] [--port 8080]');
      return;
    }
  }
  final server = await HttpServer.bind(host, port);
  stdout.writeln('p2p_rooms signaling relay listening on ws://$host:$port/');
  await for (final request in server) {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response
        ..statusCode = HttpStatus.ok
        ..write('p2p_rooms signaling relay\n');
      await request.response.close();
      continue;
    }
    try {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.pingInterval = const Duration(seconds: 20);
      serve(socket);
    } catch (_) {
      continue;
    }
  }
}

void serve(WebSocket socket) {
  String? room;
  String? id;
  var windowStart = DateTime.now();
  var windowCount = 0;

  void unregister() {
    final members = room == null ? null : rooms[room];
    if (members == null || id == null) return;
    if (identical(members[id], socket)) members.remove(id);
    if (members.isEmpty) rooms.remove(room);
  }

  void reject(String reason) {
    socket.add(jsonEncode(<String, dynamic>{'op': 'error', 'reason': reason}));
    socket.close(WebSocketStatus.policyViolation);
  }

  socket.listen(
    (Object? raw) {
      if (raw is! String || raw.length > maxMessageBytes) {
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
        if (!rooms.containsKey(wantedRoom) && rooms.length >= maxRoomsPerServer) {
          reject('server full');
          return;
        }
        final members = rooms.putIfAbsent(wantedRoom, () => <String, WebSocket>{});
        if (members.containsKey(wantedId) || members.length >= maxPeersPerRoom) {
          if (members.isEmpty) rooms.remove(wantedRoom);
          reject('id taken or room full');
          return;
        }
        members[wantedId] = socket;
        room = wantedRoom;
        id = wantedId;
        socket.add(jsonEncode(<String, dynamic>{'op': 'joined'}));
        return;
      }
      if (decoded['op'] != 'signal') return;
      final to = decoded['to'];
      final data = decoded['data'];
      if (to is! String || data is! Map) return;
      final members = rooms[room];
      if (members == null) return;
      final message = jsonEncode(<String, dynamic>{'op': 'signal', 'from': id, 'data': data});
      if (to == '*') {
        for (final entry in members.entries) {
          if (entry.key != id) entry.value.add(message);
        }
      } else {
        members[to]?.add(message);
      }
    },
    onDone: unregister,
    onError: (Object _) => unregister(),
    cancelOnError: true,
  );
}
