import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCVideoRenderer;
import '../core/highlight_packet.dart';
import '../core/quran_coordinate.dart' show QuranTypography;
import '../engine/recitation_engine.dart' show WordJudged;
import 'maglis_network.dart';
import 'maglis_packet.dart';
import 'network/maglis_config.dart';
import 'network/maglis_platform.dart';
import 'network/maglis_relay_fleet.dart';
import 'network/maglis_speaking.dart';
import 'network/maglis_video.dart' show MaglisPicture, MaglisPictureSize;

/// UI-ready view model of a participant inside the active Zoom-style meeting.
class MaglisParticipant {
  final String id;

  /// Empty for someone who has not given a name.
  final String displayName;
  final bool isLocal;
  final bool isHost;
  final bool micMuted;
  final bool videoOn;
  final bool handRaised;
  final bool screenSharing;
  final bool isReciting;
  final bool isConnected;

  /// Their connection to us has no room for pictures beside the voice.
  final bool isPictureHeldBack;

  /// The page of the Mushaf they have open, null while it is closed.
  final int? mushafPage;
  final RTCVideoRenderer? renderer;
  final RTCVideoRenderer? screenRenderer;

  const MaglisParticipant({
    required this.id,
    required this.displayName,
    required this.isLocal,
    this.isHost = false,
    this.micMuted = false,
    this.videoOn = false,
    this.handRaised = false,
    this.screenSharing = false,
    this.isReciting = false,
    this.isConnected = true,
    this.isPictureHeldBack = false,
    this.mushafPage,
    this.renderer,
    this.screenRenderer,
  });

  bool get hasVideoFrame =>
      videoOn && !isPictureHeldBack && renderer?.srcObject != null;
  bool get hasScreenFrame =>
      screenSharing && !isPictureHeldBack && screenRenderer?.srcObject != null;
}

/// The only door between the app and a meeting.
///
/// The app calls [claimFloor], [broadcastRecitation] and [releaseFloor] while
/// the user recites; everything others do comes back through the callbacks
/// below. Holds the rules of who recites and which highlights are cleared, and
/// leaves drawing to the app and moving packets to [MaglisNetworkEngine].
class MaglisController extends ChangeNotifier {
  MaglisController._();
  static final MaglisController instance = MaglisController._();

  @visibleForTesting
  static int Function() now = () => DateTime.now().millisecondsSinceEpoch;

  @visibleForTesting
  MaglisController.forTesting(MaglisActiveSession session)
      : _session = session {
    _watchDoor(session);
  }

  @visibleForTesting
  MaglisPacket buildSnapshotForTesting() => _buildSnapshot();

  @visibleForTesting
  void handlePacketForTesting(MaglisPacket packet) => _onPacket(packet);

  @visibleForTesting
  void peerLeftForTesting(String peerId) => _onPeerLeft(peerId);

  @visibleForTesting
  void peerJoinedForTesting() => _onPeerJoined();

  @visibleForTesting
  void peerConnectedForTesting(String peerId) => _greet(peerId);

  @visibleForTesting
  void networkChangedForTesting() => _notifySessionChanged();

  @visibleForTesting
  void showSessionForTesting(MaglisActiveSession? session) {
    if (_session != session) _session?.stopTimers();
    _session = session;
    if (session == null) _showSpeakers();
    _notifySessionChanged();
  }

  @visibleForTesting
  void waitAtDoorForTesting(bool isWaiting) {
    _isWaitingAtDoor = isWaiting;
    _notifySessionChanged();
  }

  @visibleForTesting
  void showSpeakersForTesting(Set<String> ids, {String? main}) {
    _speakers.value = ids;
    _mainSpeakerId.value = main;
  }

  // ── Who is speaking ───────────────────────────────────────────────────────

  final ValueNotifier<Set<String>> _speakers = ValueNotifier(const {});
  final ValueNotifier<String?> _mainSpeakerId = ValueNotifier(null);

  /// Whose voice can be heard right now, ours included. Changes often, so it
  /// is not part of [sessionListenable].
  ValueListenable<Set<String>> get speakers => _speakers;

  /// Which of the others spoke last, for the large picture. Null until
  /// somebody has spoken.
  ValueListenable<String?> get mainSpeakerId => _mainSpeakerId;

  /// How often we look who is speaking.
  static const Duration _lookInterval = Duration(milliseconds: 450);

  static bool _isMuted(MaglisActiveSession s, String id) => id == s.localPeerId
      ? s.net.isMicMuted
      : s.peerMetas[id]?.micMuted ?? false;

  /// Only while somebody is connected, and somebody here sees the app.
  void _followVoices(MaglisActiveSession s) {
    if (!_isAppVisible || !s.net.hearsVoices) return _stopListening(s);
    s.lookTimer ??= Timer.periodic(_lookInterval, (_) => _look(s));
    s.speaking.speakers
        .where((id) => _isMuted(s, id))
        .forEach(s.speaking.silence);
    _showSpeakers();
  }

  void _stopListening(MaglisActiveSession s) {
    if (s.lookTimer == null) return;
    s.lookTimer?.cancel();
    s.lookTimer = null;
    s.speaking.silenceAll();
    if (_session == s) _showSpeakers();
  }

  void _look(MaglisActiveSession s) {
    if (_session != s || !s.net.hearsVoices) return _stopListening(s);
    s.speaking.nextLook();
    _showSpeakers();
    s.net.measureVoices((id, level) {
      // Answers can take a while.
      if (_session != s || s.lookTimer == null || _isMuted(s, id)) return;
      s.speaking.hear(id, level);
      _showSpeakers();
    });
  }

  void _showSpeakers() {
    final speaking = _session?.speaking;
    final ids = speaking?.speakers ?? const <String>{};
    if (!setEquals(ids, _speakers.value)) _speakers.value = ids;
    _mainSpeakerId.value = speaking?.main;
  }

  // ── Who came and left ─────────────────────────────────────────────────────

  /// Somebody came in or left, by the name they gave (maybe empty). Not for
  /// those we found here on joining, nor for whom we sent out as the host.
  void Function(String name)? onPersonJoined;
  void Function(String name)? onPersonLeft;

  /// The host ended the meeting for everyone. It ends right after.
  VoidCallback? onEndedByHost;

  /// The host turned our microphone off.
  VoidCallback? onMutedByHost;

  /// The page an ayah is on, for following the reciter across pages.
  int? Function(int surah, int ayah)? onFindPage;
  void Function(int page)? onSessionStarted;
  VoidCallback? onPeerJoined;
  VoidCallback? onPeerLeft;
  void Function(int page, int surah, int ayah)? onSyncMushafUI;
  void Function(int surah, int ayah)? onRemoteFloorClaimed;
  Future<void> Function()? onBeforeSessionDisposed;
  VoidCallback? onSessionEnded;
  List<WordJudged> Function()? onGetJudgedWords;

  /// Loads the Quran word numbering that packets are written in.
  Future<void> Function()? onPrepareSession;
  void Function(HighlightPacket packet)? onRemoteRecitationProgress;

  /// How long after joining somebody new to us counts as already in the room.
  static const int _arrivalMs = 8000;

  /// How long somebody new has to give their name before we tell of them
  /// without it.
  static const Duration _nameLimit = Duration(seconds: 2);

  /// How many of our messages somebody gets again after being cut off.
  static const int _repeatedMessages = 30;

  /// How long leaving waits for the device to stop recording or playing.
  static const Duration _patience = Duration(seconds: 3);

  MaglisActiveSession? _session;
  MaglisActiveSession? _pendingSession;

  /// While a start is running: whether it is a room of our own.
  bool? _startsOwn;
  bool _startCancelled = false;

