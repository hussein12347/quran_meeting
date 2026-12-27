import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show StatsReport;
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/network/maglis_speaking.dart';

import 'fakes.dart';
import 'maglis_simulator.dart';

/// Who is speaking, and whom the large picture is for.

/// One look and a little more, until its answers are here.
const look = 450;

FakeConnection connectionOf(Phone phone, Phone to) =>
    phone.connections.firstWhere((c) => c.other?.phone == to && !c.closed);

StatsReport voice(Object? level, {String type = 'inbound-rtp'}) =>
    StatsReport(type, type, 0, {'kind': 'audio', 'audioLevel': level});

/// How loud [phone] hears [from], and its own microphone, from now on.
void hear(Phone phone, Phone from, double level, {double own = 0}) =>
    connectionOf(phone, from).stats = [
      voice(level),
      voice(own, type: 'media-source'),
      // Neither is a voice that we hear.
      StatsReport('v', 'inbound-rtp', 0, {'kind': 'video', 'audioLevel': 1.0}),
      StatsReport('r', 'remote-inbound-rtp', 0, {
        'kind': 'audio',
        'audioLevel': 1.0,
      }),
    ];

int questionsOf(Phone phone) =>
    phone.connections.fold(0, (sum, c) => sum + c.statsAsked);

void main() {
  setUpAll(setUpSimulator);

  group('how loud a voice is', () {
    StatsReport totals(Object energy, Object seconds) => StatsReport(
      'v',
      'inbound-rtp',
      0,
      {
        'mediaType': 'audio',
        'totalAudioEnergy': energy,
        'totalSamplesDuration': seconds,
      },
    );

    test('is read as a number or a text', () {
      final meter = MaglisVoiceMeter();
      expect(meter.read(voice(0.25)), 0.25);
      expect(meter.read(voice('0.25')), 0.25);
      expect(meter.read(voice(1)), 1);
      expect(meter.read(voice(null)), isNull);
      expect(meter.read(voice('loud')), isNull);
      expect(
        meter.read(StatsReport('v', 'inbound-rtp', 0, {'audioLevel': 0.5})),
        0.5,
        reason: 'only voices have one',
      );
      expect(
        meter.read(
          StatsReport('v', 'inbound-rtp', 0, {
            'mediaType': 'video',
            'audioLevel': 0.5,
          }),
        ),
        isNull,
      );
    });

    test('comes from the energy where it is missing', () {
      final meter = MaglisVoiceMeter();
      expect(meter.read(totals(1.0, 10.0)), isNull, reason: 'since when?');
      expect(meter.read(totals(1.02, 10.5)), closeTo(0.2, 0.001));
      expect(meter.read(totals('1.02', '11')), 0);
      expect(meter.read(totals(1.02, 11.0)), 0, reason: 'nothing came');
      expect(meter.read(totals(9.0, 60.0)), isNull, reason: 'long ago');
      expect(meter.read(totals(0.0, 0.1)), isNull, reason: 'began anew');
    });
  });

  group('who is speaking', () {
    test('gets a ring until they have stopped, not between two words', () {
      simulate((room) {
        final [a, b] = room.join(2);
        hear(a, b, 0.015);
        room.settle(5 * look);
        expect(a.maglis.speakers.value, isEmpty, reason: 'only the room');
        hear(a, b, 0.2);
        room.settle(look);
        expect(a.maglis.speakers.value, {'b'});
        hear(a, b, 0.015);
        room.settle(10 * look);
        expect(a.maglis.speakers.value, {'b'}, reason: 'softer, but on');
        hear(a, b, 0);
        room.settle(2 * look);
        expect(a.maglis.speakers.value, {'b'}, reason: 'a pause');
        room.settle(look);
        expect(a.maglis.speakers.value, isEmpty);
        hear(a, b, 0.015);
        room.settle(5 * look);
        expect(a.maglis.speakers.value, isEmpty);
      });
    });

    test('includes ourselves, but the large picture is of the others', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        hear(a, b, 0, own: 0.3);
        hear(a, c, 0, own: 0.3);
        room.settle(10 * look);
        expect(a.maglis.speakers.value, {'a'});
        expect(a.maglis.mainSpeakerId.value, isNull);
        hear(a, c, 0.3, own: 0.3);
        room.settle(5 * look);
        expect(a.maglis.speakers.value, {'a', 'c'});
        expect(a.maglis.mainSpeakerId.value, 'c');
      });
    });

    test('is nobody who is muted, whatever is measured', () {
      simulate((room) {
        final [a, b] = room.join(2);
        hear(a, b, 0.3, own: 0.3);
        room.settle(5 * look);
        expect(a.maglis.speakers.value, {'a', 'b'});
        a.maglis.setMicMuted(true);
        expect(a.maglis.speakers.value, {'b'}, reason: 'at once');
        b.maglis.setMicMuted(true);
        room.settle();
        expect(a.maglis.speakers.value, isEmpty);
        room.settle(10 * look);
        expect(a.maglis.speakers.value, isEmpty);
        expect(a.maglis.mainSpeakerId.value, 'b', reason: 'still the last');
        b.maglis.setMicMuted(false);
        room.settle(2 * look);
        expect(a.maglis.speakers.value, {'b'});
      });
    });

    test('is told only when it changes', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        var rings = 0, mains = 0, session = 0;
        a.maglis.speakers.addListener(() => rings++);
        a.maglis.mainSpeakerId.addListener(() => mains++);
        a.maglis.sessionListenable.addListener(() => session++);
        hear(a, b, 0.3);
        hear(a, c, 0);
        room.settle(20 * look);
        expect([rings, mains, session], [1, 1, 0]);
        hear(a, b, 0);
        room.settle(20 * look);
        expect([rings, mains, session], [2, 1, 0]);
      });
    });
  });

  group('the large picture', () {
    test('does not jump at a cough', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        hear(a, b, 0.3);
        hear(a, c, 0);
        room.settle(4 * look);
        expect(a.maglis.mainSpeakerId.value, 'b');
        hear(a, b, 0);
        room.settle(5 * look);
        hear(a, c, 0.9);
        room.settle(look);
        hear(a, c, 0);
        room.settle(10 * look);
        expect(a.maglis.mainSpeakerId.value, 'b');
        hear(a, c, 0.3);
        room.settle(4 * look);
        expect(a.maglis.mainSpeakerId.value, 'c');
      });
    });

    test('stays with the one who is still speaking', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        hear(a, b, 0.1);
        hear(a, c, 0);
        room.settle(5 * look);
        hear(a, c, 0.9);
        room.settle(20 * look);
        expect(a.maglis.speakers.value, {'b', 'c'});
        expect(a.maglis.mainSpeakerId.value, 'b');
        hear(a, b, 0);
        room.settle(4 * look);
        expect(a.maglis.mainSpeakerId.value, 'c');
      });
    });

    test('lets go of who leaves', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        hear(a, b, 0.3);
        hear(a, c, 0);
        room.settle(5 * look);
        expect(a.maglis.mainSpeakerId.value, 'b');
        unawaited(b.net.dispose());
        room.phones.remove('b');
        room.settle();
        expect(a.maglis.speakers.value, isEmpty);
        expect(a.maglis.mainSpeakerId.value, isNull);
      });
    });
  });

  group('looking', () {
    test('waits for the last answer, and for no other connection', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        room.settle(1100); // The bandwidth asks every 4 s, and just did.
        hear(a, b, 0.3);
        hear(a, c, 0.3);
        final slow = connectionOf(a, b), quick = connectionOf(a, c);
        slow.statsGate = Completer();
        room.settle(look);
        final asked = slow.statsAsked, others = quick.statsAsked;
        room.settle(3 * look);
        expect(slow.statsAsked, asked);
        expect(quick.statsAsked, others + 3);
        expect(a.maglis.speakers.value, {'c'});
        slow.statsGate!.complete();
        slow.statsGate = null;
        room.settle(2 * look);
        expect(a.maglis.speakers.value, {'b', 'c'});
      });
    });

    test('shares its question with the bandwidth', () {
      simulate((room) {
        final [a, b] = room.join(2);
        final connection = connectionOf(a, b)..statsGate = Completer();
        final asked = connection.statsAsked;
        room.settle(2000); // Over the heartbeat at 4 s.
        expect(connection.statsAsked, asked + 1);
        connection.statsGate!.complete();
      });
    });

    test('goes on after a connection that never answered', () {
      simulate((room) {
        final [a, b] = room.join(2);
        hear(a, b, 0.3);
        connectionOf(a, b).statsGate = Completer();
        room.settle(3000);
        connectionOf(a, b).statsGate = null;
        room.settle(5000);
        expect(a.maglis.speakers.value, {'b'});
      });
    });

    test('happens only while the app is visible', () {
      simulate((room) {
        final [a, b] = room.join(2);
        hear(a, b, 0.3);
        room.settle(5 * look);
        a.maglis.isAppVisible = false;
        expect(a.maglis.speakers.value, isEmpty);
        expect(a.maglis.mainSpeakerId.value, 'b');
        final asked = questionsOf(a);
        room.settle(8000);
        expect(questionsOf(a) - asked, 2, reason: 'only for the bandwidth');
        a.maglis.isAppVisible = true;
        room.settle(2 * look);
        expect(a.maglis.speakers.value, {'b'});
      });
    });

    test('happens only while somebody else is there', () {
      simulate((room) {
        final a = room.add('a');
        room.settle(3000);
        expect(a.session.lookTimer, isNull);
        final b = room.add('b');
        room.settle(3000);
        expect(a.session.lookTimer, isNotNull);
        unawaited(b.net.dispose());
        room.phones.remove('b');
        room.settle(1000);
        expect(a.session.lookTimer, isNull);
      });
    });

    test('ends with the meeting, and with it all that was known', () {
      simulate((room) {
        final [a, b] = room.join(2);
        hear(a, b, 0.3);
        room.settle(5 * look);
        expect(a.maglis.mainSpeakerId.value, 'b');
        unawaited(a.maglis.leaveSession());
        room.settle();
        expect(a.maglis.speakers.value, isEmpty);
        expect(a.maglis.mainSpeakerId.value, isNull);
        expect(a.session.lookTimer, isNull);
        final asked = questionsOf(a);
        room.settle(10000);
        expect(questionsOf(a), asked);
      });
    });

    test('leaves what a test shows alone, until its meeting ends', () {
      final maglis = MaglisController.instance;
      final session = MaglisActiveSession(
        roomCode: '12345',
        localPeerId: 'me',
        net: FakeNetwork()..remotePeerIds = ['a', 'b'],
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      );
      addTearDown(() => maglis.showSessionForTesting(null));
      maglis
        ..showSessionForTesting(session)
        ..showSpeakersForTesting({'a', 'b'}, main: 'a')
        ..networkChangedForTesting();
      expect(maglis.speakers.value, {'a', 'b'});
      expect(session.lookTimer, isNull);
      maglis.peerLeftForTesting('a');
      expect(maglis.speakers.value, {'b'});
      expect(maglis.mainSpeakerId.value, isNull);
      maglis.showSessionForTesting(null);
      expect(maglis.speakers.value, isEmpty);
    });
  });
}
