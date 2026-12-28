import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'maglis_packet.dart';
import 'network/maglis_audio.dart';
import 'network/maglis_config.dart';
import 'network/maglis_link.dart';
import 'network/maglis_platform.dart';
import 'network/maglis_signal.dart';
import 'network/maglis_video.dart';

/// One meeting: who is in it, and how packets and voice reach them.
///
/// Every participant has a direct [MaglisLink] to every other one. The
/// [MaglisSignaling] only introduces them; whatever cannot travel directly is
/// passed on by a participant both sides are linked with. They cannot read or
/// change it: who said something is always certain. Knows nothing about the
/// Mushaf: it moves [MaglisPacket]s and reports who joined and left.
class MaglisNetworkEngine {
  static const int maxRemotePeers = 3;
  static const Duration _beatInterval = Duration(seconds: 4);

  /// Beats of complete silence before somebody counts as gone (28 s), or later
  /// while others still reach them (40 s). They are welcomed back whenever they
  /// return.
  static const int _goneAfter = 7, _surelyGoneAfter = 10;

  /// Beats of silence before a newcomer may take their place (20 s).
  static const int _replaceableAfter = 5;

  /// Looks at how loud we are, without any sound, until we count as silent
  /// (4 s), and how loud a sound has to be. Well below any speech.
  static const int _silentAfter = 9;
  static const double _audible = 0.006;

  /// How long somebody is muted before their voice stops being sent, so that
  /// pressing the button twice costs nothing.
  static const Duration _silenceDelay = Duration(seconds: 2);

  final String localPeerId;
  final MaglisPacket Function() onBuildSnapshot;
  final void Function(MaglisPacket packet) onPacket;

  /// Somebody's connection came up, went down or needs attention.
  final VoidCallback onChanged;
  final VoidCallback? onParticipantJoined;
  final void Function(String peerId)? onParticipantLeft;

  /// They can hear us now and may not know anything about us yet. Told again
  /// when something could have been missed.
  final void Function(String peerId)? onPeerConnected;

  final MaglisSignaling _signaling;
  final Future<RTCPeerConnection> Function() _openConnection;
  final MaglisAudio _audio = MaglisAudio();
  late final MaglisVideo _video;

  final Map<String, MaglisLink> _links = {};

  /// Who passes on what we send to somebody without a direct link.
  final Map<String, String> _friends = {};

  /// Said goodbye. Whoever returns does so under a new ID.
  final Set<String> _departed = {};

  /// Fell silent without a goodbye. They may still be in the meeting, so what
  /// nobody may miss goes to them, too.
  final Set<String> _lost = {};
  static const int _mostLost = 8;
  final Map<String, int> _lastSeq = {};
  final Map<String, int> _lastMetaTs = {};
  final Set<String> _seenExtKeys = {};
  final Set<Timer> _timers = {};
  Timer? _beatTimer;
  Timer? _networkTimer;
  Timer? _reconnectTimer;
  Timer? _silenceTimer;
  bool _isVoicePaused = false;

  /// The microphone is open, but nobody speaks into it.
  bool _isVoiceIdle = false;
  int _looks = 0;
  int _lastSound = 0;
  int _looksAtBeat = 0;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  List<ConnectivityResult> _connectivity = const [];
  String? _activeReciterId;
  int _beats = 0;

  /// Until this beat we call out often: somebody may be looking for us.
  int _callsUntil = _callingTime;
  static const int _callingTime = 30;
  int _beatsUnguarded = 0;
  bool _disposed = false;
  bool _isCameraAsked = false;
  Future<void>? _closing;

  MaglisNetworkEngine({
    required this.localPeerId,
    required this.onBuildSnapshot,
    required this.onPacket,
    required this.onChanged,
    this.onParticipantJoined,
    this.onParticipantLeft,
    this.onPeerConnected,
    required MaglisSignaling signaling,
    Future<RTCPeerConnection> Function()? openConnection,
  })  : _signaling = signaling,
        _openConnection = openConnection ??
            (() => createPeerConnection(MaglisConfig.rtc)) {
    _video = MaglisVideo(onChanged: onChanged, onLost: _sendPicture);
    _audio
      ..onSilenceChanged = _followSilence
      ..onMicrophoneReplaced = _sendMicrophone;
  }