  /// The relays of the meeting that is being looked for or started.
  MaglisRelayFleet? _starting;
  Future<void>? _leaving;

  /// From the first press until we are in the room, or know why not.
  bool get isStarting => _startsOwn != null;

  /// The same, for somebody else's room.
  bool get isJoining => _startsOwn == false;
  bool get isLeaving => _leaving != null;

  final ChangeNotifier _sessionNotifier = ChangeNotifier();
  Listenable get sessionListenable => _sessionNotifier;

  /// Whatever changed about ourselves is news for the others, too.
  void _notifySessionChanged() {
    if (_session case final s?) {
      _followScreen(s);
      _followVoices(s);
      final meta = _metaOf(s);
      if (meta != s.sharedMeta) _shareMeta(s, meta);
    }
    _sessionNotifier.notifyListeners();
  }

  // ── Which pictures are on the screen ──────────────────────────────────────

  /// How long a picture has to be gone or small before the others hear of it.
  static const Duration _screenDelay = Duration(milliseconds: 1500);

  /// Whether the app reports with [showPicture] what it shows. Without that,
  /// everything counts as seen.
  bool followsScreen = false;
  final Map<Object, (String peerId, MaglisPicture kind, MaglisPictureSize size)>
      _pictureViews = {};
  bool _isAppVisible = true;

  /// Off while the app is in the background, where nobody sees a picture.
  set isAppVisible(bool value) {
    if (_isAppVisible == value) return;
    _isAppVisible = value;
    _notifySessionChanged();
  }

  /// [view] shows a picture of [peerId] now, at about this size. Can be called
  /// while widgets are being built.
  void showPicture(
    Object view,
    String peerId,
    MaglisPicture kind,
    MaglisPictureSize size,
  ) {
    final picture = (peerId, kind, size);
    if (_pictureViews[view] == picture) return;
    _pictureViews[view] = picture;
    scheduleMicrotask(_screenChanged);
  }

  void hidePicture(Object view) {
    if (_pictureViews.remove(view) != null) scheduleMicrotask(_screenChanged);
  }

  void _screenChanged() {
    final s = _session;
    if (s == null) return;
    final before = '${s.needs}';
    _followScreen(s);
    if ('${s.needs}' != before) _notifySessionChanged();
  }

  /// Asks for a larger picture at once, and for a smaller one only after a
  /// moment: turning the phone or opening a page passes through many sizes.
  void _followScreen(MaglisActiveSession s) {
    if (!followsScreen) return;
    final wanted = _needsOf(s);
    s.needs = {
      for (final MapEntry(:key, :value) in wanted.entries)
        if (s.needs[key] case final known?)
          key: (
            camera: MaglisPictureSize.larger(value.camera, known.camera),
            screen: MaglisPictureSize.larger(value.screen, known.screen),
          ),
    }..removeWhere((_, needs) => needs == MaglisPeerMeta.everything);
    if ('${s.needs}' == '$wanted') {
      s.needsTimer?.cancel();
      s.needsTimer = null;
    } else {
      s.needsTimer ??= Timer(_screenDelay, () {
        s.needsTimer = null;
        if (_session != s) return;
        s.needs = _needsOf(s);
        _notifySessionChanged();
      });
    }
  }

  /// Only those of whom we do not show everything they send.
  Map<String, MaglisNeeds> _needsOf(MaglisActiveSession s) {
    final needs = <String, MaglisNeeds>{};
    for (final id in s.net.remotePeerIds.toList()..sort()) {
      final meta = s.peerMetas[id];
      // Once there is room again, they start without waiting for us.
      if (meta == null || meta.heldBack.contains(s.localPeerId)) continue;
      MaglisPictureSize sizeOf(MaglisPicture kind, {required bool isOn}) {
        if (!isOn) return MaglisPictureSize.full;
        var size = MaglisPictureSize.off;
        if (!_isAppVisible) return size;
        for (final (peerId, shown, shownSize) in _pictureViews.values) {
          if (peerId == id && shown == kind) {
            size = MaglisPictureSize.larger(size, shownSize);
          }
        }
        return size;
      }

      final need = (
        camera: sizeOf(MaglisPicture.camera, isOn: meta.videoOn),
        screen: sizeOf(MaglisPicture.screen, isOn: meta.screenSharing),
      );
      if (need != MaglisPeerMeta.everything) needs[id] = need;
    }
    return needs;
  }

  /// Tells of everyone who comes, but not of those we found here on joining.
  void _onPeerJoined() {
    final s = _session;
    if (s != null) {
      for (final id in s.net.remotePeerIds) {
        s.knownSince.putIfAbsent(id, now);
      }
      // Somebody else may be the only one who can pass it on to them.
      _shareMeta(s, _metaOf(s));
    }
    final joinedTs = s?.joinedTs;
    if (joinedTs != null && now() - joinedTs < _arrivalMs) {
      s!.foundHere.addAll(s.net.remotePeerIds);
      return;
    }
    onPeerJoined?.call();
    if (s == null) return;
    for (final id in s.net.remotePeerIds) {
      _expectName(s, id);
    }
  }

  static String _nameOf(MaglisActiveSession s, String id) {
    final name = s.peerMetas[id]?.displayName ?? '';
    return name.isNotEmpty ? name : s.names[id] ?? '';
  }

  /// Tells of somebody new once we know what to call them.
  void _expectName(MaglisActiveSession s, String id) {
    if (s.foundHere.contains(id) || s.announced.contains(id)) return;
    if (onPersonJoined == null || _nameOf(s, id).isNotEmpty) {
      return _announce(s, id);
    }
    s.nameTimers[id] ??= Timer(_nameLimit, () => _announce(s, id));
  }

  void _announce(MaglisActiveSession s, String id) {
    s.nameTimers.remove(id)?.cancel();
    if (_session != s || _leaving != null || !s.announced.add(id)) return;
    onPersonJoined?.call(_nameOf(s, id));
  }

  void _learnName(MaglisActiveSession s, String id, String name) {
    if (name.isEmpty) return;
    s.names[id] = name;
    if (s.nameTimers.containsKey(id)) _announce(s, id);
  }

  void _onPeerLeft(String peerId) {
    final s = _session;
    if (s == null) return;
    final name = _nameOf(s, peerId);
    final hadMet = s.peerMetas.remove(peerId) != null;
    s.nameTimers.remove(peerId)?.cancel();
    s.speaking.leave(peerId);
    if (_speakers.value.contains(peerId)) {
      _speakers.value = {..._speakers.value}..remove(peerId);
    }
    if (_mainSpeakerId.value == peerId) _mainSpeakerId.value = s.speaking.main;
    if (s.hostId == peerId) {
      s.hostId = s.net.remotePeerIds
          .where((id) => s.peerMetas[id]?.isHost ?? false)
          .firstOrNull;
    }
    onPeerLeft?.call();
    // Told again if they return: we said that they left.
    final wasFoundHere = s.foundHere.remove(peerId);
    final isKnown = s.announced.remove(peerId) || wasFoundHere && hadMet;
    final isOurDoing =
        s.endsForAll || s.isHost && s.gate.removed.contains(peerId);
    if (isKnown && !isOurDoing && _leaving == null) onPersonLeft?.call(name);
    if (s.activeReciterId == peerId) {
      _clearRemoteFloor(s);
    } else {
      _notifySessionChanged();
    }
  }

  // ── Who may come in ───────────────────────────────────────────────────────

  /// Somebody is at the door, and it is up to us.
  VoidCallback? onJoinRequest;

  /// The host sent us out. The meeting ends right after.
  VoidCallback? onRemoved;

  /// How long after their last sign somebody at the door counts as gone.
  static const Duration _knockLimit = Duration(seconds: 30);
  bool _isWaitingAtDoor = false;

