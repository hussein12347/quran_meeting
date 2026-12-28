import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fake_async/fake_async.dart'; // ignore: depend_on_referenced_packages
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:quran_tarteel/quran_tarteel.dart' as rq;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/app/maglis_broadcaster.dart';
import 'package:the_great_quran/core/highlighting_controller.dart';
import 'package:the_great_quran/engine/recitation_engine.dart' show WordJudged;
import 'package:the_great_quran/maglis/maglis_controller.dart';
import 'package:the_great_quran/maglis/maglis_network.dart';
import 'package:the_great_quran/maglis/maglis_packet.dart';
import 'package:the_great_quran/maglis/network/maglis_signal.dart';
import 'package:the_great_quran/maglis/network/maglis_video.dart';

/// Simulated phones on a simulated internet, on a fake clock. Everything of
/// Maglis is real except WebRTC itself and the relays, which are replaced by
/// models that keep their rules: descriptions must match, a cut path is noticed
/// only after 5 s, a new network address needs an ICE restart, data sent into a
/// cut arrives later unless the connection was closed, and voice and pictures
/// flow only on lines that both sides agreed on.

const correct = rq.WordEvaluationVerdict.correct;
const warning = rq.WordEvaluationVerdict.tajweedWarning;
const skipped = rq.WordEvaluationVerdict.skipped;

final repo = rq.QuranRepository();

Future<void> setUpSimulator() async {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  SharedPreferences.setMockInitialValues({});
  // Phone audio routing waits on streams that never answer on a fake clock.
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  await repo.loadAsset();
  QuranWordId.load(repo);
  // Platform plugins do not exist here: answer at once instead of never.
  messenger.allMessagesHandler = (channel, handler, message) async {
    const codec = StandardMethodCodec();
    // Events of each renderer: nobody sends any.
    if (channel.startsWith('FlutterWebRTC/')) {
      return codec.encodeSuccessEnvelope(null);
    }
    if (channel == 'flutter.baseflow.com/permissions/methods') {
      final asked = codec.decodeMethodCall(message).arguments;
      return codec.encodeSuccessEnvelope(
        asked is! List
            ? null
            : {for (final permission in asked) permission: Devices.allows},
      );
    }
    if (channel != 'FlutterWebRTC.Method') return handler?.call(message);
    try {
      final call = codec.decodeMethodCall(message);
      final answer = await Devices.answer(
        call.method,
        call.arguments as Map? ?? const {},
      );
      return codec.encodeSuccessEnvelope(answer);
    } on PlatformException catch (e) {
      return codec.encodeErrorEnvelope(code: e.code, message: e.message);
    }
  };
}

/// The camera, the screen and the renderers of all phones together.
abstract final class Devices {
  static int _count = 0;
  static bool cameraWorks = true;

  /// Opening the camera, a renderer or the screen takes until these complete.
  static Completer<void>? cameraGate, rendererGate, screenGate, stopGate;

  /// Tracks of cameras and screens that are capturing right now.
  static final Set<String> capturing = {};

  /// What the person answers when a phone asks: 1 is yes, 0 is no.
  static int allows = 1;

  /// Renderers that exist, and those that have something to show. On a fake
  /// clock none is ever disposed: that waits for the real one.
  static final Set<int> renderers = {}, showing = {};

  /// What was asked for, for tests that look at the details.
  static final List<Map> cameraRequests = [], screenRequests = [];
  static bool _knowsScreens = false;

  static void reset() {
    cameraWorks = true;
    cameraGate = rendererGate = screenGate = stopGate = null;
    capturing.clear();
    allows = 1;
    renderers.clear();
    showing.clear();
    cameraRequests.clear();
    screenRequests.clear();
    _knowsScreens = false;
  }

  static Map<String, dynamic> _stream(String kind, String name) => {
    'streamId': 'stream-$name',
    'audioTracks': [
      if (kind == 'audio')
        {'id': name, 'label': name, 'kind': kind, 'enabled': true},
    ],
    'videoTracks': [
      if (kind == 'video')
        {
          'id': name,
          'label': name,
          'kind': kind,
          'enabled': true,
          'settings': {'deviceId': 'camera1'},
        },
    ],
  };

