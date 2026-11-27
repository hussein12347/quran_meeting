import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

void main() {
  test('presets contain no credentials', () {
    for (final server in PublicStun.all) {
      expect(server.username, isNull);
      expect(server.credential, isNull);
    }
  });

  test('relay fallback only switches when TURN exists', () {
    const stunOnly = PublicStun.config;
    expect(stunOnly.forAttempt(5).transportPolicy, IceTransportPolicy.all);
    final withTurn = stunOnly.withServers(TurnServers.custom(
        urls: const ['turn:t.example:3478'], username: 'u', credential: 'c'));
    expect(withTurn.forAttempt(0).transportPolicy, IceTransportPolicy.all);
    expect(withTurn.forAttempt(2).transportPolicy, IceTransportPolicy.relay);
  });

  test('parseIceServers accepts Metered-style JSON and skips junk', () {
    final servers = parseIceServers([
      {'urls': 'stun:a.example'},
      {
        'urls': ['turn:b.example'],
        'username': 'u',
        'credential': 'c'
      },
      {'nothing': true},
    ]);
    expect(servers, hasLength(2));
  });
}
