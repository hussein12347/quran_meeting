import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'maglis_media_helper.dart';
import 'maglis_speaking.dart';
import 'maglis_video.dart';

/// The direct WebRTC connection to one participant: voice, one line for each
/// [MaglisPicture], and one ordered and reliable DataChannel.
///
/// The picture lines are agreed on from the start, even while nobody shows
/// anything. Switching a camera or screen on or off only changes what is sent
/// on its line, so it needs no new offer that could get lost.
///
/// Only the lower peer ID makes offers, so two offers never cross. Every signal
/// names its connection (`s`) and the offer inside it (`r`), so lost, late and
/// repeated signals are harmless. While the link is down one timer keeps
/// trying, without giving up: it repeats an unanswered offer, then restarts
/// ICE, then rebuilds the connection. The answering side asks for the same with
/// `reconnect_request`.
class MaglisLink {
  final String peerId;
  final bool offers;
  final Future<RTCPeerConnection> Function() openConnection;
  final MediaStream? Function() microphone;

  /// What we show right now, if anything.
  final MediaStream? Function(MaglisPicture kind)? picture;
  final Future<void> Function(String type, Map<String, dynamic> data) signal;
  final void Function(MaglisLink link) onChanged;

  /// The channel has room again after messages had to be skipped.
  final void Function(MaglisLink link) onMissed;
  final void Function(MaglisLink link, Uint8List bytes) onMessage;
  final void Function(MaglisLink link, RTCTrackEvent event) onVoice;
  final void Function(MaglisLink link, MaglisPicture kind, MediaStream stream)?
      onPicture;

  /// Nothing more comes from the streams of [onPicture]: the connection was
  /// closed, for good or to make a new one.
  final void Function(MaglisLink link)? onClosed;

  /// [holdsPicturesBack] may be another one now.
  final VoidCallback? onGateMoved;

  MaglisLink({
    required this.peerId,
    required this.offers,
    required this.openConnection,
    required this.microphone,
    this.picture,
    required this.signal,
    required this.onChanged,
    required this.onMissed,
    required this.onMessage,
    required this.onVoice,
    this.onPicture,
    this.onClosed,
    this.onGateMoved,
  });

  static const int _maxBuffered = 128 * 1024;

  /// The headers of 25 voice packets a second, in bit/s.
  static const int _voiceOverhead = 10000;

  /// Beats without any message before a connection that claims to be up is
  /// taken for dead. Peers ping each other on every beat.
  static const int _silentLimit = 6;

  RTCPeerConnection? _pc;
  RTCDataChannel? _channel;

  /// Names the current connection; every new one has a higher number.
  int _session = 0;
  int _round = 0;

  /// The round whose remote description is applied, or -1.
  int _agreed = -1;

  /// We added our voice after the last description of ours was made.
  bool _isStale = false;
  bool _iceUp = false;
  bool _broken = false;
  bool _wasUp = false;
  bool _missed = false;
  bool _closed = false;
  int _attempts = 0;
  int _silent = 0;
  int _beatsDown = 0;
  Timer? _retry;
  Timer? _iceTimer;
  final List<Map<String, dynamic>> _ownCandidates = [];
  final List<(int, int, RTCIceCandidate)> _earlyCandidates = [];
  RTCRtpSender? _voice;
  final Map<MaglisPicture, RTCRtpSender> _pictures = {};

  /// The names of the picture lines in what the other side sent.
  List<String> _pictureLines = const [];
  Set<String> _remoteUfrags = const {};
  Future<void> _work = Future.value();

  final MaglisVoiceRate _rate = MaglisVoiceRate();
  int _maxBitrate = MaglisVoiceRate.talker;
  bool _isVoicePaused = false;

  /// What the voice was last told to do, or null if that has to be repeated.
  (int bitrate, bool isPaused)? _appliedVoice;
  bool _isApplyingVoice = false;

  /// When the other side last reported how much of the voice arrives.
  double _reportedAt = 0;

  final MaglisPictureGate _gate = MaglisPictureGate();

  /// How large they show each picture. Whoever does not say gets it in full.
  final Map<MaglisPicture, MaglisPictureSize> _needs = {};

  /// How each picture is sent, as far as that worked.
  final Map<MaglisPicture, (MaglisPictureSize, bool isRelayed)> _applied = {};

  /// A TURN server carries this connection.
  bool _isRelayed = false;
  int? _cameraFrames;

  /// What the current connection was asked and has not answered yet.
  (RTCPeerConnection, Future<List<StatsReport>>)? _asked;
  MaglisVoiceMeter _meter = MaglisVoiceMeter();
  bool _isMeasuring = false;

  /// Beats since anything at all was heard from this participant.
  int quiet = 0;