  static Future<Object?> answer(String method, Map arguments) async {
    switch (method) {
      case 'getSources':
        return {
          'sources': [
            {'deviceId': 'mic', 'label': 'mic', 'kind': 'audioinput'},
            for (final id in ['camera1', 'camera2'])
              {'deviceId': id, 'label': id, 'kind': 'videoinput'},
          ],
        };
      case 'getUserMedia':
        final constraints = arguments['constraints'] as Map;
        if (constraints['video'] == false) {
          await Room.microphoneGate?.future;
          if (Room.microphoneWorks) return _stream('audio', 'mic');
          throw PlatformException(code: 'denied', message: 'no microphone');
        }
        cameraRequests.add(constraints);
        await cameraGate?.future;
        if (!cameraWorks) {
          throw PlatformException(code: 'denied', message: 'no camera');
        }
        final name = 'camera${++_count}';
        capturing.add(name);
        return _stream('video', name);
      case 'getDesktopSources':
        _knowsScreens = true;
        return {
          'sources': [
            {
              'id': '7',
              'name': 'Screen 1',
              'type': 'screen',
              'thumbnailSize': {'width': 1, 'height': 1},
            },
          ],
        };
      case 'getDisplayMedia':
        final constraints = arguments['constraints'] as Map;
        screenRequests.add(constraints);
        await screenGate?.future;
        // As the Windows library does it.
        final id = (constraints['video'] as Map)['deviceId']?['exact'];
        if (!_knowsScreens || id != '7') {
          throw PlatformException(code: 'x', message: 'source not found!');
        }
        final name = 'screen${++_count}';
        capturing.add(name);
        return _stream('video', name);
      case 'trackDispose':
        await stopGate?.future;
        capturing.remove(arguments['trackId']);
        return null;
      case 'createLocalMediaStream':
        return {'streamId': 'name${++_count}'};
      case 'createVideoRenderer':
        final id = ++_count;
        await rendererGate?.future;
        renderers.add(id);
        return {'textureId': id};
      case 'videoRendererSetSrcObject':
        final id = arguments['textureId'] as int;
        arguments['streamId'] == '' ? showing.remove(id) : showing.add(id);
        return null;
      case 'videoRendererDispose':
        renderers.remove(arguments['textureId']);
        return null;
      default:
        return null;
    }
  }
}

class Room {
  static bool microphoneWorks = true;

  /// Opening the microphone takes until this completes.
  static Completer<void>? microphoneGate;

  final FakeAsync async;
  final Random random;
  final Map<String, Phone> phones = {};
  final Set<String> _cut = {};

  /// Signaling: how often it loses or repeats a message, and how slow it is.
  double loss = 0, repeats = 0;
  int minDelay = 5, maxDelay = 5;

  /// Whether the relays carry claims too, besides introducing people.
  bool floorSignals = true;

  /// What somebody turned the clock of the devices by, in milliseconds.
  int clockShift = 0;

  /// One-way delay of the direct links.
  int linkDelay = 1;
  int messages = 0, bytes = 0, signals = 0;

  Room(this.async, {int seed = 1}) : random = Random(seed);

  Phone add(
    String id, {
    bool Function(String type)? loses,
    bool isHost = false,
  }) {
    final phone = phones[id] = Phone(this, id, isHost: isHost);
    phone.signaling.loses = loses;
    unawaited(phone.net.start());
    async.flushMicrotasks();
    return phone;
  }

  List<Phone> join(int count, {String? host}) {
    final list = [
      for (final id in ['a', 'b', 'c', 'd'].take(count))
        add(id, isHost: id == host),
    ];
    settle(3000);
    for (final phone in list) {
      expect(phone.linked, count - 1, reason: 'everyone meets everyone');
    }
    messages = bytes = signals = 0;
    for (final phone in list) {
      phone.signaling.sent.clear();
    }
    return list;
  }

  void settle([int ms = 40]) => async.elapse(Duration(milliseconds: ms));

  static String _key(String a, String b) => (([a, b])..sort()).join();
  void cut(Phone a, Phone b) => _cut.add(_key(a.id, b.id));
  void heal(Phone a, Phone b) => _cut.remove(_key(a.id, b.id));
  bool isOpen(Phone a, Phone b) =>
      a.online && b.online && !_cut.contains(_key(a.id, b.id));

  void signalTo(
    String to, {
    required String from,
    required String type,
    Map<String, dynamic> data = const {},
  }) => phones[to]!.signaling.onSignal?.call(
    MaglisSignal(type: type, senderId: from, targetId: to, data: data),
  );

  void close() {
    for (final phone in phones.values) {
      phone.broadcaster.reset();
      unawaited(phone.net.dispose());
    }
    settle(1000);
  }
}

/// Runs [body] in a room on a fake clock that starts at a real date.
void simulate(void Function(Room room) body, {int seed = 1}) {
  fakeAsync((async) {
    Room.microphoneWorks = true;
    Room.microphoneGate = null;
    Devices.reset();
    final room = Room(async, seed: seed);
    MaglisController.now = () =>
        async.getClock(DateTime(2026, 12)).now().millisecondsSinceEpoch +
        room.clockShift;
    try {
      body(room);
    } finally {
      room.close();
    }
  });
}

class Phone {
  final Room room;
  final String id;
  final HighlightingController ctrl = HighlightingController();
  final List<FakeConnection> connections = [];
  late final FakeSignaling signaling = FakeSignaling(this);
  late final MaglisNetworkEngine net;
  late final MaglisActiveSession session;
  late final MaglisController maglis;
  late final MaglisBroadcaster broadcaster;
  bool online = true;

  /// Changing what a connection sends takes until this completes.
  Completer<void>? trackGate;

  /// An app of before hosts could decide who is in the room.
  bool obeysHost = true;

  /// Whether a connection does what it is told about how much to send.
  bool obeysLimits = true;

  /// Without them it still has to work for voice.
  bool hasPictures = true;