  /// We found the meeting, and somebody there has to let us in.
  bool get isWaitingToBeLetIn => _isWaitingAtDoor;

  /// Whether newcomers have to be let in.
  bool get asksBeforeJoin => _session?.gate.isGuarded ?? false;

  /// Whether that is up to us.
  bool get decidesWhoJoins {
    final s = _session;
    return s != null && _deciderOf(s) == s.localPeerId;
  }

  /// Who is at the door, first come first.
  List<({String id, String name})> get joinRequests => [
        if (_session case final s? when decidesWhoJoins)
          for (final MapEntry(:key, :value) in s.knocks.entries)
            (id: key, name: value.name),
      ];

  /// The host, or while there is none here the one with the lowest ID, as
  /// everyone knows the same IDs. Older apps cannot decide.
  static String _deciderOf(MaglisActiveSession s) {
    if (s.isHost) return s.localPeerId;
    bool knowsHow(String id) => s.peerMetas[id]?.gate != null;
    if (s.hostId case final host? when knowsHow(host)) return host;
    return s.net.remotePeerIds
        .where(knowsHow)
        .fold(s.localPeerId, (a, b) => a.compareTo(b) < 0 ? a : b);
  }

  void _watchDoor(MaglisActiveSession s) => s.net
    ..mayEnter = ((id) => s.gate.lets(id))
    ..knowsDoor = (() => s.gate.revision > 0)
    ..onWhisper = ((id, data) {
      if (_session == s) onWhisper?.call(id, data);
    })
    ..onNamed = ((id, name) {
      // Who is here says so themselves.
      if (!s.peerMetas.containsKey(id)) _learnName(s, id, name.trim());
    })
    ..onKnock = (id, name, {required isInside}) {
      if (_session == s) _onKnock(s, id, name, isInside: isInside);
    };

  void _onKnock(
    MaglisActiveSession s,
    String id,
    String name, {
    required bool isInside,
  }) {
    if (_deciderOf(s) != s.localPeerId) return;
    if (s.gate.removed.contains(id) || s.declined.contains(id)) {
      // Asked and answered. With a new attempt comes a new ID.
      if (isInside) return;
      return s.net.answerKnock(id, isWelcome: false, isInside: false);
    }
    final known = s.knocks[id];
    known?.timer.cancel();
    s.knocks[id] = (
      name: name.isEmpty ? known?.name ?? '' : name,
      isInside: isInside,
      timer: Timer(_knockLimit, () {
        if (s.knocks.remove(id) != null) _notifySessionChanged();
      }),
    );
    if (!isInside) s.net.keepWaiting(id);
    if (known != null) return;
    onJoinRequest?.call();
    _notifySessionChanged();
  }

  void _setGate(
    MaglisActiveSession s, {
    required bool isGuarded,
    required Set<String> admitted,
    Set<String>? removed,
  }) {
    s.gate = MaglisGate(
      isGuarded: isGuarded,
      admitted: admitted,
      removed: removed ?? s.gate.removed,
      revision: s.gate.revision + 1,
    );
    _notifySessionChanged(); // Tells the others.
  }

  static Set<String> _everyoneIn(MaglisActiveSession s) =>
      {...s.gate.admitted, s.localPeerId, ...s.net.remotePeerIds};

  /// From now on newcomers have to be let in, or no longer.
  void setAskBeforeJoin(bool value) {
    final s = _session;
    if (s == null || !decidesWhoJoins || s.gate.isGuarded == value) return;
    _setGate(s, isGuarded: value, admitted: _everyoneIn(s));
    if (value) return;
    for (final id in List.of(s.knocks.keys)) {
      answerJoinRequest(id, isWelcome: true);
    }
  }

  void answerJoinRequest(String id, {required bool isWelcome}) {
    final s = _session;
    if (s == null || !decidesWhoJoins) return;
    final knock = s.knocks.remove(id);
    if (knock == null) return;
    knock.timer.cancel();
    if (isWelcome) {
      _setGate(
        s,
        isGuarded: s.gate.isGuarded,
        admitted: {...s.gate.admitted, id},
      );
    } else {
      s.declined.add(id);
    }
    s.net.answerKnock(id, isWelcome: isWelcome, isInside: knock.isInside);
    _notifySessionChanged();
  }

  /// Only the host. They still know the code, so from now on newcomers have to
  /// be let in.
  void removeParticipant(String id) {
    final s = _session;
    if (s == null || !s.isHost || !s.net.remotePeerIds.contains(id)) return;
    _setGate(
      s,
      isGuarded: true,
      admitted: _everyoneIn(s)..remove(id),
      removed: {...s.gate.removed, id},
    );
    // They hear of it first.
    Timer(const Duration(milliseconds: 300), () => s.net.expel(id));
  }

  void _learnGate(MaglisActiveSession s, String from, MaglisGate? gate) {
    if (gate == null || gate.revision <= s.gate.revision) return;
    // A newcomer to a room without a host may be the one to decide from now on,
    // but has to learn first what the others decided.
    final decider = _deciderOf(s);
    final isNew =
        decider == s.localPeerId && !s.isHost && s.gate.revision == 0;
    if (from != decider && !isNew) return;
    s.gate = gate;
    if (gate.removed.contains(s.localPeerId)) {
      onRemoved?.call();
      unawaited(leaveSession());
      return;
    }
    s.net.remotePeerIds.where(gate.removed.contains).forEach(s.net.expel);
  }

  bool get inSession => _session != null;
  String get roomCode => _session?.roomCode ?? '';
  String get meetingTitle => _session?.title ?? '';
  bool get isHost => _session?.isHost ?? false;
  DateTime? get meetingStartedAt => _session?.startedAt;
  String get localPeerId => _session?.localPeerId ?? '';
  String? get activeReciterId => _session?.activeReciterId;

  String _localDisplayName = '';
  String get localDisplayName => _localDisplayName;

  void setLocalDisplayName(String name) {
    final trimmed = name.trim();
    if (_localDisplayName == trimmed) return;
    _localDisplayName = trimmed;
    _notifySessionChanged();
    notifyListeners();
  }

  /// Somebody cannot be reached directly right now, despite retrying.
  bool get hasTrouble => _session?.net.hasTrouble ?? false;
  int get participantCount => _session?.net.participantCount ?? 1;
  bool get isLocalReciting => inSession && _session!.isLocalReciting;
  bool get isRemoteReciting => inSession && _session!.isRemoteReciting;
  bool get isMicMuted => _session?.net.isMicMuted ?? true;
  bool get isVideoOn => _session?.net.isVideoOn ?? false;
  bool get isFrontCamera => _session?.net.isFrontCamera ?? true;
  bool get isScreenSharing => _session?.net.isScreenSharing ?? false;
  bool get isScreenShareSupported => _session?.net.isScreenShareSupported ?? false;
  bool get handRaised => _session?.handRaised ?? false;
  List<MaglisChatMessage> get chatMessages =>
      List.unmodifiable(_session?.chatMessages ?? const []);
  int get unreadChatCount => _session?.unreadChatCount ?? 0;

  void markChatRead() {
    final s = _session;
    if (s == null || s.unreadChatCount == 0) return;
    s.unreadChatCount = 0;
    _notifySessionChanged();
  }