  /// Peers this participant reports a direct link with.
  Set<String> sees = const {};

  /// Whether they listen on the reserve relay for the room.
  bool hasReserve = false;

  bool get _channelOpen =>
      _channel?.state == RTCDataChannelState.RTCDataChannelOpen;

  bool get isUp => _iceUp && _channelOpen && !_broken;

  /// Both sides know everything the other one sends.
  bool get _isSettled => _agreed == _round && !_isStale;

  /// Down for 16 seconds despite trying: worth telling the user.
  bool get isStuck => _beatsDown >= 4;

  /// Connects now instead of waiting for the next attempt.
  void retry() {
    if (!isUp) _enqueue(_attempt);
  }

  /// The device moved to another network, so the old addresses are useless.
  void networkChanged() {
    if (_agreed < 0) _broken = true;
    if (_gate.reset()) _onGateMoved();
    _enqueue(() => _attempt(force: true));
  }

  /// The microphone opened only after this link was made, or is another one
  /// now. Completes when this link no longer uses the one before.
  Future<void> addMicrophone() {
    _enqueue(() async {
      final pc = _pc;
      if (pc == null) return;
      await _addVoice(pc);
      _appliedVoice = null;
      unawaited(_applyVoice());
      if (_isStale) await _attempt(force: true);
    });
    return _work;
  }

  /// Our camera or screen was switched on or off, or is another one now.
  void sendPicture(MaglisPicture kind) => _enqueue(() => _sendPicture(kind));

  /// How large they show our pictures at the moment.
  void showsPictures({
    required MaglisPictureSize camera,
    required MaglisPictureSize screen,
  }) {
    for (final (kind, size) in [
      (MaglisPicture.camera, camera),
      (MaglisPicture.screen, screen),
    ]) {
      if (_needs[kind] == size) continue;
      _needs[kind] = size;
      _resize(kind);
    }
  }

  /// The path cannot carry the pictures that we show beside the voice, so they
  /// get none for a while.
  bool get holdsPicturesBack =>
      _gate.limit == MaglisPictureSize.off &&
      MaglisPicture.values.any((kind) => picture?.call(kind) != null);

  void onSignal(String type, Map<String, dynamic> data) {
    final session = data['s'] as int? ?? 0;
    final round = data['r'] as int? ?? 0;
    switch (type) {
      case 'offer' when !offers:
        _enqueue(() => _onOffer(session, round, data));
      case 'answer' when offers:
        _enqueue(() => _onAnswer(session, round, data));
      case 'ice_batch':
        _enqueue(() => _onCandidates(session, round, data));
      case 'reconnect_request' when offers:
        _enqueue(() async {
          final agreed = _agreed >= 0;
          // Sent before they accepted the current connection.
          if (agreed && session > 0 && session < _session) return;
          // They no longer hold it, or know a newer one than we do.
          if (session > _session ||
              agreed && (session == 0 || data['lost'] == true)) {
            _broken = true;
            _session = max(_session, session);
          }
          await _attempt(force: true);
        });
    }
  }

  /// Called on every heartbeat of the room.
  void beat() {
    quiet++;
    if (!isUp) {
      if (++_beatsDown == 4) onChanged(this);
      return;
    }
    if (++_silent >= _silentLimit) {
      _fail();
      retry();
    } else {
      unawaited(_adapt());
      // Again whatever did not work the last time.
      for (final kind in MaglisPicture.values) {
        if (_applied[kind] != (_sizeOf(kind), _isRelayed)) _resize(kind);
      }
    }
  }

  /// Skipped while the link is down: a snapshot follows as soon as it is up.
  void send(Uint8List bytes) {
    final channel = _channel;
    if (channel == null || !_channelOpen) return;
    if ((channel.bufferedAmount ?? 0) > _maxBuffered) {
      _missed = true;
      return;
    }
    unawaited(channel
        .send(RTCDataChannelMessage.fromBinary(bytes))
        .catchError((_) => _missed = true));
  }

  set maxBitrate(int value) {
    _maxBitrate = value;
    unawaited(_applyVoice());
  }

  /// Nothing at all is sent of a voice that is muted: even silence would cost
  /// 20 kbit/s for each of the others.
  set isVoicePaused(bool value) {
    _isVoicePaused = value;
    unawaited(_applyVoice());
  }

  Future<void> close() {
    _closed = true;
    _retry?.cancel();
    return _work = _work.then((_) => _closeConnection());
  }

  // ── One attempt at a time ─────────────────────────────────────────────────

  void _enqueue(Future<void> Function() job) {
    _work = _work.then((_) async {
      if (_closed) return;
      try {
        await job().timeout(const Duration(seconds: 10));
      } catch (e) {
        if (kDebugMode) debugPrint('[MaglisLink] $peerId: $e');
        if (_closed) return;
        _fail();
        if (!(_retry?.isActive ?? false)) _arm(_pause);
      }
    });
  }