  /// Counts address changes: a connection made on an old one cannot carry on.
  int address = 0;
  int stopped = 0, joined = 0;
  final List<String> left = [];

  Phone(this.room, this.id, {bool isHost = false}) {
    net = MaglisNetworkEngine(
      localPeerId: id,
      signaling: signaling,
      openConnection: () async {
        final pc = FakeConnection(this);
        connections.add(pc);
        return pc;
      },
      onBuildSnapshot: () => maglis.buildSnapshotForTesting(),
      onPacket: (packet) {
        if (!obeysHost && packet.peerMeta?.gate != null) return;
        maglis.handlePacketForTesting(packet);
      },
      onChanged: () => maglis.networkChangedForTesting(),
      onPeerConnected: (id) => maglis.peerConnectedForTesting(id),
      onParticipantJoined: () {
        joined++;
        maglis.peerJoinedForTesting();
      },
      onParticipantLeft: (id) {
        left.add(id);
        maglis.peerLeftForTesting(id);
      },
    );
    session = MaglisActiveSession(
      roomCode: '12345',
      localPeerId: id,
      net: net,
      page: 1,
      cursor: (surah: 1, ayah: 1, word: null),
      isHost: isHost,
    );
    maglis = MaglisController.forTesting(session)
      ..onGetJudgedWords = ctrl.judgedWords
      ..onRemoteRecitationProgress = ctrl.applyPacket
      // Same steps as RecitationOrchestrator.
      ..onRemoteFloorClaimed = (surah, ayah) {
        broadcaster.flush();
        ctrl.setCoordinate(
          surah,
          ayah,
          preserveOtherSurahStates: true,
          clearTargetSurah: false,
        );
        stopped++;
      };
    broadcaster = MaglisBroadcaster(ctrl, repo, maglis);
  }

  /// What this phone's user is shown as [kind] of [other]: the track that is
  /// being captured there, 'frozen' for a picture that gets nothing new, or
  /// null for no picture at all.
  String? sees(Phone other, [MaglisPicture kind = MaglisPicture.camera]) {
    final person = maglis.participants
        .where((p) => p.id == other.id)
        .firstOrNull;
    if (person == null) return null;
    final (isShown, renderer) = switch (kind) {
      MaglisPicture.camera => (person.hasVideoFrame, person.renderer),
      MaglisPicture.screen => (person.hasScreenFrame, person.screenRenderer),
    };
    if (!isShown) return null;
    final stream = renderer!.srcObject!;
    for (final connection in connections) {
      for (final line in connection._lines) {
        if (line.received?.id != stream.id) continue;
        if (connection._isPausedFor(line)) return 'frozen';
        final track = connection._incoming(line)?.id;
        return Devices.capturing.contains(track) ? track : 'frozen';
      }
    }
    return 'frozen';
  }

  /// Direct links that really work, in both directions.
  int get linked => connections.where((c) => c.isUsable).length;

  void goOffline() {
    online = false;
    signaling.dropped();
  }

  void goOnline({bool newAddress = false}) {
    online = true;
    if (newAddress) {
      address++;
      net.retryConnections();
    }
    signaling.reopened();
  }

  void record(int surah, int ayah) {
    ctrl.startRecordingAt(surah, ayah);
    unawaited(maglis.claimFloor(surah: surah, ayah: ayah));
  }

  void say(
    int s,
    int a,
    int w, {
    rq.WordEvaluationVerdict verdict = correct,
    List<rq.ReciterError>? errors,
    bool isFinishing = false,
  }) {
    if (!isFinishing) {
      final last = w + 1 >= repo.getVerse(s, a).wordCount;
      ctrl.applyPageAnchor(
        surah: s,
        ayah: last ? a + 1 : a,
        wordInAyah: last ? 0 : w + 1,
      );
    }
    broadcaster.judge(
      WordJudged(
        surah: s,
        ayah: a,
        wordInAyah: w,
        verdict: verdict,
        tajweedErrors: errors,
      ),
      isFinishing: isFinishing,
    );
  }

  void sayAyah(int s, int a) {
    for (int w = 0; w < repo.getVerse(s, a).wordCount; w++) {
      say(s, a, w);
    }
  }

  void stop() {
    broadcaster.flush();
    maglis.releaseFloor();
  }

  int? get lead {
    final (s, a) = ctrl.recitationCoordinate;
    return ctrl.getLeadWordIndex(
      surah: s,
      ayah: a ?? 0,
      totalWords: 999,
      isRecording: maglis.isLocalReciting,
    );
  }

  Map<int, rq.WordEvaluationVerdict> get marks => {
    for (final w in ctrl.judgedWords())
      QuranWordId.of(w.surah, w.ayah, w.wordInAyah): w.verdict,
  };

  List<rq.ReciterError>? errorsAt(int s, int a, int w) => ctrl
      .judgedWords()
      .where((x) => x.surah == s && x.ayah == a && x.wordInAyah == w)
      .firstOrNull
      ?.tajweedErrors;
}