  /// Full participant roster (local user first, then remote peers).
  List<MaglisParticipant> get participants {
    final s = _session;
    if (s == null) return const [];
    final out = <MaglisParticipant>[
      MaglisParticipant(
        id: s.localPeerId,
        displayName: _localDisplayName,
        isLocal: true,
        isHost: s.isHost,
        micMuted: s.net.isMicMuted,
        videoOn: s.net.isVideoOn,
        handRaised: s.handRaised,
        screenSharing: s.net.isScreenSharing,
        isReciting: s.isLocalReciting,
        isConnected: true,
        mushafPage: s.mushafPage,
        renderer: s.net.video.localRenderer,
        screenRenderer: s.net.video.localScreenRenderer,
      ),
    ];
    for (final id in s.net.remotePeerIds) {
      final meta = s.peerMetas[id] ?? const MaglisPeerMeta();
      out.add(MaglisParticipant(
        id: id,
        displayName: meta.displayName,
        isLocal: false,
        isHost: meta.isHost,
        micMuted: meta.micMuted,
        videoOn: meta.videoOn,
        handRaised: meta.handRaised,
        screenSharing: meta.screenSharing,
        isReciting: s.activeReciterId == id,
        isConnected: s.net.isPeerConnected(id),
        isPictureHeldBack: meta.heldBack.contains(s.localPeerId),
        mushafPage: meta.mushafPage,
        renderer: s.net.video.remoteRenderer(id),
        screenRenderer: s.net.video.remoteScreenRenderer(id),
      ));
    }
    return out;
  }

  /// Active screen share participant, if any (remote preferred over local).
  MaglisParticipant? get activeScreenSharer {
    final list = participants;
    for (final p in list) {
      if (!p.isLocal && p.hasScreenFrame) return p;
    }
    for (final p in list) {
      if (p.isLocal && p.hasScreenFrame) return p;
    }
    return null;
  }

  /// The host muted everyone since we last changed our microphone ourselves.
  bool get isMutedByHost => _session?.isMutedByHost ?? false;

  Future<void> setMicMuted(bool muted) async {
    _session?.mutesAfterReciting = false;
    _session?.isHostMuting = false;
    _session?.isMutedByHost = false;
    _session?.net.setMicMuted(muted);
    _notifySessionChanged();
    notifyListeners();
  }

  Future<void> toggleMic() => setMicMuted(!isMicMuted);

  /// Whether the camera is on, or about to be once it has opened.
  bool get isVideoWanted => _session?.net.video.isCameraWanted ?? false;

  /// Returns whether the camera is on now.
  Future<bool> setVideoEnabled(bool enabled) async {
    final s = _session;
    if (s == null) return false;
    final result = await s.net.setVideoEnabled(enabled);
    _notifySessionChanged();
    notifyListeners();
    return result;
  }

  Future<bool> toggleVideo() => setVideoEnabled(!isVideoOn);

  Future<bool> flipCamera() async {
    final s = _session;
    if (s == null) return false;
    final ok = await s.net.flipCamera();
    if (ok) _notifySessionChanged();
    return ok;
  }

  /// Returns whether the screen is shared now.
  Future<bool> toggleScreenShare() async {
    final s = _session;
    if (s == null) return false;
    if (s.net.isScreenSharing) {
      await s.net.stopScreenShare();
    } else {
      await s.net.startScreenShare();
    }
    _notifySessionChanged();
    notifyListeners();
    return s.net.isScreenSharing;
  }

  void toggleHandRaise() {
    final s = _session;
    if (s == null) return;
    s.handRaised = !s.handRaised;
    _notifySessionChanged();
    notifyListeners();
  }

  void sendChatMessage(String text) {
    final s = _session;
    final clean = text.trim();
    if (s == null || clean.isEmpty) return;
    final ts = s.nextStamp(now());
    final msg = MaglisChatMessage(
      id: '${s.localPeerId}_$ts',
      senderId: s.localPeerId,
      senderName: _localDisplayName,
      text: clean,
      ts: ts,
      isLocal: true,
    );
    s.chatMessages.add(msg);
    s.net.sendPacket(_chatPacket(s, msg));
    _notifySessionChanged();
    notifyListeners();
  }

  void muteAllParticipants() {
    final s = _session;
    if (s == null || !s.isHost) return;
    s.net.sendPacket(_actionPacket(
        s, const MaglisHostAction(kind: MaglisHostActionKind.muteAll)));
  }

  /// Only the host. They can turn their microphone on again themselves.
  void muteParticipant(String id) {
    final s = _session;
    if (s == null || !s.isHost || !s.net.remotePeerIds.contains(id)) return;
    s.net.sendPacket(_actionPacket(
      s,
      MaglisHostAction(kind: MaglisHostActionKind.muteOne, target: id),
    ));
  }

  /// Somebody here told us alone something that is not about the meeting.
  void Function(String peerId, Map<String, dynamic> data)? onWhisper;

  void whisper(String peerId, Map<String, dynamic> data) =>
      _session?.net.whisper(peerId, data);

  /// Tells the others which page of the Mushaf we have open, or that we closed
  /// it (null).
  void setMushafPage(int? page) {
    final s = _session;
    if (s == null || s.mushafPage == page) return;
    s.mushafPage = page;
    _notifySessionChanged();
  }