  Duration get _pause => Duration(seconds: min(1 + _attempts, 15));

  void _arm(Duration delay) {
    _retry?.cancel();
    if (!_closed) _retry = Timer(delay, () => _enqueue(_attempt));
  }

  /// [force]: a link that is up needs new addresses or a new voice track.
  Future<void> _attempt({bool force = false}) async {
    if (isUp && !force && _isSettled) return;
    _attempts++;
    _arm(_pause);
    if (!offers) {
      return _requestOffer(lost: _broken);
    }
    final pc = _pc;
    // Never while it still works: then only the signals are getting lost.
    final isHopeless = _agreed >= 0 && !isUp && _attempts % 4 == 0;
    if (pc == null || _broken || isHopeless) return _rebuild();
    // Still unanswered: the offer or its answer was lost.
    if (_agreed != _round) return _sendDescription('offer');
    if (!kIsWeb) await pc.restartIce();
    await _offer(pc, iceRestart: true);
  }

  Future<void> _requestOffer({required bool lost}) =>
      signal('reconnect_request', {'s': _session, if (lost) 'lost': true});

  Future<void> _rebuild() async {
    await _closeConnection();
    _session = max(DateTime.now().millisecondsSinceEpoch, _session + 1);
    final pc = await _open();
    await _offerPictures(pc);
    _bindChannel(await pc.createDataChannel(
      'maglis_data',
      RTCDataChannelInit()
        ..ordered = true
        ..binaryType = 'binary',
    ));
    await _offer(pc);
  }

  Future<void> _offer(RTCPeerConnection pc, {bool iceRestart = false}) async {
    _isStale = false;
    final offer = await pc.createOffer({
      'mandatory': {'OfferToReceiveAudio': true},
      'optional': [
        if (iceRestart) {'iceRestart': true},
      ],
      // Browsers read these instead.
      'offerToReceiveAudio': true,
      'iceRestart': iceRestart,
    });
    _round++;
    await _setLocal(pc, offer);
    await _sendDescription('offer');
  }