/// The public relays plus the reserve one, with the rules of MaglisRelayFleet:
/// what is not sealed for its readers counts for nothing, except from people who
/// are not known yet.
class FakeSignaling implements MaglisSignaling {
  final Phone phone;
  final Map<String, (String, String?, List<String>?, String)> _waiting = {};

  /// The types of what this phone sent since the room was complete.
  final List<String> sent = [];
  final Map<String, int> _onReserve = {};

  /// Messages this phone sends are lost while this returns true.
  bool Function(String type)? loses;

  /// This network blocks every public relay.
  bool blocked = false;

  /// The reserve is down, too.
  bool reserveBlocked = false;

  /// What this phone cost on the reserve.
  int reserveOpens = 0, reserveMessages = 0;
  bool _reserve = false;
  bool _isPausing = false;
  int? _announcedAt;
  bool _closed = false;

  @override
  void Function(MaglisSignal signal)? onSignal;
  @override
  void Function()? onConnected;

  /// Somebody else who only calls themselves by the ID of this phone. All they
  /// can do is what needs no key.
  bool isCopy = false;

  FakeSignaling(this.phone);
  Room get room => phone.room;
  bool get _public => phone.online && !blocked && !_closed;
  bool get _onReserveNow =>
      _reserve && phone.online && !reserveBlocked && !_closed;

  @override
  bool get hasReserve => _onReserveNow;
  @override
  void openReserve() {
    if (_reserve || _closed) return;
    _isPausing = !phone.online || reserveBlocked;
    if (_isPausing) return;
    _reserve = true;
    _announcedAt = null;
    reserveOpens++;
    Timer(const Duration(milliseconds: 5), () => onConnected?.call());
  }

  @override
  Future<bool> connect() async {
    if (!_public) openReserve();
    return _public || _onReserveNow;
  }

  @override
  Future<void> send(
    String type, {
    String? targetId,
    Iterable<String>? members,
    Map<String, dynamic> data = const {},
  }) async {
    if (_closed) return;
    final readers = targetId == null ? members?.toList() : [targetId];
    if (readers == null) {
      expect(['beacon', 'join_probe'], contains(type), reason: 'not sealed');
    } else if (readers.isEmpty) {
      return;
    }
    if (isCopy && readers != null) return;
    sent.add(type);
    final json = jsonEncode(data);
    if (!_public && !_onReserveNow) {
      _waiting['$type $targetId'] = (type, targetId, members?.toList(), json);
      return;
    }
    room.signals++;
    final viaReserve = _onReserveNow && _needsReserve(type, targetId);
    if (viaReserve) reserveMessages++;
    if (viaReserve && type == 'beacon') _announcedAt = _now;
    if (loses?.call(type) ?? false) return;
    if (type == 'packet' && !room.floorSignals) return;
    for (final other in List.of(room.phones.values)) {
      if (other == phone || !(readers?.contains(other.id) ?? true)) continue;
      if (readers != null && other.signaling.isCopy) continue;
      final copies = room.random.nextDouble() < room.repeats ? 2 : 1;
      for (int i = 0; i < copies; i++) {
        if (room.random.nextDouble() < room.loss) continue;
        final delay =
            room.minDelay +
            room.random.nextInt(room.maxDelay - room.minDelay + 1);
        final isPublic = _public;
        Timer(Duration(milliseconds: delay), () {
          final to = other.signaling;
          if (isPublic && to._public) {
            to._onReserve.remove(phone.id);
          } else if (viaReserve && to._onReserveNow) {
            to._onReserve[phone.id] = to._now;
          } else {
            return;
          }
          to.onSignal?.call(
            MaglisSignal(
              type: type,
              senderId: phone.id,
              targetId: targetId,
              data: jsonDecode(json) as Map<String, dynamic>,
            ),
          );
        });
      }
    }
  }

  /// Nobody can write another name in it than their own, nor read what is for
  /// somebody else. That the real ones keep this is tested with them.
  @override
  Future<Uint8List?> seal(MaglisSignal signal) async => utf8.encode(
    jsonEncode({
      ...signal.toJson(),
      'from': phone.id,
      'to': signal.targetId,
    }),
  );

  @override
  Future<MaglisSignal?> unseal(String from, Uint8List box) async {
    final m = jsonDecode(utf8.decode(box)) as Map<String, dynamic>;
    if (m['from'] != from || m['to'] != phone.id) return null;
    return MaglisSignal.fromJson(m, from: from, to: phone.id);
  }

  int get _now => room.async.elapsed.inMilliseconds;

  bool _needsReserve(String type, String? targetId) {
    if (targetId != null) return !_public || _onReserve.containsKey(targetId);
    final isUsed = !_public || _onReserve.values.any((t) => _now - t <= 125000);
    if (type != 'beacon') return isUsed;
    final last = _announcedAt;
    return last == null || isUsed && _now - last >= 300000;
  }

  void dropped() {}

  /// No way left to introduce anybody.
  void cutAll() => blocked = reserveBlocked = true;
  void restoreAll() {
    blocked = reserveBlocked = false;
    reopened();
  }