  Future<void> endMeetingForAll() async {
    final s = _session;
    if (s != null && s.isHost) {
      s.endsForAll = true;
      s.net.sendFloor(_actionPacket(
          s, const MaglisHostAction(kind: MaglisHostActionKind.endForAll)));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    await leaveSession();
  }

  void syncPageToRoom({required int page, required int surah, required int ayah}) {
    final s = _session;
    if (s == null) return;
    s.net.sendPacket(_actionPacket(
      s,
      MaglisHostAction(
        kind: MaglisHostActionKind.syncPage,
        page: page,
        surah: surah,
        ayah: ayah,
      ),
    ));
  }

  MaglisPeerMeta _metaOf(MaglisActiveSession s) => MaglisPeerMeta(
        displayName: _localDisplayName,
        videoOn: s.net.isVideoOn,
        micMuted: s.net.isMicMuted,
        handRaised: s.handRaised,
        isHost: s.isHost,
        screenSharing: s.net.isScreenSharing,
        meetingTitle: s.isHost ? s.title : '',
        needs: s.needs,
        heldBack: s.net.picturesHeldBack,
        gate: s.gate,
        mushafPage: s.mushafPage,
      );

  void _shareMeta(MaglisActiveSession s, MaglisPeerMeta meta) {
    s.sharedMeta = meta;
    s.net.sendPacket(_metaPacket(s, meta));
  }

  static MaglisPacket _metaPacket(MaglisActiveSession s, MaglisPeerMeta meta) =>
      MaglisPacket(
        type: MaglisPacketType.ext,
        senderId: s.localPeerId,
        ts: s.nextStamp(now()),
        extType: MaglisExtType.peerMeta,
        peerMeta: meta,
      );

  static MaglisPacket _chatPacket(
          MaglisActiveSession s, MaglisChatMessage message) =>
      MaglisPacket(
        type: MaglisPacketType.ext,
        senderId: s.localPeerId,
        ts: message.ts,
        extType: MaglisExtType.chat,
        chat: message,
      );

  static MaglisPacket _actionPacket(
          MaglisActiveSession s, MaglisHostAction action) =>
      MaglisPacket(
        type: MaglisPacketType.ext,
        senderId: s.localPeerId,
        ts: s.nextStamp(now()),
        extType: MaglisExtType.hostAction,
        hostAction: action,
      );

  /// Tells somebody we just got connected with who we are, and what we wrote
  /// since they came: it may have been lost with the connection before this
  /// one. What they already have, they ignore.
  void _greet(String peerId) {
    final s = _session;
    if (s == null) return;
    s.net.sendTo(peerId, _metaPacket(s, _metaOf(s)));
    final since = s.knownSince.putIfAbsent(peerId, now);
    final own = [
      for (final message in s.chatMessages)
        if (message.isLocal && message.ts >= since) message,
    ];
    for (final message in own.skip(max(0, own.length - _repeatedMessages))) {
      s.net.sendTo(peerId, _chatPacket(s, message));
    }
  }

  /// Reconnects whatever was lost, e.g. after returning from the background.
  void retryConnections() => _session?.net.retryConnections();

  /// Joins an existing meeting, or tells why that is not possible.
  Future<MaglisJoinResult> verifyAndJoinRoom({
    required String code,
    required int page,
    required int surah,
    required int ayah,
    String? title,
    String? displayName,
    bool startWithVideo = false,
    bool startMuted = false,
  }) async {
    if (QuranTypography.toWesternDigits(code.trim()).length != 5) {
      return MaglisJoinResult.notFound;
    }
    if (displayName != null && displayName.trim().isNotEmpty) {
      _localDisplayName = displayName.trim();
    }
    return _enter(
      code,
      page: page,
      surah: surah,
      ayah: ayah,
      isOurs: false,
      title: title,
      startWithVideo: startWithVideo,
      startMuted: startMuted,
    );
  }

  /// Gives up the meeting that is being started or joined, unless it is [code],
  /// and answers once another can begin.
  Future<void> cancelStart({required String code}) async {
    if (!isStarting || _starting?.roomCode == code) return;
    final ended = Completer<void>();
    void check() {
      if (!isStarting && !ended.isCompleted) ended.complete();
    }

    _sessionNotifier.addListener(check);
    unawaited(leaveSession());
    await ended.future;
    _sessionNotifier.removeListener(check);
  }

  /// Opens a new meeting under a random code (or [customCode] e.g. PMI / scheduled room).
  Future<bool> startSession({
    int page = 1,
    int surah = 1,
    int ayah = 1,
    String? customCode,
    String? title,
    String? displayName,
    bool startWithVideo = false,
    bool startMuted = false,
  }) async {
    if (displayName != null && displayName.trim().isNotEmpty) {
      _localDisplayName = displayName.trim();
    }
    final cleanCustom = customCode != null
        ? QuranTypography.toWesternDigits(customCode.trim())
        : '';
    final code = cleanCustom.length == 5
        ? cleanCustom
        : '${10000 + Random.secure().nextInt(90000)}';
    final result = await _enter(
      code,
      page: page,
      surah: surah,
      ayah: ayah,
      isOurs: true,
      title: title,
      startWithVideo: startWithVideo,
      startMuted: startMuted,
    );
    return result == MaglisJoinResult.success;
  }

  /// One attempt at a time, whoever asks: the sheet can be closed and opened
  /// again meanwhile.
  Future<MaglisJoinResult> _enter(
    String code, {
    required int page,
    required int surah,
    required int ayah,
    required bool isOurs,
    String? title,
    bool startWithVideo = false,
    bool startMuted = false,
  }) async {
    if (isStarting) return MaglisJoinResult.error;
    _startsOwn = isOurs;
    _startCancelled = false;
    _notifySessionChanged();
    MaglisRelayFleet? relays;
    var result = MaglisJoinResult.error;
    try {
      await _leaving;
      await MaglisConfig.load();
      unawaited(MaglisConfig.refreshTurn());
      if (_startCancelled) return result;
      relays = _starting = MaglisRelayFleet(roomCode: code);
      if (!isOurs) {
        result = await relays.findRoom(
          name: _localDisplayName,
          onWaiting: () {
            _isWaitingAtDoor = true;
            _notifySessionChanged();
          },
        );
      }
      if (isOurs || result == MaglisJoinResult.success) {
        result = await _start(
          relays,
          page: page,
          surah: surah,
          ayah: ayah,
          isOurs: isOurs,
          title: title,
          startWithVideo: startWithVideo,
          startMuted: startMuted,
        )
            ? MaglisJoinResult.success
            : MaglisJoinResult.error;
      }
      return result;
    } finally {
      if (result != MaglisJoinResult.success) relays?.dispose();
      _startsOwn = null;
      _starting = null;
      _isWaitingAtDoor = false;
      _notifySessionChanged();
    }
  }

  Future<bool> _start(
    MaglisRelayFleet relays, {
    required int page,
    required int surah,
    required int ayah,
    required bool isOurs,
    String? title,
    bool startWithVideo = false,
    bool startMuted = false,
  }) async {
    if (_startCancelled) return false;
    if (!await MaglisPlatform.requestPermissions(requestCamera: startWithVideo) ||
        _startCancelled) {
      return false;
    }
    void stopIfCancelled() {
      if (_startCancelled) throw StateError('Left while joining');
    }

    MaglisNetworkEngine? net;
    try {
      await leaveSession(resetHardwareAudio: false, cancelPending: false);
      await onPrepareSession?.call();
      stopIfCancelled();

      late final MaglisActiveSession session;
      net = MaglisNetworkEngine(
        localPeerId: relays.localPeerId,
        signaling: relays,
        onBuildSnapshot: _buildSnapshot,
        onPacket: (packet) {
          if (_session == session) _onPacket(packet);
        },
        onChanged: () {
          if (_session == session) _notifySessionChanged();
        },
        onParticipantJoined: () {
          if (_session == session) _onPeerJoined();
        },
        onParticipantLeft: _onPeerLeft,
        onPeerConnected: (id) {
          if (_session == session) _greet(id);
        },
      );
      session = MaglisActiveSession(
        roomCode: relays.roomCode,
        localPeerId: relays.localPeerId,
        net: net,
        page: page,
        cursor: (surah: surah, ayah: ayah, word: null),
        title: title?.trim() ?? '',
        isHost: isOurs,
        startedAt: DateTime.now(),
      );
      _pendingSession = session;
      _watchDoor(session);

      // Throws when no relay can be reached.
      if (isOurs) relays.openReserve();
      await net.start(isMuted: startMuted);
      stopIfCancelled();

      _pendingSession = null;
      if (!isOurs) session.joinedTs = now();
      session.foundHere.addAll(net.remotePeerIds);
      _session = session;
      onSessionStarted?.call(page);

      _notifySessionChanged();
      notifyListeners();
      if (startWithVideo) unawaited(setVideoEnabled(true));
      return true;
    } catch (e, st) {
      if (kDebugMode) debugPrint('Maglis startSession failed: $e\n$st');
      _pendingSession = null;
      await _close(net, resetHardwareAudio: true);
      return false;
    }
  }

  static int _idOf(WordJudged w) =>
      QuranWordId.of(w.surah, w.ayah, w.wordInAyah);

  List<WordJudged> get _shown => onGetJudgedWords?.call() ?? const [];

  /// Whether one of [clears] removed a word recited in [take] or earlier.
  static bool _isCleared(int id, int take, Map<int, int> clears) =>
      clears.entries.any((e) => e.key > take && e.value <= id);

  MaglisPacket _buildSnapshot() {
    final s = _session ?? _pendingSession;
    if (s == null) {
      return MaglisPacket(
          type: MaglisPacketType.snapshot, senderId: localPeerId);
    }
    return MaglisPacket(
      type: MaglisPacketType.snapshot,
      seq: s.seq,
      senderId: s.localPeerId,
      cursor: s.activeReciterId != null ? s.cursor : null,
      cursorRev: s.cursorRev,
      // A newcomer keeps older highlights of their own on their own screen.
      words: [
        for (final w in _shown)
          if (_idOf(w) case final id
              when !_isCleared(id, s.marks[id]?.take ?? 0, s.clears))
            w,
      ],
      takes: s.takes,
      marks: s.marks,
      activeReciterId: s.activeReciterId,
      clears: s.clears,
    );
  }

  void _onPacket(MaglisPacket pkt) {
    final s = _session;
    if (s == null || pkt.senderId == s.localPeerId) return;
    switch (pkt.type) {
      case MaglisPacketType.floorClaim:
        _onFloorClaim(s, pkt);
      case MaglisPacketType.floorRelease:
        _onFloorRelease(s, pkt);
      case MaglisPacketType.recitationUpdate:
        _onRecitationUpdate(s, pkt);
      case MaglisPacketType.snapshot:
        _onSnapshot(s, pkt);
      case MaglisPacketType.ext:
        _onExt(s, pkt);
      case MaglisPacketType.ping ||
            MaglisPacketType.leave ||
            MaglisPacketType.sealed:
        break; // Between the phones themselves.
    }
  }

  void _onExt(MaglisActiveSession s, MaglisPacket pkt) {
    switch (pkt.extType) {
      case MaglisExtType.chat:
        final msg = pkt.chat;
        if (msg == null || msg.text.isEmpty) return;
        if (s.chatMessages.any((m) => m.id == msg.id)) return;
        s.chatMessages.add(msg);
        s.unreadChatCount++;
        _notifySessionChanged();
        notifyListeners();
      case MaglisExtType.peerMeta:
        final meta = pkt.peerMeta;
        if (meta == null) return;
        s.peerMetas[pkt.senderId] = meta;
        _learnName(s, pkt.senderId, meta.displayName);
        // The first one who says so: nobody can take the role over from a host
        // who is here, also not while their connection is down.
        final host = s.hostId;
        if (meta.isHost && !s.net.remotePeerIds.contains(host)) {
          s.hostId = pkt.senderId;
        }
        _learnGate(s, pkt.senderId, meta.gate);
        if (_session != s) return;
        if (meta.isHost && meta.meetingTitle.isNotEmpty && !s.isHost) {
          s.title = meta.meetingTitle;
        }
        _notifySessionChanged();
        notifyListeners();
      case MaglisExtType.hostAction:
        final action = pkt.hostAction;
        if (action == null) return;
        // Who sent it is certain. That they are the host is what they told us
        // when we met, so obey only the one we know as such.
        final senderIsHost = !s.isHost && pkt.senderId == s.hostId;
        switch (action.kind) {
          case MaglisHostActionKind.muteAll || MaglisHostActionKind.muteOne:
            if (!senderIsHost) return;
            if (action.kind == MaglisHostActionKind.muteOne &&
                action.target != s.localPeerId) {
              return;
            }
            final isNews = !s.net.isMicMuted && !s.mutesAfterReciting;
            if (s.isLocalReciting) {
              s.mutesAfterReciting = true; // Never cuts off a recitation.
              if (isNews) s.isHostMuting = true;
              s.isMutedByHost = true;
            } else {
              unawaited(setMicMuted(true));
              s.isMutedByHost = true;
              if (isNews && _leaving == null) onMutedByHost?.call();
            }
          case MaglisHostActionKind.endForAll:
            if (!senderIsHost || _leaving != null) return;
            onEndedByHost?.call();
            unawaited(leaveSession());
          case MaglisHostActionKind.syncPage:
            // Nobody turns the page of the one who is reciting.
            if (s.isLocalReciting) return;
            if ((action.page, action.surah, action.ayah)
                case (final page?, final surah?, final ayah?)) {
              s.page = page;
              onSyncMushafUI?.call(page, surah, ayah);
            }
        }
      case null:
        break;
    }
  }

  /// The newest claim holds the floor, for everyone and in any order of
  /// arrival. Every claim is stamped later than all claims its owner knew.
  void _onFloorClaim(MaglisActiveSession s, MaglisPacket pkt) {
    final cursor = pkt.cursor;
    if (cursor == null || s.clears.containsKey(pkt.ts)) return;
    s.learnTake(pkt.senderId, pkt.seq, pkt.ts);
    final age = now() - s.localFloorClaimTs;
    if (s.isLocalReciting &&
        age >= 0 &&
        age < 500 &&
        s.localPeerId.compareTo(pkt.senderId) < 0) {
      // Both pressed Record within 500ms: the lower peer ID wins, and the
      // other claim counts for nothing.
      s.clears[pkt.ts] = QuranWordId.none;
      _reclaim(s, pkt.ts);
      return;
    }
    final clears = {
      pkt.ts: pkt.keepsAll
          ? QuranWordId.none
          : QuranWordId.of(cursor.surah, cursor.ayah),
    };
    final cleared = _applyClears(s, clears);
    if (pkt.ts < s.claimTs) {
      // Overtaken by a newer claim on its way.
      _show(clearedWords: cleared);
      if (s.isLocalReciting) _remind(s);
      return;
    }
    s.claimTs = pkt.ts;
    if (pkt.ts <= (s.releasedTs[pkt.senderId] ?? 0)) {
      // Its owner has already released it.
      _show(clearedWords: cleared);
      return;
    }
    _yieldFloorTo(s, pkt.senderId, cursor);
    _follow(s, pkt.senderId, cursor, clearedWords: cleared, forcePage: true);
  }

  /// Keeps the floor over a claim that lost, for everyone who followed it.
  void _reclaim(MaglisActiveSession s, int lostTs) {
    _sendClaim(s, max(_stamp(s), lostTs + 1), s.cursor, keepsAll: true);
    s.net.sendPacket(_buildSnapshot());
  }

  /// Someone recites or thinks nobody does, without knowing of the newest
  /// claim. If they know a newer one, they answer the same way.
  void _remind(MaglisActiveSession s) {
    final time = now();
    if ((time - s.lastRemindTs).abs() < 300) return;
    s.lastRemindTs = time;
    if (s.isLocalReciting) s.net.sendFloor(s.localClaim!);
    s.net.sendPacket(_buildSnapshot());
  }

  void _onFloorRelease(MaglisActiveSession s, MaglisPacket pkt) {
    // One that comes late must not hide a newer one.
    s.releasedTs.update(pkt.senderId, (known) => max(known, pkt.ts),
        ifAbsent: () => pkt.ts);
    if (s.activeReciterId == pkt.senderId && pkt.ts > s.claimTs) {
      _clearRemoteFloor(s);
    }
  }

  void _onRecitationUpdate(MaglisActiveSession s, MaglisPacket pkt) {
    int start = -1, take = s.claimTs;
    s.takes[pkt.senderId]?.forEach((seq, ts) {
      if (seq < pkt.seq && seq > start) (start, take) = (seq, ts);
    });
    final words = [
      for (final w in pkt.words)
        if (_isNewer(s, _idOf(w), (take: take, rev: pkt.seq))) w,
    ];
    final cursor = pkt.cursor;
    final holder = s.activeReciterId ?? s.lastClaimant;
    final isHolder = holder == null || holder == pkt.senderId;
    if (cursor != null && isHolder && pkt.seq >= s.cursorRev) {
      s.cursorRev = pkt.seq;
      _follow(s, pkt.senderId, cursor, words: words);
      return;
    }
    // Late words of a take that was stopped or replaced: colors only.
    _show(words: words);
    if (cursor != null &&
        !isHolder &&
        (now() - s.lastFloorClaimTs).abs() >= 1500) {
      _remind(s); // They missed the newest claim.
    }
  }

  void _onSnapshot(MaglisActiveSession s, MaglisPacket pkt) {
    final reciter = pkt.activeReciterId;
    final cursor = pkt.cursor;
    final newestClaim = pkt.clears.keys.fold(0, max);
    final isNews = newestClaim > s.claimTs;
    // A newcomer's own older highlights stay on their screen.
    final isNewcomer = s.clears.isEmpty;
    final cleared = _applyClears(s, pkt.clears);
    s.claimTs = max(s.claimTs, newestClaim);
    pkt.takes.forEach((id, claims) =>
        claims.forEach((seq, ts) => s.learnTake(id, seq, ts)));
    final claimant = s.lastClaimant;
    final hasStopped = reciter == null &&
        claimant != null &&
        newestClaim >= s.claimTs &&
        (isNews || claimant == pkt.senderId);
    // Remembered, as others may still send older news about them.
    if (hasStopped) s.releasedTs[claimant] = s.claimTs;
    final shown = {for (final w in _shown) _idOf(w)};
    final words = [
      for (final w in pkt.words)
        // Highlights from before the meeting only fill gaps.
        if ((_idOf(w), pkt.marks[_idOf(w)]!) case (final id, final mark)
            when (mark.take > 0 || !shown.contains(id)) &&
                _isNewer(s, id, mark))
          w,
    ];

    final isFollowing = reciter != null &&
        cursor != null &&
        reciter != s.localPeerId &&
        newestClaim >= s.claimTs &&
        (isNews ||
            reciter == pkt.senderId ||
            (s.activeReciterId ?? reciter) == reciter) &&
        (reciter == pkt.senderId ||
            (s.releasedTs[reciter] ?? -1) < s.claimTs) &&
        (isNews ||
            s.activeReciterId != reciter ||
            pkt.cursorRev >= s.cursorRev);
    if (isFollowing) {
      if (s.isLocalReciting) _yieldFloorTo(s, reciter, cursor);
      s.cursorRev = pkt.cursorRev;
    }
    _show(clearedWords: isNewcomer ? const [] : cleared, words: words);
    if (isFollowing) {
      _follow(s, reciter, cursor, forcePage: true);
    } else if (s.isLocalReciting) {
      // They missed our claim, or took the floor and gave it back meanwhile.
      if (isNews) {
        _reclaim(s, newestClaim);
      } else if (reciter != s.localPeerId) {
        _remind(s);
      }
    } else if (s.activeReciterId != null && hasStopped) {
      _clearRemoteFloor(s);
    }
  }

  /// Learns [clears] and returns the words shown here that they remove.
  List<WordJudged> _applyClears(MaglisActiveSession s, Map<int, int> clears) {
    final news = {
      for (final e in clears.entries)
        // The higher one wins: a claim can turn out to clear nothing.
        if (e.value > (s.clears[e.key] ?? -1)) e.key: e.value,
    };
    if (news.isEmpty) return const [];
    s.clears.addAll(news);
    final cleared = [
      for (final w in _shown)
        if (_idOf(w) case final id
            when _isCleared(id, s.marks[id]?.take ?? 0, news))
          w,
    ];
    s.marks.removeWhere((id, mark) => _isCleared(id, mark.take, news));
    return cleared;
  }

  /// Notes the version of a received word. False for one we already have or
  /// that was cleared since.
  bool _isNewer(MaglisActiveSession s, int id, MaglisMark mark) {
    final own = s.marks[id];
    if (own != null &&
        (own.take > mark.take ||
            (own.take == mark.take && own.rev >= mark.rev))) {
      return false;
    }
    if (_isCleared(id, mark.take, s.clears)) return false;
    s.marks[id] = mark;
    return true;
  }

  void _yieldFloorTo(
      MaglisActiveSession s, String peerId, MaglisCursor cursor) {
    s.lastFloorClaimTs = now();
    s.cursorRev = 0;
    s.activeReciterId = peerId;
    s.net.updateActiveFloor(peerId);
    _muteAgain(s);
    onRemoteFloorClaimed?.call(cursor.surah, cursor.ayah);
  }

  void _clearRemoteFloor(MaglisActiveSession s) {
    s.activeReciterId = null;
    s.net.updateActiveFloor(null);
    _notifySessionChanged();
    notifyListeners();
    onRemoteRecitationProgress?.call(
      const HighlightPacket(source: HighlightSource.maglis, isActive: false),
    );
  }

  /// Changes highlights without moving the cursor.
  void _show({
    List<WordJudged> words = const [],
    List<WordJudged> clearedWords = const [],
  }) {
    if (words.isEmpty && clearedWords.isEmpty) return;
    onRemoteRecitationProgress?.call(
      HighlightPacket(
        source: HighlightSource.maglis,
        words: words,
        clearedWords: clearedWords,
        updateCoordinate: false,
      ),
    );
  }

  /// Moves to the reciter's cursor and page, and paints the words they sent.
  void _follow(
    MaglisActiveSession s,
    String reciter,
    MaglisCursor cursor, {
    List<WordJudged> words = const [],
    List<WordJudged> clearedWords = const [],
    bool forcePage = false,
  }) {
    final reciterChanged = s.activeReciterId != reciter;
    s.cursor = cursor;
    if (reciterChanged) {
      s.activeReciterId = reciter;
      s.net.updateActiveFloor(reciter);
      _muteAgain(s);
    }
    if (reciterChanged || forcePage) _notifySessionChanged();
    notifyListeners();
    final page = onFindPage?.call(cursor.surah, cursor.ayah);
    if (page != null && (forcePage || page != s.page)) {
      s.page = page;
      onSyncMushafUI?.call(page, cursor.surah, cursor.ayah);
    }
    onRemoteRecitationProgress?.call(
      HighlightPacket(
        source: HighlightSource.maglis,
        surah: cursor.surah,
        ayah: cursor.ayah,
        leadWord: cursor.word,
        clearLeadWord: cursor.word == null,
        words: words,
        clearedWords: clearedWords,
        isActive: true,
      ),
    );
  }

  /// Identifies a claim or release. Device clocks can be too coarse to tell two
  /// simultaneous presses apart, so the last three digits are random.
  static int _stamp(MaglisActiveSession s) => max(
        now() * 1000 + Random().nextInt(1000),
        max(s.claimTs, s.releasedTs[s.localPeerId] ?? 0) + 1,
      );

  void _sendClaim(MaglisActiveSession s, int ts, MaglisCursor cursor,
      {bool keepsAll = false}) {
    final first =
        keepsAll ? QuranWordId.none : QuranWordId.of(cursor.surah, cursor.ayah);
    s.clears[ts] = first;
    s.learnTake(s.localPeerId, s.seq, ts);
    s.marks.removeWhere((id, _) => id >= first);
    s.claimTs = ts;
    s.cursorRev = 0;
    s.net.sendFloor(
      s.localClaim = MaglisPacket(
        type: MaglisPacketType.floorClaim,
        senderId: s.localPeerId,
        cursor: cursor,
        seq: s.seq,
        ts: ts,
        keepsAll: keepsAll,
      ),
    );
  }

  /// Called when the local user presses Record to start reciting
  Future<void> claimFloor({
    required int surah,
    required int ayah,
    int activeWord = 0,
  }) async {
    final s = _session;
    if (s == null) return;
    final time = now();
    s.localFloorClaimTs = time;
    s.lastFloorClaimTs = time;
    s.activeReciterId = s.localPeerId;
    s.cursor = (surah: surah, ayah: ayah, word: activeWord);
    s.net.updateActiveFloor(s.localPeerId);
    _sendClaim(s, _stamp(s), s.cursor);
    if (s.net.isMicMuted) s.mutesAfterReciting = true;
    s.isMutedByHost = false;
    s.net.setMicMuted(false);
    _notifySessionChanged();
    notifyListeners();
  }

  /// Reciting opened the microphone of somebody who had muted it.
  void _muteAgain(MaglisActiveSession s) {
    if (!s.mutesAfterReciting) return;
    s.mutesAfterReciting = false;
    s.net.setMicMuted(true);
    if (!s.isHostMuting) return;
    s.isHostMuting = false;
    if (_leaving == null) onMutedByHost?.call();
  }

  /// Called when the local user stops recording
  void releaseFloor() {
    final s = _session;
    if (s == null || !s.isLocalReciting) return;
    s.activeReciterId = null;
    s.localFloorClaimTs = 0;
    s.net.updateActiveFloor(null);
    _muteAgain(s);
    final ts = s.releasedTs[s.localPeerId] = _stamp(s);
    s.net.sendFloor(
      MaglisPacket(
        type: MaglisPacketType.floorRelease,
        senderId: s.localPeerId,
        ts: ts,
      ),
    );
    _notifySessionChanged();
    notifyListeners();
  }

  /// Sends the reciter's [cursor] and the [words] judged since the last call.
  /// A null [cursor] sends late words of a take that has already ended.
  void broadcastRecitation(MaglisCursor? cursor, List<WordJudged> words) {
    final s = _session;
    if (s == null) return;
    if (cursor != null && !s.isLocalReciting) return;
    if (words.isEmpty && (cursor == null || cursor == s.cursor)) return;
    s.seq++;
    for (final w in words) {
      s.marks[_idOf(w)] = (take: s.localClaim?.ts ?? 0, rev: s.seq);
    }
    if (cursor != null) {
      s.cursor = cursor;
      s.cursorRev = s.seq;
    }
    s.net.sendPacket(
      MaglisPacket(
        type: MaglisPacketType.recitationUpdate,
        seq: s.seq,
        senderId: s.localPeerId,
        cursor: cursor,
        words: words,
      ),
    );
  }

  /// For a browser tab that is being closed: there is no time to leave.
  void sayGoodbye() => _session?.net.sayGoodbye();

  /// Leaves the meeting, and one that is being joined unless [cancelPending] is
  /// off. Asked again meanwhile, it answers when the first one is done.
  Future<void> leaveSession({
    bool resetHardwareAudio = true,
    bool cancelPending = true,
  }) async {
    if (cancelPending && isStarting) {
      _startCancelled = true;
      // Ends its wait for the relays; [_start] cleans up the rest.
      if (_pendingSession == null) _starting?.dispose();
      unawaited(_pendingSession?.net.dispose());
    }
    final session = _session;
    if (session == null || _leaving != null) return _leaving;
    final left = Completer<void>();
    _leaving = left.future;
    try {
      await onBeforeSessionDisposed?.call().timeout(_patience);
    } catch (_) {}
    _session = null;
    session.stopTimers();
    _showSpeakers();
    onSessionEnded?.call();
    onRemoteRecitationProgress?.call(
      const HighlightPacket(source: HighlightSource.maglis, isActive: false),
    );
    await _close(session.net, resetHardwareAudio: resetHardwareAudio);
    _leaving = null;
    left.complete();
    _notifySessionChanged();
    notifyListeners();
  }

  static Future<void> _close(
    MaglisNetworkEngine? net, {
    required bool resetHardwareAudio,
  }) async {
    try {
      await net?.dispose();
    } catch (_) {}
    if (!resetHardwareAudio) return;
    try {
      await MaglisPlatform.resetAudio().timeout(_patience);
    } catch (_) {}
  }
}

/// MaglisActiveSession
///
/// Encapsulates the live state of an active Maglis room session (Noscall pattern).
/// Instantiated fresh upon room entry and disposed completely upon room exit,
/// guaranteeing zero state leakage, zero lingering timers, and zero memory leaks.
class MaglisActiveSession {
  final String roomCode;
  final String localPeerId;
  final MaglisNetworkEngine net;

