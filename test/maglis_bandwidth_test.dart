import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/maglis/network/maglis_audio.dart';
import 'package:the_great_quran/maglis/network/maglis_link.dart';
import 'package:the_great_quran/maglis/network/maglis_platform.dart';
import 'package:the_great_quran/maglis/network/maglis_video.dart';
import 'package:the_great_quran/ui/zoom/person_picture.dart';

import 'fakes.dart';
import 'maglis_simulator.dart';

/// Nobody sends more than somebody hears or sees, and the voice comes first.

const camera = MaglisPicture.camera, screen = MaglisPicture.screen;
const off = MaglisPictureSize.off,
    small = MaglisPictureSize.small,
    full = MaglisPictureSize.full;

/// What [from] sends to [to].
FakeSender sender(Room room, Phone from, Phone to, String kind, [int i = 0]) =>
    from.connections
        .firstWhere((c) => c.other?.phone == to && !c.closed)
        .senderOf(kind, i);

/// The size at which [from] sends its camera to [to].
MaglisPictureSize sizeOf(Room room, Phone from, Phone to, [int i = 0]) {
  final limits = sender(room, from, to, 'video', i).limits;
  if (!limits.active) return off;
  return limits.scaleResolutionDownBy == 2 ? small : full;
}

int _reports = 0;

/// What [phone] reads next about the voice and the camera it sends to [to].
void measure(
  Phone phone,
  Phone to, {
  double loss = 0,
  double roundTrip = 0.05,
  int? frames,
  String limitedBy = 'none',
  int? carries,
  bool isRelayed = false,
  double? level,
}) {
  final connection = phone.connections.firstWhere(
    (c) => c.other?.phone == to && !c.closed,
  );
  connection.stats = [
    StatsReport('v', 'remote-inbound-rtp', ++_reports * 1.0, {
      'kind': 'audio',
      'fractionLost': loss,
      'roundTripTime': roundTrip,
    }),
    if (frames != null)
      StatsReport('c', 'outbound-rtp', _reports * 1.0, {
        'kind': 'video',
        'mid': connection.midOf('video'),
        'framesEncoded': frames,
        'qualityLimitationReason': limitedBy,
      }),
    if (carries != null) ...[
      StatsReport('old', 'candidate-pair', 0, {
        'nominated': false,
        'availableOutgoingBitrate': 1000,
      }),
      StatsReport('p', 'candidate-pair', 0, {
        'nominated': true,
        'availableOutgoingBitrate': carries,
        'localCandidateId': 'l',
        'remoteCandidateId': 'r',
      }),
      StatsReport('l', 'local-candidate', 0, {'candidateType': 'host'}),
      StatsReport('r', 'remote-candidate', 0, {
        'candidateType': isRelayed ? 'relay' : 'srflx',
      }),
    ],
    if (level != null)
      StatsReport('m', 'media-source', _reports * 1.0, {
        'kind': 'audio',
        'audioLevel': level,
      }),
  ];
}