  void reopened() {
    if (_isPausing && !_public) openReserve();
    _isPausing = false;
    _announcedAt = null;
    if (!_public && !_onReserveNow) return;
    final waiting = List.of(_waiting.values);
    _waiting.clear();
    for (final (type, target, members, json) in waiting) {
      send(
        type,
        targetId: target,
        members: members,
        data: jsonDecode(json) as Map<String, dynamic>,
      );
    }
    onConnected?.call();
  }

  @override
  void check() {}
  @override
  void networkChanged() => reopened();
  @override
  void dispose() => _closed = true;
}

/// Follows the rules of a real RTCPeerConnection closely enough that wrong
/// negotiation fails here as it would on a phone.
class FakeConnection implements RTCPeerConnection {
  static int _count = 0;

  final Phone phone;
  final int key = ++_count;
  final List<FakeLine> _lines = [];
  int _mids = 0;
  Map<String, dynamic>? _local, _remote;
  String? _localSdp;
  FakeConnection? _other;
  FakeChannel? channel;
  int _ice = 0;
  bool _restart = false;
  bool _awaitingAnswer = false;
  bool closed = false;
  int _address = 0;
  final Set<int> _remoteCandidates = {};
  RTCIceConnectionState _state = RTCIceConnectionState.RTCIceConnectionStateNew;
  Timer? _watch;

  FakeConnection(this.phone);
  Room get room => phone.room;

  @override
  void Function(RTCIceCandidate)? onIceCandidate;
  @override
  void Function(RTCIceConnectionState)? onIceConnectionState;
  @override
  void Function(RTCDataChannel)? onDataChannel;
  @override
  void Function(RTCTrackEvent)? onTrack;

  bool get isUp =>
      _state == RTCIceConnectionState.RTCIceConnectionStateConnected;

  /// Both ends connected to each other over a working path, with data.
  bool get isUsable =>
      isUp &&
      !closed &&
      (_other?.isUp ?? false) &&
      !_other!.closed &&
      _pathOpen &&
      channel?.state == RTCDataChannelState.RTCDataChannelOpen;

  String get describe =>
      '$key->${_other?.key} ${_other?.phone.id} ${_state.name.substring(21)} ${channel?.state.name.substring(14)} ice $_ice address $_address';

  bool get _pathOpen =>
      _other != null &&
      room.isOpen(phone, _other!.phone) &&
      _address == phone.address &&
      _other!._address == _other!.phone.address;

  /// The track the other side sends on [line], as far as both agreed on it.
  MediaStreamTrack? _incoming(FakeLine line) {
    final other = _other;
    if (!isUsable || other == null || !line.agreed.receives) return null;
    return other._lines
        .where((l) => l.mid == line.mid && l.agreed.sends)
        .firstOrNull
        ?.sender
        .track;
  }

  /// Whether the other side sends nothing on [line] for now.
  bool _isPausedFor(FakeLine line) =>
      _other?._lines
          .where((l) => l.mid == line.mid)
          .firstOrNull
          ?.sender
          .isPaused ??
      false;

  FakeConnection? get other => _other;
  String midOf(String kind) => _lines.firstWhere((l) => l.kind == kind).mid;

  FakeSender senderOf(String kind, [int index = 0]) =>
      _lines.where((l) => l.kind == kind).elementAt(index).sender;

  /// Whether the other side can hear this one.
  bool get isHeard =>
      isUsable &&
      _other!._lines.any(
        (l) =>
            l.kind == 'audio' &&
            _other!._incoming(l) != null &&
            !_other!._isPausedFor(l),
      );