  Future<void> _onOffer(int session, int round, Map<String, dynamic> data) async {
    if (session < _session) return;
    if (session == _session && !_broken) {
      if (round < _agreed) return;
      if (round == _agreed) return _sendDescription('answer'); // It was lost.
    } else if (data['new'] != true) {
      // It continues a connection we no longer have.
      return _requestOffer(lost: true);
    }
    if (session != _session || _broken || _pc == null) {
      await _closeConnection();
      _session = session;
      await _open();
    }
    final pc = _pc!;
    _arm(const Duration(seconds: 8));
    _round = round;
    try {
      await _agree(pc, data['sdp'] as String, 'offer');
      await _answerPictures(pc);
      _isStale = false;
      await _setLocal(pc, await pc.createAnswer(const {}));
      await _sendDescription('answer');
      if (isUp) _attempts = 0;
    } catch (_) {
      // Roll back HaveRemoteOffer cleanly if applying the offer failed (ported from Halaqa).
      try {
        final state = await pc.getSignalingState();
        if (state == RTCSignalingState.RTCSignalingStateHaveRemoteOffer) {
          await pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
        }
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> _onAnswer(int session, int round, Map<String, dynamic> data) async {
    final pc = _pc;
    if (pc == null ||
        session != _session ||
        round != _round ||
        _agreed == round) {
      return;
    }
    await _agree(pc, data['sdp'] as String, 'answer');
    if (isUp) _attempts = 0;
    if (_isStale) {
      _arm(_pause);
      return _offer(pc);
    }
    isUp ? _retry?.cancel() : _arm(const Duration(seconds: 8));
  }

  Future<void> _agree(RTCPeerConnection pc, String sdp, String type) async {
    // Known before the tracks arrive that they name.
    _pictureLines = _pictureLinesOf(sdp);
    await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
    _agreed = _round;
    _remoteUfrags = _ufragsOf(sdp);
    final early = List.of(_earlyCandidates);
    _earlyCandidates.clear();
    for (final (session, round, candidate) in early) {
      await _addCandidate(session, round, candidate);
    }
  }

  static String _prepareLocalSdp(String sdp) =>
      _stripVideoCodec(MaglisMediaHelper.mungeOpusSdp(sdp), 'H265');

  /// Removes H265/HEVC payload types and their `apt` RTX companions (ported
  /// from Halaqa `peer_link.dart`) for reliable cross-platform video interop.
  static String _stripVideoCodec(String sdp, String codecName) {
    final lines = sdp.split('\r\n');
    final separator = lines.length > 1 ? '\r\n' : '\n';
    final rawLines = separator == '\r\n' ? lines : sdp.split('\n');
    final targetUpper = codecName.toUpperCase();
    final dropPts = <String>{};
    final aptByPt = <String, String>{};

    for (final line in rawLines) {
      final rtpmap = RegExp(r'^a=rtpmap:(\d+)\s+([^/\s]+)/').firstMatch(line);
      if (rtpmap != null && rtpmap.group(2)!.toUpperCase() == targetUpper) {
        dropPts.add(rtpmap.group(1)!);
      }
      final apt = RegExp(r'^a=fmtp:(\d+)\s+.*\bapt=(\d+)').firstMatch(line);
      if (apt != null) {
        aptByPt[apt.group(1)!] = apt.group(2)!;
      }
    }
    if (dropPts.isEmpty) return sdp;

    for (final entry in aptByPt.entries) {
      if (dropPts.contains(entry.value)) dropPts.add(entry.key);
    }

    final out = <String>[];
    for (final line in rawLines) {
      if (line.startsWith('m=video ')) {
        final parts = line.split(' ');
        if (parts.length > 3) {
          out.add(<String>[
            ...parts.take(3),
            ...parts.skip(3).where((pt) => !dropPts.contains(pt)),
          ].join(' '));
          continue;
        }
      }
      final attrPt =
          RegExp(r'^a=(?:rtpmap|fmtp|rtcp-fb):(\d+)\b').firstMatch(line);
      if (attrPt != null && dropPts.contains(attrPt.group(1))) continue;
      out.add(line);
    }
    return out.join(separator);
  }

  static List<String> _pictureLinesOf(String sdp) => [
        for (final m in RegExp(r'^m=video .*(?:\r?\n(?!m=).*)*', multiLine: true)
            .allMatches(sdp))
          RegExp(r'^a=mid:(\S+)', multiLine: true).firstMatch(m[0]!)?[1] ?? '',
      ];

  static Set<String> _ufragsOf(String sdp) => <String>{
        for (final m in RegExp(r'a=ice-ufrag:(\S+)').allMatches(sdp)) m.group(1)!,
      };

  static final RegExp _candidateUfrag = RegExp(r'\bufrag (\S+)');

  bool _belongsToOtherDescription(String candidate) {
    if (_remoteUfrags.isEmpty) return false;
    final ufrag = _candidateUfrag.firstMatch(candidate)?.group(1);
    return ufrag != null && !_remoteUfrags.contains(ufrag);
  }

  static Future<void> _setLocal(
          RTCPeerConnection pc, RTCSessionDescription d) =>
      pc.setLocalDescription(
          RTCSessionDescription(_prepareLocalSdp(d.sdp ?? ''), d.type));

  /// The current description holds every address found so far, so repeating it
  /// also replaces lost candidates.
  Future<void> _sendDescription(String type) async {
    final sdp = (await _pc?.getLocalDescription())?.sdp;
    if (sdp == null || _closed) return;
    await signal(type, {
      's': _session,
      'r': _round,
      if (type == 'offer' && _agreed < 0) 'new': true,
      'sdp': _prepareLocalSdp(sdp),
    });
  }

  // ── ICE candidates ────────────────────────────────────────────────────────

  void _sendCandidate(RTCIceCandidate c) {
    if (!MaglisMediaHelper.isValidCandidate(c.candidate)) return;
    _ownCandidates.add(c.toMap().cast<String, dynamic>());
    if (_iceTimer?.isActive ?? false) return;
    final session = _session, round = _round;
    _iceTimer = Timer(const Duration(milliseconds: 80), () {
      final list = List.of(_ownCandidates);
      _ownCandidates.clear();
      if (_closed || list.isEmpty) return;
      unawaited(signal(
          'ice_batch', {'s': session, 'r': round, 'candidates': list}));
    });
  }

  Future<void> _onCandidates(
      int session, int round, Map<String, dynamic> data) async {
    for (final c in data['candidates'] as List) {
      if (!MaglisMediaHelper.isValidCandidate(c['candidate'] as String?)) {
        continue;
      }
      await _addCandidate(
        session,
        round,
        RTCIceCandidate(c['candidate'] as String?, c['sdpMid'] as String?,
            c['sdpMLineIndex'] as int?),
      );
    }
  }

  /// Keeps candidates that overtook their offer or answer until it arrives.
  Future<void> _addCandidate(
      int session, int round, RTCIceCandidate candidate) async {
    if (session < _session || (session == _session && round < _agreed)) return;
    final belongsElsewhere =
        candidate.candidate != null && _belongsToOtherDescription(candidate.candidate!);
    if (session == _session &&
        round == _agreed &&
        !_broken &&
        !belongsElsewhere) {
      try {
        await _pc?.addCandidate(candidate);
      } catch (_) {} // One unusable address of many.
    } else if (_earlyCandidates.length < 100) {
      _earlyCandidates.add((session, round, candidate));
    }
  }

  // ── The connection itself ─────────────────────────────────────────────────

  Future<RTCPeerConnection> _open() async {
    final pc = await openConnection();
    if (_closed) {
      await _dispose(pc);
      throw StateError('left while connecting');
    }
    _pc = pc;
    pc.onIceCandidate = _sendCandidate;
    pc.onIceConnectionState = (state) {
      switch (state) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected ||
              RTCIceConnectionState.RTCIceConnectionStateCompleted:
          _iceUp = true;
        case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
          // Usually heals by itself within a moment.
          _iceUp = false;
          _arm(const Duration(seconds: 2));
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
          _iceUp = false;
          _arm(Duration(seconds: min(_attempts, 10)));
        default:
          return;
      }
      _update();
    };
    pc.onDataChannel = _bindChannel;
    pc.onTrack = (event) {
      if (event.track.kind == 'audio') {
        onVoice(this, event);
      } else {
        unawaited(_onPicture(pc, event));
      }
    };
    await _addVoice(pc);
    return pc;
  }

  void _bindChannel(RTCDataChannel channel) {
    _channel = channel;
    channel.bufferedAmountLowThreshold = _maxBuffered ~/ 2;
    channel.onBufferedAmountLow = (_) {
      if (!_missed) return;
      _missed = false;
      onMissed(this);
    };
    channel.onMessage = (message) {
      if (!message.isBinary) return;
      _silent = 0;
      onMessage(this, message.binary);
    };
    channel.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelClosed) {
        _fail();
        _arm(const Duration(seconds: 1));
      }
      _update();
    };
    _update();
  }