  int seq = 0;
  String? activeReciterId;

  /// Local epoch timestamp (ms) when the local user last pressed Record (claimFloor).
  /// Used to distinguish true <500ms simultaneous button-press glare from deliberate takeovers
  /// without relying on remote peer wall-clock synchronization.
  int localFloorClaimTs = 0;

  /// Whether the microphone was muted before the local user began to recite.
  bool mutesAfterReciting = false;

  /// Whether that is news to them, as the host wants it.
  bool isHostMuting = false;

  /// Local epoch timestamp (ms) when the most recent floor claim (local or remote) was accepted.
  /// Used to fence out stale in-flight recitationUpdate packets from a preempted reciter.
  int lastFloorClaimTs = 0;

  /// Local timestamp (ms) of the last [MaglisController._remind].
  int lastRemindTs = 0;

  /// Our own latest claim, sent again to a reciter who missed it.
  MaglisPacket? localClaim;

  /// Stamp of the newest claim known here.
  int claimTs = 0;

  /// Every claim made in this room -> the first word ID it cleared,
  /// or [QuranWordId.none].
  final Map<int, int> clears = {};

  /// Each reciter's claims, by the number of the last packet before them.
  final Map<String, Map<int, int>> takes = {};

  /// The version of every highlight that came from this meeting, by word ID.
  final Map<int, MaglisMark> marks = {};