  /// Written like a real one, so what reads and changes it works on the same.
  RTCSessionDescription _describe(
    String type, {
    Map<String, dynamic>? answers,
  }) => RTCSessionDescription(
    [
      'v=0',
      's=${jsonEncode({
        'key': key,
        'ice': _ice,
        'type': type,
        if (answers != null) 'to': [answers['key'], answers['ice']],
      })}',
      for (final line in _lines) ...[
        'm=${line.kind} 9 UDP/TLS/RTP/SAVPF 96',
        'a=mid:${line.mid}',
        'a=${(type == 'offer' ? line.direction : line.answer).name}',
        if (line.direction.sends)
          'a=msid:${line.sender.streams.firstOrNull ?? '-'} ${line.sender.senderId}',
      ],
      '',
    ].join('\r\n'),
    type,
  );

  static Map<String, dynamic> _read(String sdp) {
    final sections = sdp.split(RegExp(r'^m=', multiLine: true));
    String? of(String section, String pattern) =>
        RegExp(pattern, multiLine: true).firstMatch(section)?[1];
    return {
      ...jsonDecode(of(sections[0], r'^s=(.*?)\r?$')!) as Map<String, dynamic>,
      'lines': [
        for (final section in sections.skip(1))
          (
            kind: section.split(' ').first,
            mid: of(section, r'^a=mid:(\S+)')!,
            direction: TransceiverDirection.values.byName(
              of(section, r'^a=(SendRecv|SendOnly|RecvOnly|Inactive)')!,
            ),
            stream: of(section, r'^a=msid:(\S+)'),
          ),
      ],
    };
  }

  @override
  Future<RTCSessionDescription> createOffer([
    Map<String, dynamic> constraints = const {},
  ]) async {
    _check();
    if (_restart || _ice == 0) _ice++;
    _restart = false;
    for (final kind in ['audio', 'video']) {
      final name = '${kind[0].toUpperCase()}${kind.substring(1)}';
      final wants = (constraints['mandatory'] as Map?)?['OfferToReceive$name'];
      if (wants == true && !_lines.any((l) => l.kind == kind)) {
        _lines.add(FakeLine(this, kind, TransceiverDirection.RecvOnly));
      }
    }
    for (final line in _lines) {
      line.mid = line.mid.isEmpty ? '${_mids++}' : line.mid;
    }
    return _describe('offer');
  }

  @override
  Future<RTCSessionDescription> createAnswer([
    Map<String, dynamic> constraints = const {},
  ]) async {
    _check();
    if (_remote == null || _awaitingAnswer) throw 'no offer to answer';
    if (_ice != _remote!['ice']) _ice = _remote!['ice'] as int;
    return _describe('answer', answers: _remote);
  }

  @override
  Future<void> setLocalDescription(RTCSessionDescription description) async {
    _check();
    _local = _read(description.sdp!);
    _localSdp = description.sdp;
    _awaitingAnswer = description.type == 'offer';
    if (!_awaitingAnswer) {
      for (final line in _lines) {
        line.agreed = line.answer;
      }
    }
    _address = phone.address;
    final ice = _ice;
    // Addresses are found bit by bit.
    for (final delay in [2, 60, 300]) {
      Timer(Duration(milliseconds: delay), () {
        if (closed || ice != _ice) return;
        onIceCandidate?.call(
          RTCIceCandidate('candidate:$key udp $ice $delay typ host', '0', 0),
        );
      });
    }
    _tryConnect();
  }

  @override
  Future<void> setRemoteDescription(RTCSessionDescription description) async {
    _check();
    final sdp = _read(description.sdp!);
    if (description.type == 'offer') {
      if (_awaitingAnswer) throw 'offer while waiting for an answer';
    } else {
      if (!_awaitingAnswer) throw 'unexpected answer';
      final to = sdp['to'] as List;
      if (to[0] != key || to[1] != _ice) throw 'answer to another offer';
      _awaitingAnswer = false;
    }
    if (_remote != null && _remote!['key'] != sdp['key']) {
      throw 'fingerprint changed';
    }
    _remote = sdp;
    _applyLines(sdp['lines'] as List<RemoteLine>, description.type!);
    _tryConnect();
  }

  void _applyLines(List<RemoteLine> theirs, String type) {
    final arrived = <FakeLine>[];
    for (final remote in theirs) {
      final line =
          _lines.where((l) => l.mid == remote.mid).firstOrNull ??
          // Only one made for a track of ours may take an offered line.
          _lines
              .where(
                (l) => l.mid.isEmpty && l.isOfTrack && l.kind == remote.kind,
              )
              .firstOrNull ??
          FakeLine(this, remote.kind, TransceiverDirection.RecvOnly);
      if (!_lines.contains(line)) _lines.add(line);
      if (type == 'answer' && line.kind != remote.kind) throw 'lines mixed up';
      line
        ..mid = remote.mid
        ..offered = remote.direction;
      if (type == 'answer') line.agreed = line.answer;
      final isReceiving = remote.direction.sends && line.direction.receives;
      if (isReceiving && line.received == null) {
        line.received = FakeStream(remote.stream, 'remote$key', line);
        arrived.add(line);
      } else if (!isReceiving) {
        line.received = null;
      }
    }
    for (final line in arrived) {
      onTrack?.call(
        RTCTrackEvent(
          streams: [if (line.received!.id != '-') line.received!],
          track: FakeTrack(line.kind),
          transceiver: line,
        ),
      );
    }
  }

  @override
  Future<RTCSessionDescription?> getLocalDescription() async {
    _check();
    return _local == null ? null : RTCSessionDescription(_localSdp, '');
  }

  @override
  Future<void> addCandidate(RTCIceCandidate candidate) async {
    _check();
    if (_remote == null) throw 'candidate before the remote description';
    final parts = candidate.candidate!.split(' ');
    if (parts[0] != 'candidate:${_remote!['key']}') throw 'foreign candidate';
    _remoteCandidates.add(int.parse(parts[2]));
    _tryConnect();
  }

  @override
  Future<void> restartIce() async => _restart = true;

  void _tryConnect() {
    if (closed || _remote == null || _local == null || _awaitingAnswer) return;
    for (final other in room.phones.values.expand((p) => p.connections)) {
      if (other.key == _remote!['key']) _other = other;
    }
    final other = _other;
    if (other == null ||
        other._remote?['key'] != key ||
        other._awaitingAnswer) {
      return;
    }
    if (_ice != other._ice) return;
    // One side's addresses are enough, as in reality.
    if (!_remoteCandidates.contains(_ice) &&
        !other._remoteCandidates.contains(_ice)) {
      return;
    }
    Timer(const Duration(milliseconds: 50), () {
      if (closed || other.closed || _ice != other._ice || !_pathOpen) return;
      other._other = this;
      for (final side in [this, other]) {
        side._become(RTCIceConnectionState.RTCIceConnectionStateConnected);
      }
      _openChannel(other);
      other._openChannel(this);
      _flush();
      other._flush();
    });
  }

  void _become(RTCIceConnectionState state) {
    if (closed) return;
    _watch ??= Timer.periodic(const Duration(seconds: 1), (_) => _check1s());
    if (_state == state) return;
    _state = state;
    onIceConnectionState?.call(state);
  }

  int _secondsCut = 0;
  void _check1s() {
    final alive = _pathOpen && !_other!.closed;
    _secondsCut = alive ? 0 : _secondsCut + 1;
    if (_secondsCut == 5) {
      _become(RTCIceConnectionState.RTCIceConnectionStateDisconnected);
    } else if (_secondsCut == 25) {
      _become(RTCIceConnectionState.RTCIceConnectionStateFailed);
    } else if (alive &&
        _state == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
      _become(RTCIceConnectionState.RTCIceConnectionStateConnected);
    }
    if (alive) _flush();
  }

  @override
  Future<RTCDataChannel> createDataChannel(
    String label,
    RTCDataChannelInit init,
  ) async => channel = FakeChannel(this);

  void _openChannel(FakeConnection other) {
    if (channel == null && other.channel != null) {
      channel = FakeChannel(this)
        ..state = RTCDataChannelState.RTCDataChannelOpen;
      onDataChannel?.call(channel!);
    } else {
      channel?.become(RTCDataChannelState.RTCDataChannelOpen);
    }
  }

  /// Reliable and ordered: what could not be delivered yet goes out now.
  void _flush() {
    final from = channel, to = _other?.channel;
    if (from == null || to == null || !_pathOpen) return;
    final data = List.of(from.unsent);
    from.unsent.clear();
    for (final bytes in data) {
      Timer(Duration(milliseconds: room.linkDelay), () {
        if (_other!.closed) return;
        to.onMessage?.call(RTCDataChannelMessage.fromBinary(bytes));
      });
    }
  }

  @override
  Future<List<RTCRtpSender>> getSenders() async => [
    for (final line in _lines) line.sender,
  ];

  @override
  Future<List<RTCRtpTransceiver>> getTransceivers() async {
    _check();
    return List.of(_lines);
  }

  @override
  Future<RTCRtpSender> addTrack(
    MediaStreamTrack track, [
    MediaStream? stream,
  ]) async {
    _check();
    final line =
        _lines
                  .where((l) => l.kind == track.kind && !l.sender.wasUsed)
                  .firstOrNull ??
              FakeLine(this, track.kind!, TransceiverDirection.SendRecv)
          ..isOfTrack = true;
    if (!_lines.contains(line)) _lines.add(line);
    line.direction = TransceiverDirection.SendRecv;
    line.sender
      ..track = track
      ..streams = [?stream?.id];
    return line.sender;
  }

  @override
  Future<bool> removeTrack(RTCRtpSender sender) async {
    _check();
    final line = _lines.firstWhere((l) => l.sender == sender);
    line.sender.track = null;
    line.direction = TransceiverDirection.RecvOnly;
    return true;
  }

  @override
  Future<RTCRtpTransceiver> addTransceiver({
    MediaStreamTrack? track,
    RTCRtpMediaType? kind,
    RTCRtpTransceiverInit? init,
  }) async {
    _check();
    if (!phone.hasPictures) throw 'no video on this phone';
    final line = FakeLine(
      this,
      track?.kind ??
          (kind == RTCRtpMediaType.RTCRtpMediaTypeVideo ? 'video' : 'audio'),
      init?.direction ?? TransceiverDirection.SendRecv,
    );
    line.sender
      ..track = track
      ..streams = [for (final s in init?.streams ?? const []) s.id];
    _lines.add(line);
    return line;
  }

  /// What the next look at the statistics finds.
  List<StatsReport> stats = [];

  /// How often somebody looked, and what an answer waits for.
  int statsAsked = 0;
  Completer<void>? statsGate;
  @override
  Future<List<StatsReport>> getStats([MediaStreamTrack? track]) async {
    statsAsked++;
    await statsGate?.future;
    return stats;
  }

  void _check() {
    if (closed) throw 'connection is closed';
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    _watch?.cancel();
    final other = _other;
    if (other != null && _pathOpen) {
      Timer(const Duration(milliseconds: 20), () {
        if (!other.closed) {
          other.channel?.become(RTCDataChannelState.RTCDataChannelClosed);
        }
      });
    }
  }

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