/// Lets [beats] heartbeats pass, with a new report before each.
void beats(
  Room room,
  int beats,
  Phone from,
  Phone to, {
  double loss = 0,
  double roundTrip = 0.05,
}) {
  for (int i = 0; i < beats; i++) {
    measure(from, to, loss: loss, roundTrip: roundTrip);
    room.settle(4000);
  }
  room.settle(20); // What came of the last one reaches the others.
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpSimulator);

  group('a muted voice', () {
    test('sends nothing to anybody, and is heard at once when it speaks', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        expect(sender(room, a, b, 'audio').isPaused, isFalse);
        a.maglis.setMicMuted(true);
        room.settle(1000);
        expect(sender(room, a, b, 'audio').isPaused, isFalse);
        room.settle(1500);
        for (final other in [b, c]) {
          expect(sender(room, a, other, 'audio').isPaused, isTrue);
          expect(sender(room, other, a, 'audio').isPaused, isFalse);
        }
        a.maglis.setMicMuted(false);
        room.settle(1);
        for (final other in [b, c]) {
          expect(sender(room, a, other, 'audio').isPaused, isFalse);
        }
        // Without a new offer.
        expect(a.signaling.sent.where((t) => t == 'offer'), isEmpty);
      });
    });

    test('pressing twice changes nothing', () {
      simulate((room) {
        final [a, b] = room.join(2);
        a.maglis.setMicMuted(true);
        room.settle(500);
        a.maglis.setMicMuted(false);
        for (int i = 0; i < 40; i++) {
          room.settle(100);
          expect(sender(room, a, b, 'audio').isPaused, isFalse);
        }
      });
    });

    test('stays silent for who comes later, and can still speak to them', () {
      simulate((room) {
        final [a, _] = room.join(2);
        a.maglis.setMicMuted(true);
        room.settle(3000);
        final c = room.add('c');
        room.settle(5000);
        expect(sender(room, a, c, 'audio').isPaused, isTrue);
        a.maglis.setMicMuted(false);
        room.settle(100);
        expect(sender(room, a, c, 'audio').isPaused, isFalse);
        expect(
          c.connections.every((link) => link.isHeard) &&
              a.connections.every((link) => link.isHeard),
          isTrue,
        );
      });
    });

    test('speaks after its connection was rebuilt while it was muted', () {
      simulate((room) {
        final [a, b] = room.join(2);
        a.maglis.setMicMuted(true);
        room.settle(3000);
        room.cut(a, b);
        room.settle(40000);
        a.maglis.setMicMuted(false);
        room.settle(500);
        room.heal(a, b);
        room.settle(40000);
        expect(a.linked, 1);
        expect(sender(room, a, b, 'audio').isPaused, isFalse);
      });
    });

    test('is tried again until the connection obeys', () {
      simulate((room) {
        final [a, b] = room.join(2);
        a.maglis.setMicMuted(true);
        room.settle(3000);
        a.obeysLimits = false;
        a.maglis.setMicMuted(false);
        room.settle(500);
        expect(sender(room, a, b, 'audio').isPaused, isTrue);
        a.obeysLimits = true;
        room.settle(4100);
        expect(sender(room, a, b, 'audio').isPaused, isFalse);
      });
    });

    test('whoever recites is always heard', () {
      simulate((room) {
        final [a, b] = room.join(2);
        a.maglis.setMicMuted(true);
        room.settle(5000);
        a.record(2, 1);
        room.settle(50);
        final voice = sender(room, a, b, 'audio');
        expect(voice.isPaused, isFalse);
        expect(voice.limits.maxBitrate, MaglisVoiceRate.reciter);
        a.stop();
        room.settle(5000);
        expect(voice.isPaused, a.maglis.isMicMuted);
      });
    });

    test('is not touched on an iPhone yet', () {
      simulate((room) {
        final platform = debugDefaultTargetPlatformOverride;
        final [a, b] = room.join(2);
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          a.maglis.setMicMuted(true);
          room.settle(10000);
          expect(sender(room, a, b, 'audio').isPaused, isFalse);
        } finally {
          debugDefaultTargetPlatformOverride = platform;
        }
      });
    });
  });

  group('an open microphone', () {
    int rate(Room room, Phone from, Phone to) =>
        sender(room, from, to, 'audio').limits.maxBitrate!;

    void sound(Room room, Phone from, double level, int ms) {
      for (final other in room.phones.values.where((p) => p != from)) {
        measure(from, other, level: level);
      }
      room.settle(ms);
    }

    test('costs little while nobody speaks, and all at the first word', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        sound(room, a, 0.1, 6000);
        expect(rate(room, a, b), MaglisVoiceRate.talker);
        sound(room, a, 0.001, 2000);
        expect(rate(room, a, b), MaglisVoiceRate.talker, reason: 'a pause');
        room.settle(4000);
        for (final other in [b, c]) {
          expect(rate(room, a, other), MaglisVoiceRate.silent);
          expect(sender(room, a, other, 'audio').isPaused, isFalse);
        }
        sound(room, a, 0.1, 500);
        for (final other in [b, c]) {
          expect(rate(room, a, other), MaglisVoiceRate.talker);
        }
      });
    });

    test('of a reciter never does', () {
      simulate((room) {
        final [a, b] = room.join(2);
        sound(room, a, 0.001, 8000);
        a.record(2, 1);
        room.settle(50);
        expect(rate(room, a, b), MaglisVoiceRate.reciter);
        room.settle(20000);
        expect(rate(room, a, b), MaglisVoiceRate.reciter);
      });
    });

    test('is good again when nobody can measure it', () {
      simulate((room) {
        final [a, b] = room.join(2);
        sound(room, a, 0.001, 8000);
        expect(rate(room, a, b), MaglisVoiceRate.silent);
        a.maglis.isAppVisible = false;
        room.settle(8100);
        expect(rate(room, a, b), MaglisVoiceRate.talker);
      });
    });
  });

  group('a camera', () {
    /// b and c watch what a shows. c has an older app, or does not say.
    void watched(
      void Function(Room room, Phone a, Phone b, Phone c, Object view) body,
    ) => simulate((room) {
      final [a, b, c] = room.join(3);
      b.maglis.followsScreen = true;
      final view = Object();
      unawaited(a.maglis.setVideoEnabled(true));
      room.settle();
      b.maglis.showPicture(view, 'a', camera, full);
      room.settle(3000);
      body(room, a, b, c, view);
    });

    test('is sent to each as large as they show it', () {
      watched((room, a, b, c, view) {
        expect(sizeOf(room, a, b), full);
        b.maglis.showPicture(view, 'a', camera, small);
        room.settle(1000);
        expect(sizeOf(room, a, b), full, reason: 'it may only be passing');
        room.settle(1000);
        expect(sizeOf(room, a, b), small);
        final limits = sender(room, a, b, 'video').limits;
        expect((limits.maxBitrate, limits.maxFramerate), (100000, 15));
        expect(sizeOf(room, a, c), full);
        b.maglis.hidePicture(view);
        room.settle(2000);
        expect(sizeOf(room, a, b), off);
        expect(b.sees(a), 'frozen');
        expect(sizeOf(room, a, c), full);
        // Back at once.
        b.maglis.showPicture(view, 'a', camera, full);
        room.settle(20);
        expect(sizeOf(room, a, b), full);
        expect(b.sees(a), isNot('frozen'));
        expect(a.signaling.sent.where((t) => t == 'offer'), isEmpty);
      });
    });

    test('the largest of several views counts', () {
      watched((room, a, b, c, view) {
        final other = Object();
        b.maglis.showPicture(other, 'a', camera, small);
        room.settle(3000);
        expect(sizeOf(room, a, b), full);
        b.maglis.hidePicture(view);
        room.settle(3000);
        expect(sizeOf(room, a, b), small);
        b.maglis.hidePicture(other);
        room.settle(3000);
        expect(sizeOf(room, a, b), off);
      });
    });

    test('passing sizes are not worth a message', () {
      watched((room, a, b, c, view) {
        final before = b.session.needs;
        for (int i = 0; i < 10; i++) {
          b.maglis.hidePicture(view);
          room.settle(50);
          b.maglis.showPicture(view, 'a', camera, i.isEven ? small : full);
          room.settle(50);
          expect(sizeOf(room, a, b), full);
          expect(b.session.needs, before);
        }
      });
    });

    test('is not sent to an app in the background', () {
      watched((room, a, b, c, view) {
        b.maglis.isAppVisible = false;
        room.settle(2000);
        expect(sizeOf(room, a, b), off);
        b.maglis.isAppVisible = true;
        room.settle(20);
        expect(sizeOf(room, a, b), full);
      });
    });

    test('that was off starts for whoever shows it', () {
      watched((room, a, b, c, view) {
        b.maglis.hidePicture(view);
        room.settle(3000);
        for (int i = 0; i < 3; i++) {
          unawaited(a.maglis.setVideoEnabled(false));
          room.settle(3000);
          unawaited(a.maglis.setVideoEnabled(true));
          room.settle();
          b.maglis.showPicture(view, 'a', camera, small);
          room.settle(3000);
          expect(sizeOf(room, a, b), small);
          expect(b.sees(a), isNot('frozen'));
          b.maglis.hidePicture(view);
          room.settle(3000);
          expect(sizeOf(room, a, b), off);
        }
      });
    });

    test('a new connection is told as well', () {
      watched((room, a, b, c, view) {
        b.maglis.showPicture(view, 'a', camera, small);
        room.settle(3000);
        room.cut(a, b);
        room.settle(60000);
        room.heal(a, b);
        room.settle(40000);
        expect(a.linked, 2);
        expect(sizeOf(room, a, b), small);
      });
    });

    test('a shared screen has no small version', () {
      watched((room, a, b, c, view) {
        unawaited(a.maglis.toggleScreenShare());
        room.settle();
        final page = Object();
        b.maglis.showPicture(page, 'a', screen, small);
        b.maglis.showPicture(view, 'a', camera, small);
        room.settle(3000);
        expect(sizeOf(room, a, b), small);
        final limits = sender(room, a, b, 'video', 1).limits;
        expect(limits.active, isTrue);
        expect(limits.scaleResolutionDownBy, 1);
        expect(limits.maxBitrate, screen.maxBitrate);
        b.maglis.hidePicture(page);
        room.settle(3000);
        expect(sizeOf(room, a, b, 1), off);
        expect(sizeOf(room, a, b), small);
      });
    });

    test('is resized again until the connection obeys', () {
      watched((room, a, b, c, view) {
        a.obeysLimits = false;
        b.maglis.showPicture(view, 'a', camera, small);
        room.settle(3000);
        expect(sizeOf(room, a, b), full);
        a.obeysLimits = true;
        room.settle(4100);
        expect(sizeOf(room, a, b), small);
      });
    });
  });

  group('voice before camera', () {
    void weak(void Function(Room room, Phone a, Phone b, Phone c) body) =>
        simulate((room) {
          final [a, b, c] = room.join(3);
          unawaited(a.maglis.setVideoEnabled(true));
          room.settle(9000);
          body(room, a, b, c);
        });

    MaglisParticipant seen(Phone by, Phone who) =>
        by.maglis.participants.firstWhere((p) => p.id == who.id);

    test('a lossy path keeps the voice and gives up the camera', () {
      weak((room, a, b, c) {
        beats(room, 1, a, b, loss: 0.4);
        expect(sizeOf(room, a, b), off);
        expect(sizeOf(room, a, c), full, reason: 'that path is fine');
        final voice = sender(room, a, b, 'audio').limits;
        expect(voice.active, isTrue);
        expect(voice.maxBitrate, MaglisVoiceRate.talker);
        // They see a person with a weak connection, not a frozen picture.
        expect(b.sees(a), isNull);
        expect(seen(b, a).isPictureHeldBack, isTrue);
        expect(seen(b, a).videoOn, isTrue);
        expect(seen(c, a).isPictureHeldBack, isFalse);
        expect(c.sees(a), isNot('frozen'));
      });
    });

    test('one weak moment changes nothing', () {
      weak((room, a, b, c) {
        for (int i = 0; i < 5; i++) {
          beats(room, 1, a, b, loss: 0.12);
          beats(room, 1, a, b);
          expect(sizeOf(room, a, b), full);
        }
        beats(room, 2, a, b, loss: 0.12);
        expect(sizeOf(room, a, b), off);
      });
    });

    test('packets that queue up count like lost ones', () {
      weak((room, a, b, c) {
        beats(room, 2, a, b);
        beats(room, 2, a, b, roundTrip: 1.5);
        expect(sizeOf(room, a, b), off);
      });
    });

    test('a camera that only shows single images stops', () {
      weak((room, a, b, c) {
        var frames = 1000;
        void film(int beats, int each, String limitedBy) {
          for (int i = 0; i < beats; i++) {
            measure(a, b, frames: frames += each, limitedBy: limitedBy);
            room.settle(4000);
          }
        }

        film(5, 80, 'bandwidth');
        expect(sizeOf(room, a, b), full);
        film(5, 5, 'none'); // A dark room, or a slow phone.
        expect(sizeOf(room, a, b), full);
        film(2, 5, 'bandwidth');
        expect(sizeOf(room, a, b), off);
      });
    });

    test('makes room before the voice loses anything', () {
      weak((room, a, b, c) {
        void carries(int bitrate, int beats) {
          for (int i = 0; i < beats; i++) {
            measure(a, b, carries: bitrate);
            room.settle(4000);
          }
          room.settle(20);
        }

        carries(300000, 5);
        carries(70000, 1); // For a moment.
        carries(250000, 5);
        expect(sizeOf(room, a, b), full);
        carries(70000, 2);
        expect(sizeOf(room, a, b), off);
        a.net.networkChanged();
        room.settle(100);
        expect(sizeOf(room, a, b), full);
        carries(35000, 1); // Not even the voice fits.
        expect(sizeOf(room, a, b), off);
        expect(
          sender(room, a, b, 'audio').limits.maxBitrate,
          MaglisVoiceRate.talker,
        );
      });
    });

    test('where packets get lost although there is room, it only shrinks', () {
      weak((room, a, b, c) {
        void lose(double loss, int carries, int beats) {
          for (int i = 0; i < beats; i++) {
            measure(a, b, loss: loss, carries: carries);
            room.settle(4000);
          }
          room.settle(20);
        }

        lose(0.12, 900000, 2);
        expect(sizeOf(room, a, b), small);
        expect(seen(b, a).isPictureHeldBack, isFalse);
        lose(0.12, 900000, 20);
        expect(sizeOf(room, a, b), small, reason: 'no jumping up and down');
        lose(0, 900000, 6);
        expect(sizeOf(room, a, b), full);
        lose(0.12, 900000, 2);
        lose(0.12, 90000, 1); // Now it is for want of room.
        expect(sizeOf(room, a, b), off);
      });
    });

    test('through a TURN server costs half, and all of it once direct', () {
      weak((room, a, b, c) {
        int bitrate(Phone to) => sender(room, a, to, 'video').limits.maxBitrate!;
        measure(a, b, carries: 900000, isRelayed: true);
        room.settle(4100);
        expect(bitrate(b), lessThanOrEqualTo(camera.maxBitrate ~/ 1.9));
        expect(bitrate(c), camera.maxBitrate);
        expect(b.sees(a), isNot(anyOf('frozen', isNull)));
        measure(a, b, carries: 900000);
        room.settle(4100);
        expect(bitrate(b), camera.maxBitrate);
        expect(a.signaling.sent.where((t) => t == 'offer'), isEmpty);
      });
    });

    test('trying again ends with the first bad sign', () {
      weak((room, a, b, c) {
        beats(room, 1, a, b, loss: 0.4);
        beats(room, 9, a, b);
        expect(sizeOf(room, a, b), small);
        beats(room, 1, a, b, loss: 0.1);
        expect(sizeOf(room, a, b), off);
      });
    });

    test('comes back small, then full, and rarer if it keeps failing', () {
      weak((room, a, b, c) {
        int pause() {
          int count = 0;
          while (sizeOf(room, a, b) == off && count < 100) {
            beats(room, 1, a, b);
            count++;
          }
          return count;
        }

        beats(room, 1, a, b, loss: 0.4);
        expect(pause(), inInclusiveRange(7, 9)); // About half a minute.
        expect(sizeOf(room, a, b), small);
        expect(seen(b, a).isPictureHeldBack, isFalse);
        expect(b.sees(a), isNot(anyOf('frozen', isNull)));
        beats(room, 1, a, b, loss: 0.4);
        expect(sizeOf(room, a, b), off);
        expect(pause(), inInclusiveRange(15, 17));
        beats(room, 1, a, b, loss: 0.4);
        expect(pause(), inInclusiveRange(31, 33));
        beats(room, 20, a, b);
        expect(sizeOf(room, a, b), full);
        // A good minute, and it is forgiven.
        beats(room, 1, a, b, loss: 0.4);
        expect(pause(), inInclusiveRange(7, 9));
      });
    });

    test('another network gets another chance at once', () {
      weak((room, a, b, c) {
        beats(room, 1, a, b, loss: 0.4);
        expect(sizeOf(room, a, b), off);
        a.connections.first.stats = [];
        a.net.networkChanged();
        room.settle(100);
        expect(sizeOf(room, a, b), full);
        expect(seen(b, a).isPictureHeldBack, isFalse);
      });
    });

    test('without a camera only the voice is left to lower', () {
      simulate((room) {
        final [a, b] = room.join(2);
        beats(room, 1, a, b, loss: 0.4);
        expect(
          sender(room, a, b, 'audio').limits.maxBitrate,
          lessThan(MaglisVoiceRate.talker),
        );
        expect(a.net.picturesHeldBack, isEmpty);
      });
    });

    test('an old report is not counted twice', () {
      weak((room, a, b, c) {
        measure(a, b, loss: 0.12);
        room.settle(40000); // The same one, ten times.
        expect(sizeOf(room, a, b), full);
      });
    });

    test('switched off meanwhile, nothing is held back', () {
      weak((room, a, b, c) {
        beats(room, 1, a, b, loss: 0.4);
        unawaited(a.maglis.setVideoEnabled(false));
        room.settle(500);
        expect(a.net.picturesHeldBack, isEmpty);
        expect(seen(b, a).isPictureHeldBack, isFalse);
      });
    });
  });

  group('what the others are told', () {
    const meta = MaglisPeerMeta(
      displayName: 'x',
      videoOn: true,
      needs: {
        'a': (camera: off, screen: full),
        'b': (camera: small, screen: off),
      },
      heldBack: ['c'],
    );

    test('arrives as it was sent', () {
      final read = MaglisPeerMeta.fromJson(
        jsonDecode(jsonEncode(meta.toJson())) as Map<String, dynamic>,
      );
      expect(read, meta);
      expect(read.needs, meta.needs);
      expect(read.heldBack, meta.heldBack);
    });

    test('an app that does not know it wants everything', () {
      final old = MaglisPeerMeta.fromJson({'n': 'x', 'v': 1});
      expect(old.needs, isEmpty);
      expect(old.heldBack, isEmpty);
      expect(const MaglisPeerMeta().toJson().keys, isNot(contains('w')));
    });

    test('nonsense harms nobody', () {
      for (final bad in [
        {'w': 5, 'p': 5},
        {
          'w': {'a': 'x', 'b': -4, 'c': 999999},
          'p': [1, null, {}],
        },
        {'w': [], 'p': {}},
      ]) {
        final read = MaglisPeerMeta.fromJson(
          jsonDecode(jsonEncode(bad)) as Map<String, dynamic>,
        );
        expect(read.heldBack, isEmpty);
        expect(read.needs.keys, isNot(contains('b')));
      }
    });
  });

  group('unplugged headphones', () {
    const webrtc = MethodChannel('FlutterWebRTC.Method');
    late List<Map> opened;
    late Set<String> live;
    late TargetPlatform? platform;
    late AllMessagesHandler? simulator;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      platform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      simulator = messenger.allMessagesHandler;
      messenger.allMessagesHandler = null;
      opened = [];
      live = {};
      messenger.setMockMethodCallHandler(webrtc, (call) async {
        switch (call.method) {
          case 'getUserMedia':
            opened.add((call.arguments as Map)['constraints'] as Map);
            final id = 'mic${opened.length}';
            live.add(id);
            return {
              'streamId': id,
              'audioTracks': [
                {'id': id, 'label': id, 'kind': 'audio', 'enabled': true},
              ],
              'videoTracks': <dynamic>[],
            };
          case 'trackDispose':
            live.remove((call.arguments as Map)['trackId']);
        }
        return null;
      });
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = platform;
      MaglisPlatform.hasExternalOutputNotifier.value = false;
      messenger
        ..setMockMethodCallHandler(webrtc, null)
        ..allMessagesHandler = simulator;
    });

    Future<void> pause() =>
        Future<void>.delayed(const Duration(milliseconds: 20));

    test(
      'the microphone never listens without echo cancellation again',
      () async {
        final audio = MaglisAudio();
        addTearDown(audio.dispose);
        await audio.openMicrophone();
        expect('${opened.single}', contains('echoCancellation: true'));
        // Headphones change nothing: cancelling no echo does no harm.
        MaglisPlatform.hasExternalOutputNotifier.value = true;
        await pause();
        MaglisPlatform.hasExternalOutputNotifier.value = false;
        await pause();
        expect(opened, hasLength(1));
      },
    );

    test(
      'opened with headphones, it is replaced before the old one ends',
      () async {
        final audio = MaglisAudio(hasHeadphones: () async => true);
        addTearDown(audio.dispose);
        await audio.openMicrophone();
        audio.isMuted = true;
        final live0 = <String>{};
        String? sending;
        audio.onMicrophoneReplaced = () async {
          sending = audio.microphone!.id;
          live0.addAll(live);
          await pause();
          expect(live, {'mic1', 'mic2'}, reason: 'the old one still sends');
        };
        MaglisPlatform.hasExternalOutputNotifier.value = true;
        await pause();
        expect(opened, hasLength(1));
        MaglisPlatform.hasExternalOutputNotifier.value = false;
        await pause();
        await pause();
        await pause();
        expect(opened, hasLength(2));
        expect('${opened.last}', contains('echoCancellation: true'));
        expect(sending, 'mic2');
        expect(live0, {'mic1', 'mic2'});
        expect(live, {'mic2'});
        expect(
          audio.microphone!.getAudioTracks().single.enabled,
          isFalse,
          reason: 'still muted',
        );
        // Only once.
        MaglisPlatform.hasExternalOutputNotifier.value = true;
        MaglisPlatform.hasExternalOutputNotifier.value = false;
        await pause();
        expect(opened, hasLength(2));
      },
    );
  });

  group('a picture on the screen', () {
    test('counts by its size', () {
      // The floating window and the row of small tiles, on phones and computers.
      for (final ratio in [1.0, 2.0, 3.0]) {
        for (final box in const [
          Size(138, 96),
          Size(182, 120),
          Size(112, 138),
        ]) {
          expect(
            PersonPicture.sizeOf(box, ratio),
            small,
            reason: '$box $ratio',
          );
        }
        expect(PersonPicture.sizeOf(const Size(390, 700), ratio), full);
      }
      expect(PersonPicture.sizeOf(const Size(180, 330), 3), full);
      expect(PersonPicture.sizeOf(const Size(340, 250), 1), small);
    });

    testWidgets('is asked for while it can be seen', (tester) async {
      final platform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = null; // Widget tests insist on it.
      addTearDown(() => debugDefaultTargetPlatformOverride = platform);
      final maglis = MaglisController.instance..followsScreen = true;
      final session = MaglisActiveSession(
        roomCode: '12345',
        localPeerId: 'me',
        net: FakeNetwork()
          ..participantCount = 2
          ..remotePeerIds = ['a'],
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      );
      session.peerMetas['a'] = const MaglisPeerMeta(videoOn: true);
      maglis.showSessionForTesting(session);
      addTearDown(() {
        maglis
          ..showSessionForTesting(null)
          ..followsScreen = false;
      });
      final person = MaglisParticipant(
        id: 'a',
        displayName: 'x',
        isLocal: false,
        videoOn: true,
        renderer: RTCVideoRenderer(),
      );
      Future<MaglisNeeds> show(Size size, {bool isVisible = true}) async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: TickerMode(
              enabled: isVisible,
              child: Center(
                child: SizedBox.fromSize(
                  size: size,
                  child: PersonPicture(person),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        return session.needs['a'] ?? MaglisPeerMeta.everything;
      }

      expect((await show(const Size(700, 500))).camera, full);
      expect((await show(const Size(100, 80))).camera, small);
      expect(
        (await show(const Size(700, 500), isVisible: false)).camera,
        off,
        reason: 'the Mushaf stays built behind the meeting',
      );
      expect((await show(const Size(700, 500))).camera, full);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(session.needs['a']!.camera, off);
    });
  });
}