  /// The reciter's packet that [cursor] comes from.
  int cursorRev = 0;

  /// Origin time of each peer's latest release.
  final Map<String, int> releasedTs = {};

  /// Who made the newest claim, whether or not they still recite.
  String? get lastClaimant => takes.keys
      .where((id) => takes[id]!.containsValue(claimTs))
      .firstOrNull;

  void learnTake(String peerId, int seq, int ts) =>
      (takes[peerId] ??= {}).update(seq, (known) => max(known, ts),
          ifAbsent: () => ts);

  /// When we entered somebody else's room (local ms), null in our own.
  int? joinedTs;

  int page;
  MaglisCursor cursor;

  String title;
  final bool isHost;
  final DateTime startedAt;
  bool handRaised = false;

  /// The page of the Mushaf we have open, null while it is closed.
  int? mushafPage;
  final Map<String, MaglisPeerMeta> peerMetas = {};

  /// What the others were last told about us.
  MaglisPeerMeta? sharedMeta;

  /// Which of the others is the host.
  String? hostId;
  MaglisGate gate = const MaglisGate();

  /// By peer ID, who wants to come in.
  final Map<String, ({String name, bool isInside, Timer timer})> knocks = {};
  final Set<String> declined = {};

  /// Whose pictures we do not show in full, as the others know it.
  Map<String, MaglisNeeds> needs = const {};
  Timer? needsTimer;