  /// Marks the connection as beyond repair, so the next attempt rebuilds it.
  void _fail() {
    _broken = true;
    _update();
  }

  void _update() {
    if (_closed || isUp == _wasUp) return;
    _wasUp = isUp;
    if (_wasUp) {
      _attempts = _silent = _beatsDown = 0;
      if (_isSettled) _retry?.cancel();
      _appliedVoice = null;
      unawaited(_applyVoice());
    }
    onChanged(this);
  }

  Future<void> _closeConnection() async {
    final pc = _pc, channel = _channel;
    _pc = _channel = null;
    _iceUp = _broken = _missed = _isStale = false;
    _round = 0;
    _agreed = -1;
    _iceTimer?.cancel();
    _ownCandidates.clear();
    _voice = null;
    _appliedVoice = null;
    _pictures.clear();
    _applied.clear();
    _isRelayed = false;
    _cameraFrames = null;
    _meter = MaglisVoiceMeter();
    _remoteUfrags = const {};
    channel?.onDataChannelState = null;
    channel?.onMessage = null;
    channel?.onBufferedAmountLow = null;
    _update();
    if (pc == null) return;
    onClosed?.call(this);
    await _dispose(pc);
  }

  static Future<void> _dispose(RTCPeerConnection pc) async {
    pc.onIceCandidate = null;
    pc.onIceConnectionState = null;
    pc.onDataChannel = null;
    pc.onTrack = null;
    try {
      await pc.close();
      await pc.dispose();
    } catch (_) {}
  }

  // ── Voice ─────────────────────────────────────────────────────────────────

  /// A voice that is new to this connection needs a new offer to be heard.
  Future<void> _addVoice(RTCPeerConnection pc) async {
    final stream = microphone();
    final track = stream?.getAudioTracks().firstOrNull;
    if (track == null) return;
    if (_voice case final voice?) {
      try {
        await voice.replaceTrack(track);
        return;
      } catch (_) {}
    }
    if ((await pc.getSenders()).any((s) => s.track?.kind == 'audio')) return;
    _voice = await pc.addTrack(track, stream!);
    _isStale = true;
  }

  /// For the bandwidth and for who is speaking. One question at a time: whoever
  /// asks meanwhile gets the same answer.
  Future<List<StatsReport>> _readStats(RTCPeerConnection pc) {
    if (_asked case (final asked, final answer)? when asked == pc) {
      return answer;
    }
    late final Future<List<StatsReport>> answer;
    answer = pc.getStats().timeout(const Duration(seconds: 4)).whenComplete(() {
      if (_asked?.$2 == answer) _asked = null;
    });
    _asked = (pc, answer);
    return answer;
  }