typedef RemoteLine = ({
  String kind,
  String mid,
  TransceiverDirection direction,
  String? stream,
});

extension on TransceiverDirection {
  bool get sends =>
      this == TransceiverDirection.SendRecv ||
      this == TransceiverDirection.SendOnly;
  bool get receives =>
      this == TransceiverDirection.SendRecv ||
      this == TransceiverDirection.RecvOnly;
}

/// One m= line: what is sent and received on it.
class FakeLine implements RTCRtpTransceiver {
  final FakeConnection connection;
  final String kind;
  @override
  late final FakeSender sender = FakeSender(this);
  @override
  String mid = '';
  TransceiverDirection direction;

  /// What the other side wants, seen from there.
  TransceiverDirection offered = TransceiverDirection.Inactive;

  /// What really flows.
  TransceiverDirection agreed = TransceiverDirection.Inactive;
  bool isOfTrack = false;
  FakeStream? received;

  FakeLine(this.connection, this.kind, this.direction);

  TransceiverDirection get answer {
    final sends = direction.sends && offered.receives;
    final receives = direction.receives && offered.sends;
    if (sends && receives) return TransceiverDirection.SendRecv;
    if (sends) return TransceiverDirection.SendOnly;
    if (receives) return TransceiverDirection.RecvOnly;
    return TransceiverDirection.Inactive;
  }