  /// When each of the others was first here (local ms), also if they left.
  final Map<String, int> knownSince = {};

  bool isMutedByHost = false;

  /// We are the host and ended the meeting for everyone.
  bool endsForAll = false;

  /// Who was here when we came, as long as they are.
  final Set<String> foundHere = {};

  /// Whose coming was told, as long as they are here.
  final Set<String> announced = {};

  /// Those who came and have not given a name yet.
  final Map<String, Timer> nameTimers = {};

  /// The last name each of the others gave, also if they left.
  final Map<String, String> names = {};

  late final MaglisSpeaking speaking = MaglisSpeaking(localPeerId);
  Timer? lookTimer;

  void stopTimers() {
    needsTimer?.cancel();
    lookTimer?.cancel();
    needsTimer = lookTimer = null;
    for (final timer in nameTimers.values) {
      timer.cancel();
    }
    nameTimers.clear();
    for (final knock in knocks.values) {
      knock.timer.cancel();
    }
  }

  int _lastStamp = 0;

  /// Later than every one before, even if the device's clock was set back:
  /// others drop what looks older than what they have.
  int nextStamp(int now) => _lastStamp = max(now, _lastStamp + 1);
  final List<MaglisChatMessage> chatMessages = [];
  int unreadChatCount = 0;

  MaglisActiveSession({
    required this.roomCode,
    required this.localPeerId,
    required this.net,
    required this.page,
    required this.cursor,
    this.title = '',
    this.isHost = false,
    DateTime? startedAt,
  }) : startedAt = startedAt ?? DateTime.now();

  bool get isLocalReciting => activeReciterId == localPeerId;
  bool get isRemoteReciting =>
      activeReciterId != null && activeReciterId != localPeerId;
}