  /// How loud our voice and theirs are right now, from 0 to 1. Null for what
  /// this connection does not know, or while it still owes the last answer.
  Future<({double? ours, double? theirs})> measureVoices() async {
    const unknown = (ours: null, theirs: null);
    final pc = _pc;
    if (pc == null || !isUp || _isMeasuring) return unknown;
    _isMeasuring = true;
    try {
      final reports = await _readStats(pc);
      if (pc != _pc) return unknown;
      double? loudest(String type) => reports
          .where((report) => report.type == type)
          .map(_meter.read)
          .nonNulls
          .fold(null, (a, b) => max(a ?? 0, b));
      return (ours: loudest('media-source'), theirs: loudest('inbound-rtp'));
    } catch (_) {
      return unknown;
    } finally {
      _isMeasuring = false;
    }
  }

  /// Fits what is sent to what this path carries. The pictures give way first,
  /// and only then the quality of the voice. Losses of a picture itself say
  /// nothing about the voice.
  Future<void> _adapt() async {
    final pc = _pc;
    if (pc == null) return;
    final sendsPictures = MaglisPicture.values.any((kind) =>
        picture?.call(kind) != null && _sizeOf(kind) != MaglisPictureSize.off);
    ({double loss, double roundTrip})? voice;
    var isStarved = false;
    int? spare;
    try {
      int? frames;
      final reports = await _readStats(pc);
      if (pc != _pc) return;
      _noteRelay(reports);
      for (final report in reports) {
        final values = report.values;
        final isVideo = (values['kind'] ?? values['mediaType']) == 'video';
        if (report.type == 'remote-inbound-rtp' && !isVideo && voice == null) {
          // The same report again tells nothing new.
          if (_reportedAt > 0 && report.timestamp == _reportedAt) continue;
          _reportedAt = report.timestamp;
          voice = (
            loss: (values['fractionLost'] as num?)?.toDouble() ?? 0,
            roundTrip: (values['roundTripTime'] as num?)?.toDouble() ?? 0,
          );
        } else if (values['availableOutgoingBitrate'] case final num total
            when values['nominated'] == true) {
          // What WebRTC believes the path to carry, less the voice.
          spare = total.toInt() -
              (_isVoicePaused ? 0 : _rate.of(_maxBitrate) + _voiceOverhead);
        } else if (report.type == 'outbound-rtp' &&
            isVideo &&
            values['mid'] == _pictureLines.firstOrNull) {
          frames = (values['framesEncoded'] as num?)?.toInt();
          final before = _cameraFrames;
          // Only for want of bandwidth: a dark room is slow as well.
          isStarved = frames != null &&
              before != null &&
              frames - before < MaglisPictureGate.fewFrames &&
              values['qualityLimitationReason'] == 'bandwidth';
        }
      }
      if (pc != _pc) return;
      _cameraFrames =
          _sizeOf(MaglisPicture.camera) == MaglisPictureSize.off ? null : frames;
    } catch (_) {}
    // Nothing arrives of a voice that is not sent.
    if (_isVoicePaused) voice = null;
    final isQueueing = voice != null && _rate.isQueueing(voice.roundTrip);
    final hasMoved = _gate.measure(
      loss: voice?.loss,
      isQueueing: isQueueing,
      isStarved: isStarved,
      spare: spare,
      isSending: sendsPictures,
    );
    if (hasMoved) _onGateMoved();
    if (voice != null &&
        !(sendsPictures && MaglisVoiceRate.isBad(voice.loss, isQueueing))) {
      _rate.measure(loss: voice.loss, roundTrip: voice.roundTrip);
    }
    await _applyVoice();
  }

  /// Direct wherever possible, but that can change during a meeting.
  void _noteRelay(List<StatsReport> reports) {
    final path = reports
        .where((r) => r.type == 'candidate-pair' && r.values['nominated'] == true)
        .firstOrNull
        ?.values;
    if (path == null) return;
    final ends = {path['localCandidateId'], path['remoteCandidateId']};
    final isRelayed = reports.any((report) =>
        ends.contains(report.id) && report.values['candidateType'] == 'relay');
    if (isRelayed == _isRelayed) return;
    _isRelayed = isRelayed;
    MaglisPicture.values.forEach(_resize);
  }

  /// One at a time, and the latest wish last: nobody who speaks may stay
  /// silent because two changes overtook each other.
  Future<void> _applyVoice() async {
    if (_isApplyingVoice) return;
    _isApplyingVoice = true;
    try {
      while (!_closed) {
        final pc = _pc;
        final wanted = (_rate.of(_maxBitrate), _isVoicePaused);
        if (pc == null || _agreed < 0 || wanted == _appliedVoice) return;
        var isApplied = false;
        for (final sender
            in await pc.getSenders().timeout(const Duration(seconds: 4))) {
          if (sender.track?.kind != 'audio') continue;
          final parameters = sender.parameters;
          parameters.encodings?.forEach((e) => e
            ..maxBitrate = wanted.$1
            ..active = !wanted.$2);
          isApplied = await sender
              .setParameters(parameters)
              .timeout(const Duration(seconds: 4));
        }
        if (pc != _pc) continue;
        _appliedVoice = isApplied ? wanted : null;
        if (!isApplied) return; // The next beat tries again.
      }
    } catch (_) {
      _appliedVoice = null;
    } finally {
      _isApplyingVoice = false;
    }
  }