  /// Whether somebody new may come in. Everyone may if this is not set.
  bool Function(String id)? mayEnter;

  /// Whether we were told who may. One who has just come does not know yet, and
  /// their welcome counts for nobody who waits at the door.
  bool Function()? knowsDoor;

  /// Somebody who may not is at the door. [isInside]: their app is in the room
  /// already, where nobody answers it.
  void Function(String id, String name, {required bool isInside})? onKnock;

  /// Somebody who wants to join says their name, before they are here.
  void Function(String id, String name)? onNamed;

  /// Somebody in the meeting told us alone something.
  void Function(String id, Map<String, dynamic> data)? onWhisper;

  int get participantCount => _links.length + 1;
  List<String> get remotePeerIds => List.unmodifiable(_links.keys);
  bool isPeerConnected(String id) => _links[id]?.isUp ?? false;
  bool get isMicMuted => _audio.isMuted;
  bool get isVideoOn => _video.isVideoOn;
  bool get isFrontCamera => _video.isFrontCamera;
  bool get isScreenSharing => _video.isScreenSharing;
  bool get isScreenShareSupported => _video.isScreenShareSupported;
  MaglisVideo get video => _video;

  /// Those whose connection has no room for our pictures right now.
  List<String> get picturesHeldBack => [
        for (final link in _links.values)
          if (link.holdsPicturesBack) link.peerId,
      ];

  /// Somebody cannot be reached directly despite several attempts.
  bool get hasTrouble => _links.values.any((link) => link.isStuck);

