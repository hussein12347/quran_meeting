import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:the_great_quran/l10n/l10n.dart';
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_lifecycle.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/maglis/network/maglis_link.dart';
import 'package:the_great_quran/maglis/network/maglis_platform.dart';
import 'package:the_great_quran/maglis/network/maglis_video.dart';
import 'package:the_great_quran/ui/zoom/video_toggle.dart';

import 'fakes.dart';
import 'maglis_simulator.dart';

const camera = MaglisPicture.camera, screen = MaglisPicture.screen;

/// Its camera opens, or does not.
class CameraNetwork extends FakeNetwork {
  bool works = false;

  @override
  Future<bool> setVideoEnabled(bool enabled) async =>
      isVideoOn = enabled && works;
}

/// What [phone] captures as [kind] at the moment.
String? sent(Phone phone, MaglisPicture kind) =>
    phone.net.video.streamOf(kind)?.getVideoTracks().single.id;

/// Expects everyone to be shown exactly what every other one captures.
void expectPictures(Room room, {String? reason}) {
  for (final viewer in room.phones.values) {
    for (final other in room.phones.values) {
      if (viewer == other) continue;
      for (final kind in MaglisPicture.values) {
        expect(
          viewer.sees(other, kind),
          sent(other, kind),
          reason: '${viewer.id} sees the ${kind.name} of ${other.id}, $reason',
        );
      }
    }
  }
}

void expectNeverRebuilt(Room room) {
  for (final phone in room.phones.values) {
    expect(phone.connections, hasLength(room.phones.length - 1));
  }
}