  // ── Pictures ──────────────────────────────────────────────────────────────
  // Nothing here may throw: a camera that fails must not cost the voice.

  /// Opens a line for each picture, which the other side answers with its own.
  Future<void> _offerPictures(RTCPeerConnection pc) async {
    for (final kind in MaglisPicture.values) {
      try {
        final name = await createLocalMediaStream(kind.name);
        final line = await pc.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
          init: RTCRtpTransceiverInit(
            direction: TransceiverDirection.SendRecv,
            streams: [name],
          ),
        );
        _pictures[kind] = line.sender;
        unawaited(name.dispose().catchError((_) {}));
      } catch (e) {
        if (kDebugMode) debugPrint('[MaglisLink] $peerId: no ${kind.name}: $e');
        return; // Lines are told apart by their order, so none may be missing.
      }
      await _sendPicture(kind);
    }
  }

  /// Sends our own pictures back on the lines that were offered.
  Future<void> _answerPictures(RTCPeerConnection pc) async {
    final missing = [
      for (final kind in MaglisPicture.values.take(_pictureLines.length))
        if (!_pictures.containsKey(kind)) kind,
    ];
    if (missing.isEmpty) return;
    try {
      final lines = {
        for (final line in await pc.getTransceivers()) line.mid: line,
      };
      for (final kind in missing) {
        final line = lines[_pictureLines[kind.index]];
        if (line == null) continue;
        await line.setDirection(TransceiverDirection.SendRecv);
        _pictures[kind] = line.sender;
        try {
          final name = await createLocalMediaStream(kind.name);
          await line.sender.setStreams([name]);
          unawaited(name.dispose().catchError((_) {}));
        } catch (_) {} // Some browsers cannot: see [_onPicture].
        await _sendPicture(kind);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[MaglisLink] $peerId: no pictures: $e');
    }
  }

  Future<void> _sendPicture(MaglisPicture kind) async {
    final sender = _pictures[kind];
    if (sender == null) return;
    final track = picture?.call(kind)?.getVideoTracks().firstOrNull;
    _applied.remove(kind);
    try {
      await sender.replaceTrack(track).timeout(const Duration(seconds: 4));
      if (track != null) await _limit(sender, kind);
    } catch (e) {
      if (kDebugMode) debugPrint('[MaglisLink] $peerId: ${kind.name}: $e');
    }
  }

  /// As large as they show it, unless the path cannot carry that.
  MaglisPictureSize _sizeOf(MaglisPicture kind) => MaglisPictureSize.smaller(
      _needs[kind] ?? MaglisPictureSize.full, _gate.limit);

  void _onGateMoved() {
    MaglisPicture.values.forEach(_resize);
    onGateMoved?.call();
  }

  void _resize(MaglisPicture kind) {
    if (_pictures[kind] == null || picture?.call(kind) == null) return;
    _enqueue(() async {
      final sender = _pictures[kind];
      if (sender == null || picture?.call(kind) == null) return;
      try {
        await _limit(sender, kind);
      } catch (e) {
        if (kDebugMode) debugPrint('[MaglisLink] $peerId: ${kind.name}: $e');
      }
    });
  }

  /// Needs no new offer, and a paused picture is back within a moment.
  Future<void> _limit(RTCRtpSender sender, MaglisPicture kind) async {
    final size = _sizeOf(kind), isRelayed = _isRelayed;
    if (_applied[kind] == (size, isRelayed)) return;
    final limits = kind.limitsAt(size, isRelayed: isRelayed);
    final parameters = sender.parameters..degradationPreference = kind.keeps;
    for (final encoding in parameters.encodings ?? const <RTCRtpEncoding>[]) {
      encoding
        ..active = size != MaglisPictureSize.off
        ..maxBitrate = limits.maxBitrate
        ..maxFramerate = limits.maxFramerate
        ..scaleResolutionDownBy = limits.shrink;
    }
    final isApplied = await sender
        .setParameters(parameters)
        .timeout(const Duration(seconds: 4));
    if (isApplied) _applied[kind] = (size, isRelayed);
  }

  Future<void> _onPicture(RTCPeerConnection pc, RTCTrackEvent event) async {
    final line = _pictureLines.indexOf(event.transceiver?.mid ?? '');
    if (line >= MaglisPicture.values.length) return;
    var stream = event.streams.firstOrNull;
    if (stream == null && kIsWeb) {
      stream = await createLocalMediaStream('');
      await stream.addTrack(event.track);
    }
    if (stream == null || pc != _pc) return;
    onPicture?.call(this, MaglisPicture.values[max(line, 0)], stream);
  }
}