  static bool hasConnectivityResult(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  // ── Joining and leaving ───────────────────────────────────────────────────

  /// Throws when no signaling relay can be reached.
  Future<void> start({bool isMuted = false}) async {
    // Before the microphone opens, so not even a moment of it is heard.
    _audio.isMuted = isMuted;
    await _within(8, () async {
      await MaglisPlatform.initAudio();
      unawaited(MaglisPlatform.startBackgroundCallService());
      await _openMicrophone();
    });
    unawaited(MaglisPlatform.applyPreferredSpeaker());
    if (!kIsWeb) await _within(2, _watchConnectivity);
    if (_disposed) return;

    _signaling.onSignal = _onSignal;
    final isConnected = await _signaling.connect();
    unawaited(MaglisConfig.refresh(isUrgent: !isConnected));
    if (!isConnected) {
      throw const SocketException('No Maglis signaling relay reachable');
    }
    if (_disposed) return;
    _signaling.onConnected = _reconnect;
    _beatTimer = Timer.periodic(_beatInterval, (_) => _beat());
    await _signaling.send('beacon');
  }

  /// A device does not always answer: its audio system can be busy, or WebRTC
  /// silent about a connection the other side closes at the same moment.
  /// Joining and leaving go on without it; the work itself is not cut off.
  static Future<void> _within(int seconds, Future<void> Function() work) =>
      work().timeout(Duration(seconds: seconds), onTimeout: () {});

  /// Tells the others at once that we are gone, without waiting for anything.
  void sayGoodbye() {
    final goodbye =
        MaglisPacket(type: MaglisPacketType.leave, senderId: localPeerId)
            .pack();
    for (final link in _links.values) {
      link.send(goodbye);
    }
  }

  Future<void> dispose() => _closing ??= _close();

  Future<void> _close() async {
    _disposed = true;
    _beatTimer?.cancel();
    _networkTimer?.cancel();
    _reconnectTimer?.cancel();
    _silenceTimer?.cancel();
    for (final timer in _timers) {
      timer.cancel();
    }
    unawaited(_connectivitySub?.cancel());
    unawaited(MaglisPlatform.stopBackgroundCallService());

    sayGoodbye();
    try {
      await _signaling.send('leave', members: _members);
      // Lets the goodbye leave the device before the connections close.
      await Future<void>.delayed(const Duration(milliseconds: 80));
    } catch (_) {}
    _signaling.dispose();
    await _within(3, () async {
      // None waits for another: a camera can take long to answer.
      await Future.wait([
        _audio.dispose(),
        _video.dispose(),
        for (final link in _links.values) link.close(),
      ]);
    });
    _links.clear();
  }

  /// Returns null when the room is full or they already said goodbye.
  MaglisLink? _admit(String id, {bool connect = true}) {
    final known = _links[id];
    if (known != null) return known;
    if (_disposed ||
        id.isEmpty ||
        id == localPeerId ||
        _departed.contains(id) ||
        !_lets(id)) {
      return null;
    }
    if (_isFull) return null;
    if (_links.length >= maxRemotePeers) {
      _remove(_links.values.firstWhere(_isReplaceable).peerId);
    }
    _lost.remove(id);
    final link = _links[id] = MaglisLink(
      peerId: id,
      offers: localPeerId.compareTo(id) < 0,
      openConnection: _openConnection,
      microphone: () {
        if (_audio.microphone == null) unawaited(_openMicrophone());
        return _audio.microphone;
      },
      picture: _video.streamOf,
      signal: (type, data) => _signalTo(id, type, data),
      onChanged: _onLinkChanged,
      onMissed: _greet,
      onMessage: _onMessage,
      onVoice: (link, event) => _audio.addVoice(link.peerId, event),
      onPicture: (link, kind, stream) {
        if (_links[link.peerId] != link) return;
        _video.addRemote(link.peerId, kind, stream);
      },
      onClosed: (link) {
        if (_links[link.peerId] == link) _video.dropRemote(link.peerId);
      },
      onGateMoved: onChanged,
    )
      ..maxBitrate = _voiceBitrate
      ..isVoicePaused = _isVoicePaused;
    if (connect) link.retry();
    onParticipantJoined?.call();
    onChanged();
    return link;
  }

  static bool _isReplaceable(MaglisLink link) =>
      !link.isUp && link.quiet >= _replaceableAfter;

  bool get _isFull =>
      _links.length >= maxRemotePeers && !_links.values.any(_isReplaceable);

  void _remove(String id) {
    final link = _links.remove(id);
    if (link == null) return;
    _audio.removeVoice(id);
    _video.removePeer(id);
    _friends.remove(id);
    // Whoever never told us anything was only a name.
    if (_lastMetaTs.remove(id) != null && !_departed.contains(id)) {
      _callsUntil = _beats + _callingTime;
      _lost.add(id);
      if (_lost.length > _mostLost) _lost.remove(_lost.first);
    }
    unawaited(link.close());
    _findFriends(); // They may have been one.
    onParticipantLeft?.call(id);
    onChanged();
  }

  bool _lets(String id) => mayEnter?.call(id) ?? true;

  /// Closes the connection to somebody for good.
  void expel(String id) => _onGoodbye(id);

  /// Tells somebody at the door that they have to wait.
  void keepWaiting(String id) =>
      unawaited(_signaling.send('join_wait', targetId: id));

  /// Tells somebody at the door whether they may come in.
  void answerKnock(
    String id, {
    required bool isWelcome,
    required bool isInside,
  }) {
    unawaited(isWelcome
        ? _signaling.send('join_ack', targetId: id, data: const {'ok': 1})
        : _signaling
            .send('join_reject', targetId: id, data: const {'why': 'host'}));
    if (isWelcome && isInside) _admit(id);
  }

  void _onGoodbye(String id) {
    _departed.add(id);
    _lost.remove(id);
    _remove(id);
  }

  // ── Keeping everyone connected ────────────────────────────────────────────

  void _beat() {
    _beats++;
    _ping();
    for (final link in List.of(_links.values)) {
      link.beat();
      final limit =
          _friendOf(link.peerId) == null ? _goneAfter : _surelyGoneAfter;
      if (!link.isUp && link.quiet >= limit) _remove(link.peerId);
    }
    // Nobody listens in the background: better too good than too bad.
    if (_looks == _looksAtBeat) _setVoiceIdle(false);
    _looksAtBeat = _looks;
    _watchReserve();
    // Every 12 s for the first two minutes, when a room can still form in
    // separate pairs, and after somebody fell silent. Later only for rooms that fell apart: newcomers announce
    // themselves, and relays block whoever talks too much.
    final every = _beats <= _callsUntil ? 3 : (_links.isEmpty ? 15 : 75);
    if (!_isFull && (_beats % every == 0 || _beats <= 2)) {
      unawaited(_signaling.send('beacon'));
    }
  }

  /// One listener on the reserve relay per room is enough: whoever was here
  /// first, or the lowest ID once they left.
  void _watchReserve() {
    if (_signaling.hasReserve) return;
    final up = _links.values.where((link) => link.isUp);
    _beatsUnguarded =
        up.any((link) => link.hasReserve) ? 0 : _beatsUnguarded + 1;
    if (_beatsUnguarded >= 2 &&
        up.every((link) => localPeerId.compareTo(link.peerId) < 0)) {
      _signaling.openReserve();
    }
  }

  /// Also tells every peer who we are linked with, so the mesh completes
  /// itself, and they know whom we can pass something on to.
  void _ping() {
    final up = [for (final link in _links.values) if (link.isUp) link.peerId];
    for (final id in up) {
      _links[id]!.send(MaglisPacket(
        type: MaglisPacketType.ping,
        senderId: localPeerId,
        peers: [for (final other in up) if (other != id) other],
        hasReserve: _signaling.hasReserve,
      ).pack());
    }
  }

  void _onLinkChanged(MaglisLink link) {
    if (_disposed) return;
    if (link.isUp) {
      _greet(link);
      // Repeated in case the first one was sent before they were listening.
      _after(const Duration(milliseconds: 350), () => _greet(link));
      unawaited(MaglisPlatform.applyPreferredSpeaker());
    }
    _ping();
    _findFriends();
    onChanged();
  }

  /// Several relays usually come back within the same moment.
  void _reconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(milliseconds: 300), () {
      // Nobody is missing in a full room, and a stranger should not hear it.
      if (!_isFull || _links.values.any((link) => !link.isUp)) {
        unawaited(_signaling.send('beacon'));
      }
      _retryLinks();
    });
  }

  /// The device moved to another network: every link needs new addresses.
  void networkChanged() {
    if (_disposed) return;
    _signaling.networkChanged();
    for (final link in _links.values) {
      link.networkChanged();
    }
  }

  /// Retries every link that is down right now.
  void retryConnections() {
    _signaling.check();
    _retryLinks();
  }

  void _retryLinks() {
    for (final link in _links.values) {
      link.retry();
    }
  }

  Future<void> _watchConnectivity() async {
    try {
      _connectivity = await Connectivity().checkConnectivity();
      if (_disposed) return;
      _connectivitySub = Connectivity().onConnectivityChanged.listen((now) {
        final online = hasConnectivityResult(now);
        final changed = !setEquals(_connectivity.toSet(), now.toSet());
        _connectivity = now;
        if (!changed || !online) return;
        _networkTimer?.cancel();
        _networkTimer = Timer(
          const Duration(milliseconds: 650),
          networkChanged,
        );
      });
    } catch (_) {} // Not every platform reports this; links recover anyway.
  }

  void _after(Duration delay, VoidCallback action) {
    late final Timer timer;
    timer = Timer(delay, () {
      _timers.remove(timer);
      action();
    });
    _timers.add(timer);
  }

  // ── Signals ───────────────────────────────────────────────────────────────

  /// Through somebody linked with both of us if possible: that is faster than
  /// any relay and costs none. A link that stays down tries both ways.
  Future<void> _signalTo(
      String id, String type, Map<String, dynamic> data) async {
    final friend = _friendOf(id);
    if (friend != null) await _sendThrough(friend, id, type, data);
    if (friend == null || (_links[id]?.isStuck ?? true)) {
      await _signaling.send(type, targetId: id, data: data);
    }
  }

  /// The same one as long as they can, so that everything arrives in order.
  MaglisLink? _friendOf(String id) {
    bool canHelp(MaglisLink link) => link.isUp && link.sees.contains(id);
    final known = _links[_friends[id]];
    if (known != null && canHelp(known)) return known;
    return _links.values.where(canHelp).firstOrNull;
  }

  Future<void> _sendThrough(MaglisLink friend, String id, String type,
      Map<String, dynamic> data) async {
    final box = await _signaling.seal(MaglisSignal(
        type: type, senderId: localPeerId, targetId: id, data: data));
    if (box == null) return;
    friend.send(MaglisPacket(
      type: MaglisPacketType.sealed,
      senderId: localPeerId,
      sealed: (from: localPeerId, to: id, box: box),
    ).pack());
  }

  /// Somebody we cannot reach directly may have missed what was on its way to
  /// them, or not know us yet: they hear everything again whenever another
  /// friend starts to pass it on.
  void _findFriends() {
    for (final link in List.of(_links.values)) {
      final id = link.peerId, before = _friends[id];
      final friend = link.isUp ? null : _friendOf(id)?.peerId;
      if (friend == before) continue;
      if (friend == null) {
        _friends.remove(id);
      } else {
        _friends[id] = friend;
        _tellEverything(link);
      }
    }
  }

  /// What a friend brings: something for us, or from them to somebody else.
  /// Nothing travels further than that.
  Future<void> _onSealed(
      MaglisLink friend, MaglisSealed sealed, Uint8List bytes) async {
    if (sealed.to != localPeerId) {
      if (sealed.from == friend.peerId) _links[sealed.to]?.send(bytes);
      return;
    }
    final signal = await _signaling.unseal(sealed.from, sealed.box);
    if (signal != null) _onSignal(signal);
  }

  void _onSignal(MaglisSignal signal) {
    final id = signal.senderId;
    if (_disposed || _departed.contains(id)) return;
    switch (signal.type) {
      case 'leave':
        _onGoodbye(id);
      case 'join_probe':
        final name = '${signal.data['n'] ?? ''}';
        onNamed?.call(id, name);
        _answerProbe(id, name);
      // Knowing the code is not enough to be heard.
      case _ when !_links.containsKey(id) && !_lets(id):
        const knocks = {'beacon', 'offer', 'reconnect_request'};
        if (knocks.contains(signal.type) && !_isFull) {
          onKnock?.call(id, '', isInside: true);
        }
      case 'whisper':
        if (_links.containsKey(id)) onWhisper?.call(id, signal.data);
      case 'beacon':
        // Anybody can send one in any name, so it is no sign of life.
        final known = _links[id];
        known == null ? _admit(id) : known.retry();
      case 'packet' || 'reconnect_request' || 'offer' || 'answer' || 'ice_batch':
        final isNew = !_links.containsKey(id);
        final link = _admit(id, connect: signal.type != 'offer');
        if (link == null) return;
        link.quiet = 0;
        if (signal.type == 'packet') {
          final packet = _packetIn(signal);
          if (packet != null) _onPacket(packet);
        } else if (!isNew || signal.type != 'reconnect_request') {
          link.onSignal(signal.type, signal.data);
        }
    }
  }

  /// Tells one person something the others must not hear. It can arrive twice:
  /// directly, and by signaling in case the direct link is about to break.
  void whisper(String id, Map<String, dynamic> data) {
    final link = _links[id];
    if (_disposed || link == null) return;
    if (link.isUp) unawaited(_sendThrough(link, id, 'whisper', data));
    unawaited(_signalTo(id, 'whisper', data));
  }

  static Map<String, dynamic> _asData(Uint8List packet) =>
      {'p': base64Encode(packet)};

  static MaglisPacket? _packetIn(MaglisSignal signal) {
    try {
      return MaglisPacket.unpack(base64Decode(signal.data['p'] as String),
          from: signal.senderId);
    } catch (_) {
      return null;
    }
  }

  /// Someone asks whether they can join. "Full" goes out at once; "welcome"
  /// waits a moment while others are here, in case one of them knows better.
  void _answerProbe(String id, String name) {
    void answer() {
      if (_disposed) return;
      if (_isFull) {
        unawaited(_signaling.send('join_reject', targetId: id));
      } else if (_lets(id)) {
        unawaited(_signaling.send('join_ack', targetId: id, data: {
          if (knowsDoor?.call() ?? false) 'ok': 1,
        }));
      } else {
        onKnock?.call(id, name, isInside: false);
      }
    }

    _links.isEmpty || _isFull
        ? answer()
        : _after(const Duration(milliseconds: 250), answer);
  }

  // ── Packets ───────────────────────────────────────────────────────────────

  void sendPacket(MaglisPacket packet) {
    if (!_disposed) _sendToAll(packet);
  }

  /// What nobody may miss also travels over signaling: claims and releases, so
  /// whoever is reciting stops at once even while the direct link is down, and
  /// the end of the meeting.
  void sendFloor(MaglisPacket packet) {
    if (_disposed) return;
    sendPacket(packet);
    unawaited(_signaling.send('packet',
        members: _members, data: _asData(packet.pack())));
  }

  List<String> get _members => [..._links.keys, ..._lost];

  void sendTo(String peerId, MaglisPacket packet) {
    final link = _links[peerId];
    if (link != null && !_disposed) _send(link, packet.pack());
  }

  void _sendToAll(MaglisPacket packet) {
    final bytes = packet.pack();
    for (final link in _links.values) {
      _send(link, bytes);
    }
  }

  void _send(MaglisLink link, Uint8List bytes) {
    link.send(bytes);
    if (link.isUp) return;
    final friend = _friendOf(link.peerId);
    if (friend == null) return;
    unawaited(_sendThrough(friend, link.peerId, 'packet', _asData(bytes)));
  }

  void _greet(MaglisLink link) {
    if (link.isUp) _tellEverything(link);
  }

  void _tellEverything(MaglisLink link) {
    if (_disposed || _links[link.peerId] != link) return;
    _send(link, onBuildSnapshot().pack());
    onPeerConnected?.call(link.peerId);
  }

  void _onMessage(MaglisLink link, Uint8List bytes) {
    final packet = MaglisPacket.unpack(bytes, from: link.peerId);
    if (packet == null || _disposed) return;
    link.quiet = 0;
    // The first two are only about the direct link itself.
    if (packet.type == MaglisPacketType.ping) {
      _onPing(link, packet);
    } else if (packet.type == MaglisPacketType.leave) {
      _onGoodbye(link.peerId);
    } else if (packet.sealed case final sealed?) {
      unawaited(_onSealed(link, sealed, bytes));
    } else {
      _onPacket(packet);
    }
  }

  void _onPing(MaglisLink link, MaglisPacket ping) {
    link
      ..hasReserve = ping.hasReserve
      ..sees = ping.peers.toSet();
    link.sees.forEach(_admit);
    _findFriends();
  }

  void _onPacket(MaglisPacket packet) {
    final sender = packet.senderId;
    if (sender == localPeerId || _departed.contains(sender)) return;
    // The same packet can arrive directly, through a friend and by signaling.
    switch (packet.type) {
      case MaglisPacketType.recitationUpdate:
        if (packet.seq <= (_lastSeq[sender] ?? -1)) return;
        _lastSeq[sender] = packet.seq;
      case MaglisPacketType.snapshot:
        if (packet.seq > (_lastSeq[sender] ?? -1)) {
          _lastSeq[sender] = packet.seq;
        }
      case MaglisPacketType.ext:
        if (packet.extType == MaglisExtType.peerMeta) {
          if (packet.ts <= (_lastMetaTs[sender] ?? 0)) return;
          _lastMetaTs[sender] = packet.ts;
          if (packet.peerMeta case final meta?) {
            _video.setRemoteOn(
              sender,
              camera: meta.videoOn,
              screen: meta.screenSharing,
            );
            final needs = meta.needs[localPeerId] ?? MaglisPeerMeta.everything;
            _links[sender]
                ?.showsPictures(camera: needs.camera, screen: needs.screen);
          }
        } else {
          final key = '$sender:${packet.extType?.index}:${packet.ts}:${packet.chat?.id ?? ''}';
          if (!_seenExtKeys.add(key)) return;
          if (_seenExtKeys.length > 256) {
            _seenExtKeys.remove(_seenExtKeys.first);
          }
        }
      default:
        break;
    }
    onPacket(packet);
  }

  // ── Voice and pictures ────────────────────────────────────────────────────

  void setMicMuted(bool muted) {
    _audio.isMuted = muted;
    if (!muted && _audio.microphone == null) unawaited(_openMicrophone());
  }

  /// Whether there is any voice to measure: somebody is connected.
  bool get hearsVoices => !_disposed && _links.values.any((link) => link.isUp);

  /// Tells how loud each voice is right now, from 0 to 1 and ours included, as
  /// soon as its connection answers. None waits for another.
  void measureVoices(void Function(String id, double level) onLevel) {
    _looks++;
    for (final link in _links.values) {
      unawaited(link.measureVoices().then((voices) {
        if (_disposed || _links[link.peerId] != link) return;
        if (voices.theirs case final level?) onLevel(link.peerId, level);
        // It is measured before it is silenced.
        if (voices.ours case final level? when !_audio.isSilent) {
          if (level >= _audible) _lastSound = _looks;
          _setVoiceIdle(_looks - _lastSound >= _silentAfter);
          onLevel(localPeerId, level);
        }
      }));
    }
  }

  /// Returns whether the camera is on now.
  Future<bool> setVideoEnabled(bool enabled) async {
    if (_disposed) return false;
    _isCameraAsked = enabled;
    if (!enabled) {
      final closed = _video.closeCamera();
      _sendPicture(MaglisPicture.camera);
      await closed;
    } else if (await MaglisPlatform.requestCameraPermission() &&
        _isCameraAsked &&
        !_disposed) {
      await _video.openCamera();
      _sendPicture(MaglisPicture.camera);
    }
    return _video.isVideoOn;
  }

  Future<bool> flipCamera() async {
    final isFlipped = await _video.flipCamera();
    _sendPicture(MaglisPicture.camera);
    return isFlipped;
  }

  /// Returns whether the screen is shared now.
  Future<bool> startScreenShare() async {
    if (_disposed || !await _video.startScreenShare()) return false;
    _sendPicture(MaglisPicture.screen);
    return true;
  }

  Future<void> stopScreenShare() async {
    final stopped = _video.stopScreenShare();
    _sendPicture(MaglisPicture.screen);
    await stopped;
  }

  void _sendPicture(MaglisPicture kind) {
    for (final link in _links.values) {
      link.sendPicture(kind);
    }
  }

  /// Links made before it was open get their voice then.
  Future<void> _openMicrophone() async {
    if (await _audio.openMicrophone() == null || _disposed) return;
    unawaited(_sendMicrophone());
  }

  Future<void> _sendMicrophone() =>
      Future.wait([for (final link in _links.values) link.addMicrophone()]);

  /// Whoever is muted sends nothing, and is heard at once when they speak.
  void _followSilence() {
    _silenceTimer?.cancel();
    if (!_audio.isSilent) {
      _lastSound = _looks;
      _setVoiceIdle(false);
      _pauseVoice(false);
    } else if (!_disposed && MaglisPlatform.canPauseVoice) {
      _silenceTimer = Timer(_silenceDelay, () => _pauseVoice(true));
    }
  }

  void _pauseVoice(bool isPaused) {
    _isVoicePaused = isPaused;
    for (final link in _links.values) {
      link.isVoicePaused = isPaused;
    }
  }

  /// Without cameras, voice is nearly all of the traffic: only who recites needs
  /// full Tajweed quality, whatever the pauses between the Ayahs, and everyone
  /// else talks at clear speech quality.
  int get _voiceBitrate => switch (_activeReciterId) {
        final id? when id == localPeerId => MaglisVoiceRate.reciter,
        _ when _isVoiceIdle => MaglisVoiceRate.silent,
        null => MaglisVoiceRate.talker,
        _ => MaglisVoiceRate.listener,
      };

  void _setVoiceIdle(bool isIdle) {
    if (_isVoiceIdle == isIdle) return;
    _isVoiceIdle = isIdle;
    _applyVoiceBitrate();
  }

  void _applyVoiceBitrate() {
    for (final link in _links.values) {
      link.maxBitrate = _voiceBitrate;
    }
  }

  void updateActiveFloor(String? activeReciterId) {
    if (_activeReciterId == activeReciterId) return;
    _activeReciterId = activeReciterId;
    _audio.isReciting = activeReciterId == localPeerId;
    _applyVoiceBitrate();
    unawaited(MaglisPlatform.applyPreferredSpeaker());
  }
}