  @override
  Future<void> setDirection(TransceiverDirection value) async {
    connection._check();
    direction = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeSender implements RTCRtpSender {
  static int _count = 0;
  final FakeLine line;
  @override
  final String senderId = 'sender${++_count}';
  MediaStreamTrack? _track;
  bool wasUsed = false;
  List<String> streams = [];
  FakeSender(this.line);

  /// What it was last told, as far as it obeyed.
  RTCRtpParameters _parameters = RTCRtpParameters(
    encodings: [RTCRtpEncoding()],
  );
  RTCRtpEncoding get limits => _parameters.encodings!.single;
  bool get isPaused => !limits.active;

  /// A copy, as from the real ones: changing it changes nothing yet.
  @override
  RTCRtpParameters get parameters => _copy(_parameters);

  static RTCRtpParameters _copy(RTCRtpParameters p) => RTCRtpParameters(
    degradationPreference: p.degradationPreference,
    encodings: [
      for (final e in p.encodings!)
        RTCRtpEncoding(
          active: e.active,
          maxBitrate: e.maxBitrate,
          maxFramerate: e.maxFramerate,
          scaleResolutionDownBy: e.scaleResolutionDownBy,
        ),
    ],
  );

  @override
  MediaStreamTrack? get track => _track;
  set track(MediaStreamTrack? value) {
    _track = value;
    wasUsed = wasUsed || value != null;
  }

  @override
  Future<void> replaceTrack(MediaStreamTrack? track) async {
    line.connection._check();
    if (track != null && track.kind != line.kind) throw 'wrong kind of track';
    await line.connection.phone.trackGate?.future;
    this.track = track;
  }

  @override
  Future<void> setStreams(List<MediaStream> streams) async =>
      this.streams = [for (final s in streams) s.id];
  @override
  Future<bool> setParameters(RTCRtpParameters parameters) async {
    if (!line.connection.phone.obeysLimits) return false;
    _parameters = _copy(parameters);
    return true;
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeTrack implements MediaStreamTrack {
  static int _count = 0;
  @override
  final String id = 'received${++_count}';
  @override
  final String kind;
  @override
  bool enabled = true;
  FakeTrack(this.kind);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Unique for each connection, as the real ones are together with their owner.
class FakeStream extends MediaStream {
  static int _count = 0;
  final FakeLine line;
  FakeStream(String? name, String owner, this.line)
    : super(name == '-' ? '-' : '$name#${++_count}', owner);
  @override
  bool get active => true;
  @override
  List<MediaStreamTrack> getTracks() => const [];
  @override
  List<MediaStreamTrack> getAudioTracks() => const [];
  @override
  List<MediaStreamTrack> getVideoTracks() => const [];
  @override
  Future<void> addTrack(_, {bool addToNative = true}) async {}
  @override
  Future<void> removeTrack(_, {bool removeFromNative = true}) async {}
  @override
  Future<void> getMediaTracks() async {}
}

class FakeChannel implements RTCDataChannel {
  final FakeConnection connection;
  final List<Uint8List> unsent = [];
  FakeChannel(this.connection);

  @override
  RTCDataChannelState state = RTCDataChannelState.RTCDataChannelConnecting;
  @override
  void Function(RTCDataChannelMessage)? onMessage;
  @override
  void Function(RTCDataChannelState)? onDataChannelState;
  @override
  void Function(int)? onBufferedAmountLow;
  @override
  int? bufferedAmountLowThreshold;
  @override
  int get bufferedAmount => unsent.fold(0, (sum, b) => sum + b.length);

  void become(RTCDataChannelState next) {
    if (state == next) return;
    state = next;
    onDataChannelState?.call(next);
  }

  @override
  Future<void> send(RTCDataChannelMessage message) async {
    if (state != RTCDataChannelState.RTCDataChannelOpen) throw 'not open';
    connection.room
      ..messages += 1
      ..bytes += message.binary.length;
    unsent.add(message.binary);
    connection._flush();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