/// Picks the voice bitrate of one link. Full quality by default; on a path that
/// cannot carry it, less bitrate sounds far better than missing audio.
class MaglisVoiceRate {
  /// Whoever recites, in full Tajweed quality.
  static const int reciter = 48000;

  /// While nobody does. Still the whole range of a voice.
  static const int talker = 32000;

  /// While somebody else does.
  static const int listener = 24000;

  /// An open microphone in a room where nobody speaks. Without this it costs as
  /// much as a voice. It is never quite off, so that no first word is cut.
  static const int silent = 12000;
  static const int _lowest = silent;

  int _step = 0;
  int _good = 0;
  double _bestRoundTrip = double.infinity;

  int of(int maximum) => max(_lowest, maximum >> _step);

  /// Packets wait in line somewhere on the way.
  bool isQueueing(double roundTrip) {
    if (roundTrip > 0) _bestRoundTrip = min(_bestRoundTrip, roundTrip);
    return roundTrip > max(0.6, _bestRoundTrip * 3);
  }

  static bool isBad(double loss, bool isQueueing) => loss > 0.08 || isQueueing;

  /// One report per heartbeat: down at once, back up after four good ones.
  void measure({required double loss, required double roundTrip}) {
    if (isBad(loss, isQueueing(roundTrip))) {
      _good = 0;
      _step = min(_step + 1, 2);
    } else if (loss < 0.02 && _step > 0 && ++_good >= 4) {
      _good = 0;
      _step--;
    }
  }
}

/// Decides whether one link has room for pictures beside the voice.
///
/// WebRTC makes a camera smaller by itself, but never stops it: at 100 kbit/s
/// it took 4 of 10 voice packets with it, and without it none were lost. So the
/// pictures pause when the voice suffers, or when so little is left for the
/// camera that it only shows single images. They are tried again after half a
/// minute, first small, and less and less often if that keeps failing. Where
/// packets get lost although there is room, as on weak Wi-Fi, a pause would not
/// help the voice: the camera only stays small.
class MaglisPictureGate {
  /// Of a camera within one beat: 3 images a second.
  static const int fewFrames = 12;

  /// Bit/s beside the voice that make no picture worth sending.
  static const int tooLittle = 40000;

  /// Bit/s beside the voice at which losses are not the fault of the pictures.
  static const int plenty = 120000;

  // In beats of 4 seconds.
  static const int _firstPause = 8, _longestPause = 75;
  static const int _trial = 5, _proven = 15;

  int _pause = _firstPause;
  int _left = 0;
  int _open = _trial;
  int _bad = 0;
  int _starved = 0;

  MaglisPictureSize get limit => _left > 0
      ? MaglisPictureSize.off
      : _open < _trial
          ? MaglisPictureSize.small
          : MaglisPictureSize.full;

  /// Once per heartbeat. [loss] is null when nothing new was reported about the
  /// voice, and [spare] where nobody knows how much room is left beside it.
  /// Returns whether [limit] is another one now.
  bool measure({
    required double? loss,
    required bool isQueueing,
    required bool isStarved,
    int? spare,
    required bool isSending,
  }) {
    final before = limit;
    if (_left > 0) {
      if (--_left == 0) _open = _bad = _starved = 0;
    } else if (isSending) {
      if (loss != null) {
        _bad = MaglisVoiceRate.isBad(loss, isQueueing) ? _bad + 1 : 0;
      }
      final room = spare ?? tooLittle;
      _starved = isStarved || room < tooLittle ? _starved + 1 : 0;
      // A single weak moment heals by itself, but not one that follows on
      // trying again.
      final patience = _open++ < _trial ? 1 : 2;
      final isHopeless =
          (loss ?? 0) > 0.2 || room < 0 || _starved >= patience;
      if (!isHopeless && !isQueueing && _bad >= patience && room >= plenty) {
        _open = _bad = 0; // Small until it has been good for a while.
      } else if (isHopeless || _bad >= patience) {
        _left = _pause;
        _pause = min(_pause * 2, _longestPause);
      } else if (_open >= _proven) {
        _pause = _firstPause;
      }
    }
    return limit != before;
  }

  /// Another network: nothing learned about the last one counts.
  bool reset() {
    final before = limit;
    _pause = _firstPause;
    _left = _bad = _starved = 0;
    _open = _trial;
    return limit != before;
  }
}