void main() {
  setUpAll(setUpSimulator);

  group('camera', () {
    test('on and off is seen at once by everyone, without a new offer', () {
      simulate((room) {
        final list = room.join(4);
        for (final phone in list) {
          unawaited(phone.maglis.setVideoEnabled(true));
          room.settle();
          expect(sent(phone, camera), isNotNull);
          expectPictures(room, reason: 'on');
        }
        for (final phone in list) {
          unawaited(phone.maglis.setVideoEnabled(false));
          room.settle();
          expect(sent(phone, camera), isNull);
          expectPictures(room, reason: 'off');
        }
        expect(room.signals, 0);
        expect(Devices.capturing, isEmpty, reason: 'every light is off');
        expect(Devices.showing, isEmpty, reason: 'nothing is left behind');
        expectNeverRebuilt(room);
      });
    });

    // The camera of a phone opens some time after it joined, while its first
    // offers and answers are still on their way.
    for (final signalDelay in [5, 50, 150, 300, 1000]) {
      test(
        'opening at any moment of joining, signals take $signalDelay ms',
        () {
          for (int after = 0; after <= 2500; after += 100) {
            simulate((room) {
              room.minDelay = room.maxDelay = signalDelay;
              final a = room.add('a'), b = room.add('b');
              room.settle(after);
              unawaited(a.maglis.setVideoEnabled(true));
              room.settle(30);
              unawaited(b.maglis.setVideoEnabled(true));
              room.settle(12000);
              expectPictures(room, reason: 'opened after $after ms');
              expect(sent(a, camera), isNotNull);
              expect(sent(b, camera), isNotNull);
              expectNeverRebuilt(room);
            });
          }
        },
      );
    }

    test('one who comes later sees the cameras that are already on', () {
      simulate((room) {
        final a = room.add('a'), b = room.add('b');
        room.settle(3000);
        unawaited(a.maglis.setVideoEnabled(true));
        unawaited(b.maglis.setVideoEnabled(true));
        room.settle(1000);
        room.add('c');
        room.settle(5000);
        expectPictures(room);
      });
    });

    test('a refused camera leaves the voice alone and says so', () {
      simulate((room) {
        final [a, b] = room.join(2);
        Devices.cameraWorks = false;
        bool? isOn;
        unawaited(a.maglis.setVideoEnabled(true).then((v) => isOn = v));
        room.settle(1000);
        expect(isOn, isFalse);
        expect(a.maglis.isVideoWanted, isFalse);
        expect(b.sees(a), isNull);
        expect(b.maglis.participants.last.videoOn, isFalse);
        Devices.cameraWorks = true;
        unawaited(a.maglis.setVideoEnabled(true).then((v) => isOn = v));
        room.settle();
        expect(isOn, isTrue);
        expectPictures(room);
        expect(a.connections.single.isHeard, isTrue);
      });
    });

    test('one that is still busy for a moment is on right after', () {
      simulate((room) {
        final [a, _] = room.join(2);
        Devices.cameraWorks = false;
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle(300);
        Devices.cameraWorks = true;
        room.settle(1000);
        expect(a.maglis.isVideoOn, isTrue);
        expectPictures(room);
      });
    });

    test('switched off while it waits for a busy one, it stays off', () {
      simulate((room) {
        final [a, _] = room.join(2);
        Devices.cameraWorks = false;
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle(300);
        unawaited(a.maglis.setVideoEnabled(false));
        Devices.cameraWorks = true;
        room.settle(3000);
        expect(a.maglis.isVideoOn, isFalse);
        expect(Devices.capturing, isEmpty);
      });
    });

    test('switched off while it is still opening, it stays off', () {
      simulate((room) {
        final [a, _] = room.join(2);
        Devices.cameraGate = Completer();
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        unawaited(a.maglis.setVideoEnabled(false));
        room.settle();
        Devices.cameraGate!.complete();
        room.settle(1000);
        expect(a.maglis.isVideoOn, isFalse);
        expect(Devices.capturing, isEmpty);
        expectPictures(room);
      });
    });

    test('off and on again while it is still opening, it is on once', () {
      simulate((room) {
        final [a, _] = room.join(2);
        final gate = Devices.cameraGate = Completer();
        for (final on in [true, false, true]) {
          unawaited(a.maglis.setVideoEnabled(on));
          room.settle();
        }
        gate.complete();
        room.settle(1000);
        expect(a.maglis.isVideoOn, isTrue);
        expect(Devices.capturing, hasLength(1));
        expectPictures(room);
      });
    });

    test('off and on again while it is still closing, it opens anew', () {
      simulate((room) {
        final [a, _] = room.join(2);
        final opening = Devices.cameraGate = Completer();
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        unawaited(a.maglis.setVideoEnabled(false));
        room.settle();
        final stopping = Devices.stopGate = Completer();
        opening.complete();
        room.settle();
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        stopping.complete();
        room.settle();
        expect(a.maglis.isVideoOn, isTrue);
        expect(Devices.capturing, {sent(a, camera)});
        expectPictures(room);
      });
    });

    test('any order of quick presses ends as the last one says', () {
      simulate((room) {
        final [a, _] = room.join(2);
        for (int i = 0; i < 120; i++) {
          final on = room.random.nextBool();
          unawaited(a.maglis.setVideoEnabled(on));
          if (room.random.nextInt(4) == 0) room.settle(1);
          if (i % 20 != 19) continue;
          room.settle(500);
          expect(a.maglis.isVideoOn, on);
          expect(Devices.capturing, hasLength(on ? 1 : 0));
          expectPictures(room, reason: 'press $i');
        }
      });
    });

    test('leaving while it opens, or while it is on, turns it off', () {
      simulate((room) {
        final [a, b] = room.join(2);
        unawaited(b.maglis.setVideoEnabled(true));
        Devices.cameraGate = Completer();
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        bool hasLeft = false;
        unawaited(a.net.dispose().then((_) => hasLeft = true));
        room.settle(500);
        expect(hasLeft, isTrue, reason: 'does not wait for the camera');
        Devices.cameraGate!.complete();
        room.settle(500);
        unawaited(b.net.dispose());
        room.settle(500);
        expect(Devices.capturing, isEmpty);
        expect(Devices.showing, isEmpty);
      });
    });

    test('another camera replaces the first for everyone', () {
      simulate((room) {
        final [a, _, _] = room.join(3);
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        final first = sent(a, camera);
        bool? isFlipped;
        unawaited(a.maglis.flipCamera().then((v) => isFlipped = v));
        room.settle();
        expect(isFlipped, isTrue);
        expect(sent(a, camera), isNot(first));
        expect(Devices.capturing, {sent(a, camera)});
        expectPictures(room);
        // The Windows library knows a camera only by this name.
        final asked = Devices.cameraRequests.last['video'] as Map;
        expect(asked['optional'], [
          {'sourceId': 'camera2'},
        ]);
        expect(asked['width'], {'ideal': 640});
      });
    });

    test('switched off while changing to another one, it stays off', () {
      simulate((room) {
        final [a, _] = room.join(2);
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        Devices.cameraGate = Completer();
        unawaited(a.maglis.flipCamera());
        room.settle();
        unawaited(a.maglis.setVideoEnabled(false));
        room.settle();
        Devices.cameraGate!.complete();
        room.settle();
        expect(a.maglis.isVideoOn, isFalse);
        expect(Devices.capturing, isEmpty);
        expectPictures(room);
      });
    });

    test('no other camera answers: off for everyone, never frozen', () {
      simulate((room) {
        final [a, b] = room.join(2);
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        Devices.cameraWorks = false;
        unawaited(a.maglis.flipCamera());
        room.settle();
        expect(a.maglis.isVideoOn, isFalse);
        expect(b.sees(a), isNull);
      });
    });

    test('one that is unplugged goes off for everyone', () {
      simulate((room) {
        final [a, b] = room.join(2);
        unawaited(a.maglis.setVideoEnabled(true));
        room.settle();
        a.net.video.streamOf(camera)!.getVideoTracks().single.onEnded!();
        room.settle();
        expect(a.maglis.isVideoOn, isFalse);
        expect(b.sees(a), isNull);
        expect(b.maglis.participants.last.videoOn, isFalse);
      });
    });
  });

  group('screen', () {
    test('is told apart from the camera, whoever shares and in any order', () {
      for (final cameraOn in ['', 'a', 'b', 'ab']) {
        for (final sharers in ['a', 'b', 'ab']) {
          simulate((room) {
            final [a, b] = room.join(2);
            void turnCameras() {
              for (final p in [a, b]) {
                if (!cameraOn.contains(p.id)) continue;
                unawaited(p.maglis.toggleVideo());
              }
              room.settle();
            }

            void turnScreens() {
              for (final p in [a, b]) {
                if (!sharers.contains(p.id)) continue;
                unawaited(p.maglis.toggleScreenShare());
              }
              room.settle();
            }

            final why = 'cameras "$cameraOn", screens "$sharers"';
            turnScreens();
            expectPictures(room, reason: '$why, before the cameras');
            turnCameras();
            expectPictures(room, reason: '$why, together');
            expect(sent(sharers.contains('a') ? a : b, screen), isNotNull);
            turnScreens();
            expectPictures(room, reason: '$why, after sharing');
            turnScreens();
            turnCameras();
            expectPictures(room, reason: '$why, without cameras');
            expect(a.maglis.activeScreenSharer, isNotNull);
            turnScreens();
            expect(a.maglis.activeScreenSharer, isNull);
            expect(b.maglis.activeScreenSharer, isNull);
            expect(room.signals, 0);
            expectNeverRebuilt(room);
          });
        }
      }
    });

    test('shared twenty times never costs the connection', () {
      simulate((room) {
        final [a, _, _] = room.join(3);
        for (int i = 0; i < 40; i++) {
          unawaited(a.maglis.toggleScreenShare());
          room.settle(200);
          expect(a.maglis.isScreenSharing, i.isEven);
          expectPictures(room, reason: 'toggle $i');
        }
        expectNeverRebuilt(room);
        expect(Devices.capturing, isEmpty);
      });
    });

    test('a computer names one of its screens, and a gentle rate', () {
      simulate((room) {
        final [a, _] = room.join(2);
        unawaited(a.maglis.toggleScreenShare());
        room.settle();
        final asked = Devices.screenRequests.single['video'] as Map;
        expect(asked['deviceId'], {'exact': '7'});
        expect(asked['mandatory'], {'frameRate': 10.0});
      });
    });

    test('pressed twice while choosing, it is shared once', () {
      simulate((room) {
        final [a, _] = room.join(2);
        Devices.screenGate = Completer();
        unawaited(a.maglis.toggleScreenShare());
        unawaited(a.maglis.toggleScreenShare());
        room.settle();
        Devices.screenGate!.complete();
        room.settle();
        expect(Devices.screenRequests, hasLength(1));
        expect(a.maglis.isScreenSharing, isTrue);
        expectPictures(room);
      });
    });

    test('stopped from outside the app, everyone returns to the faces', () {
      simulate((room) {
        final [a, b] = room.join(2);
        unawaited(a.maglis.toggleScreenShare());
        room.settle();
        expect(b.maglis.activeScreenSharer?.id, 'a');
        a.net.video.streamOf(screen)!.getVideoTracks().single.onEnded!();
        room.settle();
        expect(a.maglis.isScreenSharing, isFalse);
        expect(a.maglis.activeScreenSharer, isNull);
        expect(b.maglis.activeScreenSharer, isNull);
      });
    });

    test('is offered on computers only', () {
      final before = debugDefaultTargetPlatformOverride;
      try {
        for (final platform in TargetPlatform.values) {
          debugDefaultTargetPlatformOverride = platform;
          expect(
            MaglisVideo().isScreenShareSupported,
            platform != TargetPlatform.android &&
                platform != TargetPlatform.iOS,
          );
        }
      } finally {
        debugDefaultTargetPlatformOverride = before;
      }
    });
  });

  group('connections', () {
    test('a rebuilt one brings camera and screen back in their places', () {
      simulate((room) {
        final [a, b] = room.join(2);
        for (final p in [a, b]) {
          unawaited(p.maglis.toggleVideo());
          unawaited(p.maglis.toggleScreenShare());
        }
        room.settle();
        expectPictures(room);
        room.cut(a, b);
        room.settle(35000);
        room.heal(a, b);
        room.settle(15000);
        expect(a.connections.length, greaterThan(1), reason: 'was rebuilt');
        expectPictures(room, reason: 'after the cut');
        unawaited(a.maglis.toggleVideo());
        unawaited(b.maglis.toggleScreenShare());
        room.settle();
        expectPictures(room, reason: 'and can still be switched');
      });
    });

    test('switched during a cut, all is right after it', () {
      simulate((room) {
        final [a, b, _] = room.join(3);
        unawaited(a.maglis.toggleVideo());
        room.settle();
        for (final seconds in [3, 8, 40]) {
          room.cut(a, b);
          room.settle(seconds * 500);
          unawaited(a.maglis.toggleVideo());
          unawaited(b.maglis.toggleVideo());
          unawaited(b.maglis.toggleScreenShare());
          room.settle(seconds * 500);
          room.heal(a, b);
          room.settle(15000);
          expectPictures(room, reason: 'after $seconds s');
        }
      });
    });

    test('another network keeps every picture', () {
      simulate((room) {
        final [a, b, _] = room.join(3);
        unawaited(a.maglis.toggleVideo());
        unawaited(b.maglis.toggleVideo());
        room.settle();
        a.goOffline();
        room.settle(7000);
        a.goOnline(newAddress: true);
        room.settle(20000);
        expectPictures(room);
      });
    });

    test('forty changes of network rebuild nothing that works', () {
      simulate((room) {
        final list = room.join(2);
        unawaited(list.first.maglis.toggleVideo());
        for (int i = 0; i < 40; i++) {
          // Both kinds: really moved, and only announced.
          final p = list[i % 2];
          if (i % 4 < 2) p.address++;
          p.net.networkChanged();
          room.settle(2000);
          expectPictures(room, reason: 'change $i');
          expectNeverRebuilt(room);
        }
        // Nor do they make a cut after them last any longer.
        for (int i = 0; i < 39; i++) {
          list.first.net.networkChanged();
          room.settle(500);
        }
        room.cut(list.first, list.last);
        room.settle(8000);
        room.heal(list.first, list.last);
        room.settle(15000);
        expect(list.first.linked, 1);
        expectNeverRebuilt(room);
      });
    });

    test('one that cannot do video still carries the voice', () {
      for (final without in ['a', 'b']) {
        simulate((room) {
          final a = Phone(room, 'a'), b = Phone(room, 'b');
          for (final p in [a, b]) {
            room.phones[p.id] = p;
            p.hasPictures = p.id != without;
            unawaited(p.net.start());
          }
          room.settle(3000);
          expect(a.linked, 1);
          for (final p in [a, b]) {
            unawaited(p.maglis.toggleVideo());
            expect(p.connections.single.isHeard, isTrue);
          }
          room.settle(3000);
          expectNeverRebuilt(room);
          for (final p in [a, b]) {
            expect(p.connections.single.isHeard, isTrue);
          }
        });
      }
    });

    test('a device that is slow to change a picture keeps the voice', () {
      simulate((room) {
        final [a, _] = room.join(2);
        a.trackGate = Completer();
        unawaited(a.maglis.toggleVideo());
        room.settle(9000);
        a.trackGate!.complete();
        room.settle(1000);
        expectNeverRebuilt(room);
        expect(a.connections.single.isHeard, isTrue);
      });
    });

    test('a microphone that opens at any moment of joining is heard', () {
      for (final signalDelay in [5, 150, 400]) {
        for (int after = 0; after <= 2500; after += 100) {
          for (final silent in ['a', 'b']) {
            simulate((room) {
              room.minDelay = room.maxDelay = signalDelay;
              Room.microphoneWorks = false;
              final p = room.add(silent);
              Room.microphoneWorks = true;
              room.add(silent == 'a' ? 'b' : 'a');
              Room.microphoneWorks = false;
              room.settle(after);
              expect(p.connections.any((c) => c.isHeard), isFalse);
              Room.microphoneWorks = true;
              p.maglis.setMicMuted(false);
              room.settle(12000);
              for (final phone in room.phones.values) {
                expect(
                  phone.connections.last.isHeard,
                  isTrue,
                  reason: '$silent after $after ms, signals $signalDelay ms',
                );
              }
            });
          }
        }
      }
    });

    test('a request for the voice that gets lost is repeated', () {
      simulate((room) {
        Room.microphoneWorks = false;
        var isLosing = false;
        final b = room.add('b', loses: (_) => isLosing);
        Room.microphoneWorks = true;
        room.add('a');
        Room.microphoneWorks = false;
        room.settle(5000);
        expect(b.connections.last.isHeard, isFalse);
        Room.microphoneWorks = true;
        isLosing = true;
        b.maglis.setMicMuted(false);
        room.settle(3000);
        isLosing = false;
        room.settle(20000);
        expect(b.connections.last.isHeard, isTrue);
        expectNeverRebuilt(room);
      });
    });

    test('a microphone that opens while new addresses are exchanged', () {
      for (int after = 0; after <= 700; after += 50) {
        for (final silent in ['a', 'b']) {
          simulate((room) {
            room.minDelay = room.maxDelay = 150;
            Room.microphoneWorks = false;
            final p = room.add(silent);
            Room.microphoneWorks = true;
            room.add(silent == 'a' ? 'b' : 'a');
            Room.microphoneWorks = false;
            room.settle(5000);
            room.phones['a']!.net.networkChanged();
            room.settle(after);
            Room.microphoneWorks = true;
            p.maglis.setMicMuted(false);
            room.settle(3000);
            expect(
              p.connections.last.isHeard,
              isTrue,
              reason: '$silent after $after ms',
            );
            expectNeverRebuilt(room);
          });
        }
      }
    });

    test('while it works, lost signals never cost the connection', () {
      simulate((room) {
        var isLosing = false;
        final a = room.add('a', loses: (_) => isLosing);
        final b = room.add('b');
        room.settle(5000);
        isLosing = true;
        a.net.networkChanged();
        for (int i = 0; i < 60; i++) {
          room.settle(1000);
          expect(a.connections.single.isHeard, isTrue);
          expect(b.connections.single.isHeard, isTrue);
        }
        isLosing = false;
        room.settle(20000);
        expect(a.linked, 1);
        expectNeverRebuilt(room);
      });
    });

    test('lost packets of a picture never lower the voice', () {
      simulate((room) {
        final [a, _] = room.join(2);
        StatsReport report(String kind, double loss) => StatsReport(
          kind,
          'remote-inbound-rtp',
          0,
          {'kind': kind, 'fractionLost': loss, 'roundTripTime': 0.05},
        );
        int? voiceRate() {
          final sender = a.connections.single.senderOf('audio');
          return sender.parameters.encodings!.single.maxBitrate;
        }

        a.connections.single.stats = [report('video', 0.5), report('audio', 0)];
        room.settle(20000);
        expect(voiceRate(), MaglisVoiceRate.talker);
        a.connections.single.stats = [report('video', 0), report('audio', 0.5)];
        room.settle(20000);
        expect(voiceRate(), lessThan(MaglisVoiceRate.talker));
      });
    });

    test('pictures have limits a phone can upload three times', () {
      simulate((room) {
        final [a, _] = room.join(2);
        unawaited(a.maglis.toggleVideo());
        unawaited(a.maglis.toggleScreenShare());
        room.settle();
        for (final kind in MaglisPicture.values) {
          final sender = a.connections.single.senderOf('video', kind.index);
          final encoding = sender.parameters.encodings!.single;
          expect(encoding.maxBitrate, kind.maxBitrate);
          expect(encoding.maxFramerate, kind.maxFramerate);
          expect(sender.parameters.degradationPreference, kind.keeps);
        }
      });
    });
  });

  group('renderers', () {
    test('slow to open, they show what is on by then', () {
      simulate((room) {
        final [a, b] = room.join(2);
        final gate = Devices.rendererGate = Completer();
        for (int i = 0; i < 5; i++) {
          unawaited(a.maglis.toggleVideo());
          room.settle();
        }
        expect(b.sees(a), isNull);
        gate.complete();
        room.settle();
        expect(b.sees(a), sent(a, camera));
        unawaited(a.maglis.toggleVideo());
        room.settle();
        expect(b.sees(a), isNull);
        expect(Devices.showing, isEmpty);
      });
    });

    test('are given back when a picture goes off', () async {
      Devices.reset();
      Future<void> pause() =>
          Future<void>.delayed(const Duration(milliseconds: 20));
      final video = MaglisVideo();
      addTearDown(video.dispose);
      await video.openCamera();
      video
        ..addRemote('x', camera, video.streamOf(camera)!)
        ..setRemoteOn('x', camera: true, screen: false);
      await pause();
      expect(Devices.renderers, hasLength(2));
      video.setRemoteOn('x', camera: false, screen: false);
      await pause();
      expect(Devices.renderers, hasLength(1));
      await video.closeCamera();
      await pause();
      expect(Devices.renderers, isEmpty);
      // Off again before the renderer was ready.
      final gate = Devices.rendererGate = Completer();
      video
        ..setRemoteOn('x', camera: true, screen: false)
        ..setRemoteOn('x', camera: false, screen: false);
      gate.complete();
      await pause();
      expect(video.remoteRenderer('x'), isNull);
      expect(Devices.renderers, isEmpty);
    });

    test('nobody who left keeps one', () {
      simulate((room) {
        final list = room.join(4);
        for (final p in list) {
          unawaited(p.maglis.toggleVideo());
        }
        room.settle();
        expect(Devices.showing, hasLength(16));
        for (final p in list.skip(1)) {
          unawaited(p.net.dispose());
          room.phones.remove(p.id);
        }
        room.settle(1000);
        expect(Devices.showing, hasLength(1), reason: 'only the own picture');
      });
    });
  });

  testWidgets('the camera button says when there is no camera', (tester) async {
    final platform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = null; // Widget tests insist on it.
    addTearDown(() => debugDefaultTargetPlatformOverride = platform);
    final maglis = MaglisController.instance;
    final net = CameraNetwork();
    maglis.showSessionForTesting(
      MaglisActiveSession(
        roomCode: '12345',
        localPeerId: 'me',
        net: net,
        page: 1,
        cursor: (surah: 1, ayah: 1, word: null),
      ),
    );
    addTearDown(() => maglis.showSessionForTesting(null));
    await tester.pumpWidget(
      MaterialApp(
        // Without a Scaffold, like the room.
        home: Builder(
          builder: (context) => GestureDetector(
            onTap: () => unawaited(toggleVideoOrTell(context)),
            child: const ColoredBox(color: Colors.white),
          ),
        ),
      ),
    );
    final notice = find.text(appL10n.prejoinCameraBlocked);
    for (int i = 0; i < 2; i++) {
      await tester.tap(find.byType(GestureDetector));
      await tester.pump(const Duration(seconds: 1));
      expect(notice, findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 3));
    expect(notice, findsNothing);
    net.works = true;
    for (int i = 0; i < 2; i++) {
      await tester.tap(find.byType(GestureDetector));
      await tester.pump();
      expect(net.isVideoOn, i == 0);
      expect(notice, findsNothing);
    }
  });

  group('minimized', () {
    /// Only once all have met: a real start waits for the phone's audio.
    void on(
      TargetPlatform platform,
      void Function(Room room, List<Phone> phones) body,
    ) => simulate((room) {
      final phones = room.join(2, host: 'a');
      final before = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = platform;
      try {
        body(room, phones);
        // What waits for the phone's audio must not reach into the next test.
        unawaited(MaglisPlatform.resetAudio());
        room.settle(4000);
      } finally {
        debugDefaultTargetPlatformOverride = before;
      }
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      final isAndroid = platform == TargetPlatform.android;

      test('on ${platform.name} the camera pauses and comes back', () {
        on(platform, (room, phones) {
          final [a, b] = phones;
          final life = MaglisLifecycle(maglis: a.maglis);
          unawaited(a.maglis.toggleVideo());
          room.settle();

          life.onPaused();
          room.settle(1000);
          expect(b.sees(a), isNotNull, reason: 'only a quick system sheet');
          room.settle(1000);
          expect(b.sees(a), isNull);
          expect(Devices.capturing, isEmpty);
          expect(a.maglis.isMicMuted, isAndroid);

          life.onResumed();
          room.settle(1000);
          expect(b.sees(a), sent(a, camera));
          expect(sent(a, camera), isNotNull);
          expect(a.maglis.isMicMuted, isFalse);
          expect(a.connections.single.isHeard, isTrue);
          life.dispose();
        });
      });

      test('on ${platform.name} a camera that was off stays off', () {
        on(platform, (room, phones) {
          final [a, _] = phones;
          final life = MaglisLifecycle(maglis: a.maglis)..onPaused();
          room.settle(2000);
          life.onResumed();
          room.settle(1000);
          expect(a.maglis.isVideoOn, isFalse);
          expect(Devices.cameraRequests, isEmpty);
          life.dispose();
        });
      });
    }

    test('a phone that is not allowed to use the camera says so', () {
      on(TargetPlatform.android, (room, phones) {
        final [a, b] = phones;
        Devices.allows = 0;
        bool? isOn;
        unawaited(a.maglis.toggleVideo().then((v) => isOn = v));
        room.settle();
        expect(isOn, isFalse);
        expect(b.maglis.participants.last.videoOn, isFalse);
        expect(Devices.cameraRequests, isEmpty);
      });
    });

    test('muted by the host meanwhile, one returns muted', () {
      on(TargetPlatform.android, (room, phones) {
        final [a, b] = phones;
        final life = MaglisLifecycle(maglis: b.maglis)..onPaused();
        room.settle(2000);
        a.maglis.muteAllParticipants();
        room.settle();
        life.onResumed();
        room.settle(1000);
        expect(b.maglis.isMicMuted, isTrue);
        life.dispose();
      });
    });

    test('while the camera is still opening, it stays off until then', () {
      on(TargetPlatform.android, (room, phones) {
        final [a, b] = phones;
        final life = MaglisLifecycle(maglis: a.maglis);
        final gate = Devices.cameraGate = Completer();
        unawaited(a.maglis.toggleVideo());
        life.onPaused();
        room.settle(2000);
        gate.complete();
        room.settle();
        expect(Devices.capturing, isEmpty);
        life.onResumed();
        room.settle(1000);
        expect(b.sees(a), sent(a, camera));
        expect(sent(a, camera), isNotNull);
        life.dispose();
      });
    });
  });

  group('names, chat and the host', () {
    MaglisPeerMeta? metaOf(Phone viewer, Phone other) =>
        viewer.session.peerMetas[other.id];

    test('everyone knows about everyone, also through somebody else', () {
      simulate((room) {
        final a = room.add('a'), b = room.add('b', isHost: true);
        room.settle(3000);
        a.maglis.toggleHandRaise();
        room.settle();
        final c = Phone(room, 'c');
        room.phones['c'] = c;
        room.cut(a, c); // These two never get a direct connection.
        unawaited(c.net.start());
        room.settle(20000);
        c.maglis.toggleHandRaise();
        room.settle(1000);
        expect(metaOf(c, a)?.handRaised, isTrue);
        expect(metaOf(a, c)?.handRaised, isTrue);
        expect(metaOf(c, b)?.isHost, isTrue);
      });
    });

    test('a status that two pass on to each other comes to rest', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        // Both believe that the other one has no connection to a.
        for (final (one, other) in [(b, 'c'), (c, 'b')]) {
          one.net.sendTo(
            other,
            MaglisPacket(
              type: MaglisPacketType.ping,
              senderId: one.id,
              peers: const [],
            ),
          );
        }
        room.settle(2);
        room.messages = 0;
        a.maglis.toggleHandRaise();
        room.settle(200);
        expect(room.messages, lessThan(12));
        expect(metaOf(b, a)?.handRaised, isTrue);
        expect(metaOf(c, a)?.handRaised, isTrue);
      });
    });

    test('others see that a muted reciter is heard, and muted again', () {
      simulate((room) {
        final [a, b] = room.join(2);
        a.maglis.setMicMuted(true);
        room.settle();
        expect(metaOf(b, a)?.micMuted, isTrue);
        a.record(2, 1);
        room.settle();
        expect(metaOf(b, a)?.micMuted, isFalse);
        a.stop();
        room.settle();
        expect(metaOf(b, a)?.micMuted, isTrue);
        a.record(2, 1);
        room.settle(1000);
        b.record(2, 1);
        room.settle();
        expect(metaOf(b, a)?.micMuted, isTrue, reason: 'b took over');
      });
    });

    test('a clock that is set back does not silence the news', () {
      simulate((room) {
        final [a, b] = room.join(2);
        a.maglis.toggleHandRaise();
        room.settle();
        room.clockShift = -3600 * 1000;
        a.maglis.toggleHandRaise();
        room.settle();
        expect(metaOf(b, a)?.handRaised, isFalse);
      });
    });

    test('messages written during a cut arrive, once and in order', () {
      for (final seconds in [2, 10, 35, 120]) {
        simulate((room) {
          final [a, b] = room.join(2);
          a.maglis.sendChatMessage('0');
          room.settle();
          room.cut(a, b);
          for (int i = 1; i <= 4; i++) {
            room.settle(seconds * 250);
            a.maglis.sendChatMessage('$i');
            b.maglis.sendChatMessage('$i');
          }
          room.heal(a, b);
          room.settle(20000);
          List<String> heard(Phone p) => [
            for (final m in p.maglis.chatMessages)
              if (!m.isLocal) m.text,
          ];
          expect(heard(b), ['0', '1', '2', '3', '4'], reason: '$seconds s');
          expect(heard(a), ['1', '2', '3', '4'], reason: '$seconds s');
        });
      }
    });

    test('a newcomer does not get what was said before', () {
      simulate((room) {
        final a = room.add('a');
        room.add('b');
        room.settle(3000);
        a.maglis.sendChatMessage('before');
        room.settle(1000);
        final c = room.add('c');
        room.settle(5000);
        expect(c.maglis.chatMessages, isEmpty);
        a.maglis.sendChatMessage('after');
        room.settle();
        expect(c.maglis.chatMessages.single.text, 'after');
      });
    });

    test('only the host can mute all, and nobody loses a recitation', () {
      simulate((room) {
        final [a, b, c] = room.join(3, host: 'a');
        b.maglis.muteAllParticipants();
        room.settle();
        expect(c.maglis.isMicMuted, isFalse);
        c.record(2, 1);
        room.settle();
        a.maglis.muteAllParticipants();
        room.settle();
        expect(a.maglis.isMicMuted, isFalse);
        expect(b.maglis.isMicMuted, isTrue);
        expect(b.maglis.isMutedByHost, isTrue);
        expect(c.maglis.isMicMuted, isFalse, reason: 'still reciting');
        c.stop();
        room.settle();
        expect(c.maglis.isMicMuted, isTrue);
        expect(metaOf(a, c)?.micMuted, isTrue);
        b.maglis.setMicMuted(false);
        expect(b.maglis.isMutedByHost, isFalse);
      });
    });

    test('nobody turns the page of the one who recites', () {
      simulate((room) {
        final [a, b, c] = room.join(3);
        final pages = {'b': <int>[], 'c': <int>[]};
        for (final p in [b, c]) {
          p.maglis.onSyncMushafUI = (page, _, _) => pages[p.id]!.add(page);
        }
        b.record(2, 1);
        room.settle();
        pages['c']!.clear();
        a.maglis.syncPageToRoom(page: 300, surah: 18, ayah: 60);
        room.settle();
        expect(pages, {
          'b': <int>[],
          'c': [300],
        });
      });
    });

    test('the end of the meeting reaches one who is cut off', () {
      simulate((room) {
        final [a, b] = room.join(2, host: 'a');
        room.cut(a, b);
        room.settle(8000);
        bool hasEnded = false;
        b.maglis.onSessionEnded = () => hasEnded = true;
        unawaited(a.maglis.endMeetingForAll());
        room.settle(1000);
        expect(hasEnded, isTrue);
      });
    });

    test('one who seemed gone hears at once that somebody recites', () {
      simulate((room) {
        final [a, b] = room.join(2);
        b.goOffline();
        room.settle(60000);
        expect([a.left, b.left], [
          ['b'],
          ['a'],
        ]);
        b.online = true; // This very moment, with no connection yet.
        a.record(2, 1);
        room.settle(20);
        expect(a.linked, 0);
        expect(b.session.activeReciterId, 'a');
        room.settle(3000);
        expect([a.linked, b.linked], [1, 1], reason: 'and they meet again');
      });
    });
  });
}
