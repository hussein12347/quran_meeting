import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../maglis_controller.dart';
import '../network/maglis_signal.dart';
import 'friend_line.dart';
import 'friend_ring.dart';
import 'friend_store.dart';

enum FriendCallState { ringingThere, ringingHere, joining }

/// Why a call came to nothing.
enum FriendCallEnd { noAnswer, declined, busy, full, failed }

/// One of two friends asks the other one into the meeting [code]. Without a
/// code they ask to be let into the meeting the other one is in.
class FriendCall {
  final String id;
  final MaglisFriend friend;
  final String code;
  final FriendCallState state;

  const FriendCall(this.id, this.friend, this.code, this.state);

  bool get asksToJoin => code.isEmpty;
}

/// Somebody in the meeting wants to be friends.
typedef FriendRequest = ({String peerId, MaglisFriend friend});

/// The people we met in a meeting and agreed to stay in touch with: who of them
/// has the app open right now, and calling them into a meeting.
///
/// There is no server and no account. Friends know each other by a key that
/// never leaves the device, and tell each other themselves when they come and
/// go. Nothing can reach somebody whose app is closed.
class MaglisFriends extends ChangeNotifier {
  static final MaglisFriends instance = MaglisFriends(
    maglis: MaglisController.instance,
    store: FriendStore(),
    openLine: RelayFriendLine.new,
  );

  final MaglisController _maglis;
  final FriendStore _store;
  final FriendLineOpener _openLine;

  MaglisFriends({
    required MaglisController maglis,
    required FriendStore store,
    required FriendLineOpener openLine,
  })  : _maglis = maglis,
        _store = store,
        _openLine = openLine;

  /// How often friends who are here tell each other so. Whoever was silent for
  /// [_goneAfter] beats is gone. Every [_helloEvery] beats those who seem to be
  /// away hear of us, too: it may be us who missed them.
  static const Duration _beatInterval = Duration(seconds: 45);
  static const int _goneAfter = 3, _helloEvery = 8;

  /// A call rings this often, for 48 seconds. Every ring is a message of its
  /// own, so losing one does not matter, and whoever hears none for a while
  /// knows that the caller is gone.
  static const Duration _ringInterval = Duration(seconds: 4);
  static const Duration _ringSilence = Duration(seconds: 13);
  static const int _mostRings = 12;

  static const int _mostAsks = 20, _mostAnswers = 20;

  /// Joins the meeting with this code. Returns whether that worked.
  Future<bool> Function(String code)? onJoin;
  void Function(MaglisFriend friend)? onAdded;
  void Function(MaglisFriend friend, FriendCallEnd reason)? onCallEnded;

  late final String _id = MaglisIdentity.saved('friends', _store.privateKey).id;
  bool _isStarted = false, _isReady = false;
  bool _isAppVisible = true;
  FriendLine? _line;
  Timer? _beatTimer;
  int _beats = 0;

  /// The beat at which we last heard from those who are here.
  final Map<String, int> _heard = {};

  /// Which person of a meeting they are, for those who are in the same one.
  final Map<String, String> _marks = {};
  String? _toldMark;

  /// By peer ID: the word that came with our request.
  final Map<String, String> _asked = {};
  final List<FriendRequest> _requests = [];
  final Set<String> _declined = {};

  FriendCall? _call;
  Timer? _callTimer;

  /// Whether the meeting goes on without the one we are calling.
  bool _staysHere = false;

  /// What we said to calls, as they ring until they have heard it.
  final Map<String, (String type, Map<String, dynamic> more)> _answers = {};

  /// First those we called lately, then who is here, then the newest friends.
  List<MaglisFriend> get friends {
    final lately = _now - const Duration(days: 7).inMilliseconds;
    (int, int) placeOf(MaglisFriend friend) => friend.calledAt > lately
        ? (2, friend.calledAt)
        : isOnline(friend)
            ? (1, friend.calledAt)
            : (0, friend.addedAt);
    return List.of(_store.friends)
      ..sort((a, b) {
        final (groupA, timeA) = placeOf(a);
        final (groupB, timeB) = placeOf(b);
        if (groupA != groupB) return groupB - groupA;
        if (timeA != timeB) return timeB.compareTo(timeA);
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch;

  bool isOnline(MaglisFriend friend) => _heard.containsKey(friend.id);
  bool isInMeeting(MaglisFriend friend) =>
      isOnline(friend) && _marks.containsKey(friend.id);
  List<FriendRequest> get requests => List.unmodifiable(_requests);
  FriendCall? get call => _call;

  @visibleForTesting
  void showForTesting({
    List<MaglisFriend> friends = const [],
    Set<String> online = const {},
    Set<String> inMeeting = const {},

    /// Those in our own meeting, with their peer ID there.
    Map<String, String> besideUs = const {},
    Set<String> asked = const {},
    List<FriendRequest> requests = const [],
    FriendCall? call,
  }) {
    _store.friends = List.of(friends);
    _heard
      ..clear()
      ..addAll({for (final id in online) id: _beats});
    _marks
      ..clear()
      ..addAll({for (final id in inMeeting) id: ''})
      ..addAll(besideUs.map((id, peer) => MapEntry(id, _markOf(peer))));
    _asked
      ..clear()
      ..addAll({for (final peer in asked) peer: ''});
    _requests
      ..clear()
      ..addAll(requests);
    _call = call;
    notifyListeners();
  }

  // ── Being here ────────────────────────────────────────────────────────────

  Future<void> start() async {
    if (_isStarted) return;
    _isStarted = true;
    try {
      await _store.load();
    } catch (e) {
      if (kDebugMode) debugPrint('[MaglisFriends] $e');
      _isStarted = false;
      return;
    }
    _isReady = true;
    _toldMark = _ownMark;
    _maglis.onWhisper = _onWhisper;
    _maglis.sessionListenable.addListener(_onMeetingChanged);
    _follow();
    notifyListeners();
  }

  /// Off while the app is in the background, where the system stops it.
  set isAppVisible(bool value) {
    if (_isAppVisible == value) return;
    _isAppVisible = value;
    if (!value && !_maglis.inSession) {
      if (_call?.state == FriendCallState.ringingHere) _finishCall();
      // Nobody gets into a meeting without seeing it.
      if (_call case FriendCall(state: FriendCallState.ringingThere)) hangUp();
    }
    _follow();
  }

  /// Whoever has no friends needs no connection. Whoever calls or is in a
  /// meeting keeps it, to look something up in another app meanwhile.
  void _follow() {
    final isWanted = _isReady &&
        (_isAppVisible ||
            _maglis.inSession ||
            _call?.state == FriendCallState.ringingThere) &&
        (_store.friends.isNotEmpty || _store.asks.isNotEmpty);
    if (isWanted == (_line != null)) return;
    if (isWanted) {
      _line = _openLine(
        privateKey: _store.privateKey,
        knows: (id) => _friend(id) != null || _store.asks.isNotEmpty,
        onMessage: _onMessage,
        onOpen: () {
          _tell('hi', _store.friends);
          // An answer may have come before we could hear it.
          _asked.forEach(_whisperAsk);
        },
      )..open();
      _beatTimer = Timer.periodic(_beatInterval, (_) => _beat());
    } else {
      _tell('bye', _online);
      _beatTimer?.cancel();
      unawaited(_line!.close());
      _line = null;
      _heard.clear();
      _marks.clear();
      notifyListeners();
    }
  }

  /// Asks those who seem to be away whether they are.
  void lookAround() =>
      _tell('hi', _store.friends.where((friend) => !isOnline(friend)));

  void _beat() {
    _beats++;
    _line?.check();
    final before = _heard.length;
    _heard.removeWhere((_, beat) => _beats - beat >= _goneAfter);
    if (_beats % _helloEvery == 0) {
      _tell('hi', _store.friends);
    } else {
      _tell('here', [
        for (final friend in _store.friends)
          if (isOnline(friend) || friend.token != null) friend,
      ]);
    }
    if (_heard.length != before) notifyListeners();
  }

  Iterable<MaglisFriend> get _online => _store.friends.where(isOnline);

  MaglisFriend? _friend(String id) =>
      _store.friends.where((friend) => friend.id == id).firstOrNull;

  /// Every message says our name, and who we are in the meeting we are in.
  void _tell(
    String type,
    Iterable<MaglisFriend> to, [
    Map<String, dynamic> more = const {},
  ]) {
    final message = {
      't': type,
      'n': _maglis.localDisplayName,
      'p': ?_ownMark,
      ...more,
    };
    final known = [
      for (final friend in to)
        if (friend.token == null) friend.id,
    ];
    if (known.isNotEmpty) _line?.send(message, known);
    for (final friend in to) {
      if (friend.token case final token?) {
        _line?.send({...message, 'k': token}, [friend.id]);
      }
    }
  }

  void _onMessage(String from, Map<String, dynamic> message) {
    final token = message['k'], name = MaglisFriend.cleanName(message['n']);
    final isAnswer = _store.asks.remove(token);
    // Answered: once removed, they need a new yes from us.
    if (isAnswer) _asked.removeWhere((_, word) => word == token);
    var friend = _friend(from);
    if (friend == null) {
      if (!isAnswer) return;
      friend = _add(MaglisFriend(id: from, name: name));
      _tell('here', [friend]);
      onAdded?.call(friend);
    } else if (friend.rename(name) || isAnswer || friend.token != null) {
      friend.token = null;
      _save();
    }

    final type = message['t'];
    if (type == 'bye') {
      _heard.remove(from);
      _marks.remove(from);
    } else {
      _heard[from] = _beats;
      final mark = message['p'];
      mark is String ? _marks[from] = mark : _marks.remove(from);
    }
    if (type == 'hi') _tell('here', [friend]);
    if (message['c'] case final String id) {
      switch (type) {
        case 'ring':
          if (message['r'] case final String code) _onRing(friend, id, code);
        case 'stop':
          _onStop(friend, id);
        case 'yes' || 'no' || 'busy' || 'full' || 'gone':
          _onAnswer(friend, id, type as String, message['r']);
      }
    }
    notifyListeners();
  }

  // ── Becoming friends ──────────────────────────────────────────────────────

  /// Whether this person of our meeting is a friend already.
  MaglisFriend? friendBehind(String peerId) {
    final mark = _markOf(peerId);
    return _store.friends.where((f) => _marks[f.id] == mark).firstOrNull;
  }

  bool isAsked(String peerId) => _asked.containsKey(peerId);

  /// Asks somebody in our meeting to be friends. Can be repeated.
  void ask(String peerId) {
    if (!_isReady) return;
    final token = _asked[peerId] ??= _newWord();
    if (!_store.asks.contains(token)) {
      _store.asks.add(token);
      if (_store.asks.length > _mostAsks) _store.asks.removeAt(0);
      _save();
    }
    _whisperAsk(peerId, token);
    _follow(); // The answer comes that way.
    notifyListeners();
  }

  void _whisperAsk(String peerId, String token) => _maglis.whisper(
      peerId, {'friend': _id, 'n': _maglis.localDisplayName, 'k': token});

  static final RegExp _isId = RegExp(r'^[0-9a-f]{64}$');

  void _onWhisper(String peerId, Map<String, dynamic> data) {
    final id = data['friend'], token = data['k'];
    if (id is! String || token is! String) return;
    if (!_isId.hasMatch(id) || id == _id) return;
    if (_declined.contains(id) || _declined.contains(peerId)) return;
    final friend = MaglisFriend(
        id: id, name: MaglisFriend.cleanName(data['n']), token: token);
    // They may have removed us, or lost their list.
    if (_friend(id) case final known?) {
      known
        ..rename(friend.name)
        ..token = token;
      _save();
      return _tell('hi', [known]);
    }
    // One request from each person.
    _requests.removeWhere(
        (request) => request.friend.id == id || request.peerId == peerId);
    _requests.add((peerId: peerId, friend: friend));
    if (isAsked(peerId)) {
      return answerRequest(_requests.last, isWelcome: true);
    }
    notifyListeners();
  }

  void answerRequest(FriendRequest request, {required bool isWelcome}) {
    if (!_requests.remove(request)) return;
    if (isWelcome) {
      final friend = _add(request.friend);
      _follow();
      _tell('hi', [friend]);
      onAdded?.call(friend);
    } else {
      _declined.addAll([request.friend.id, request.peerId]);
    }
    notifyListeners();
  }

  /// They are not told. For them we are away from now on.
  void remove(MaglisFriend friend) {
    if (_call?.friend.id == friend.id) hangUp();
    _tell('bye', [friend]);
    _store.friends.removeWhere((other) => other.id == friend.id);
    _heard.remove(friend.id);
    _marks.remove(friend.id);
    _save();
    _follow();
    notifyListeners();
  }

  /// Only for us. With an empty name they are called what they call themselves.
  void setAlias(MaglisFriend friend, String alias) {
    friend.alias = MaglisFriend.cleanName(alias);
    _save();
    notifyListeners();
  }

  MaglisFriend _add(MaglisFriend friend) {
    _store.friends.add(friend..addedAt = _now);
    _save();
    return friend;
  }

  void _save() => unawaited(_store.save().catchError((_) {}));

  static String _newWord() => MaglisCrypto.randomHex32().substring(0, 32);

  /// Not the peer ID itself: the relays see that one.
  static String _markOf(String peerId) =>
      '${sha256.convert(utf8.encode('friend $peerId'))}'.substring(0, 16);

  String? get _ownMark =>
      _maglis.inSession ? _markOf(_maglis.localPeerId) : null;

  void _onMeetingChanged() {
    switch (_call) {
      // We left, or went into another meeting than theirs.
      case FriendCall(state: FriendCallState.ringingThere) && final call
          when _maglis.roomCode != call.code:
        _tell('stop', [call.friend], {'c': call.id});
        _finishCall();
      case FriendCall(state: FriendCallState.ringingHere, asksToJoin: true) &&
              final call
          when !_maglis.inSession:
        _answer(call.friend, call.id, 'gone');
        _finishCall();
      default:
    }
    final mark = _ownMark;
    if (mark == _toldMark) return;
    _toldMark = mark;
    // Everybody has another peer ID in the next meeting.
    _asked.clear();
    _declined.clear();
    _tell('here', _online);
    _follow();
  }

  // ── Calling ───────────────────────────────────────────────────────────────

  /// Rings [friend] until they answer. We are in the meeting already, so that
  /// they find it as soon as they accept. If nobody comes, a meeting that was
  /// only opened for them ends; one that was there before [staysHere].
  void ring(MaglisFriend friend, {bool staysHere = false}) {
    if (!_maglis.inSession || !_isReady || _call != null) return;
    _staysHere = staysHere;
    _ring(friend, _maglis.roomCode);
  }

  /// Asks [friend] until they let us into the meeting they are in.
  void askToJoin(MaglisFriend friend) {
    if (!_maglis.inSession && !_maglis.isStarting) _ring(friend, '');
  }

  void _ring(MaglisFriend friend, String code) {
    if (!_isReady || _call != null) return;
    final call = _begin(
        FriendCall(_newWord(), friend, code, FriendCallState.ringingThere));
    int rings = 0;
    void ringOnce() {
      if (rings++ >= _mostRings) {
        _tell('stop', [friend], {'c': call.id});
        return _giveUp(call, FriendCallEnd.noAnswer);
      }
      _tell('ring', [friend], {'c': call.id, 'r': call.code});
    }

    _callTimer = Timer.periodic(_ringInterval, (_) => ringOnce());
    ringOnce();
    notifyListeners();
  }

  FriendCall _begin(FriendCall call) {
    call.friend.calledAt = _now;
    _save();
    return _call = call;
  }

  void _onRing(MaglisFriend friend, String id, String code) {
    if (_answers[id] case (final type, final more)?) {
      return _tell(type, [friend], more); // They have not heard it yet.
    }
    final call = _call;
    if (call?.id == id) {
      if (call!.state == FriendCallState.ringingHere) _expectNextRing();
      return;
    }
    if (code.isEmpty) return _onAskToJoin(friend, id);
    final isBoth = call?.state == FriendCallState.ringingThere &&
        call?.friend.id == friend.id;
    // We called each other in the same moment: the lower ID stays where it is,
    // and the other one comes. Whoever wants to join comes anyway.
    if (isBoth && !call!.asksToJoin && _id.compareTo(friend.id) < 0) return;
    if (_maglis.inSession && _maglis.roomCode == code) {
      return _answer(friend, id, 'yes');
    }
    if (!isBoth && (call != null || _maglis.inSession || _maglis.isStarting)) {
      return _answer(friend, id, 'busy');
    }
    _begin(FriendCall(id, friend, code, FriendCallState.ringingHere));
    _expectNextRing();
    isBoth ? unawaited(accept()) : FriendRing.start();
  }

  /// Makes no sound: we are in the middle of a meeting.
  void _onAskToJoin(MaglisFriend friend, String id) {
    if (!_maglis.inSession) return _answer(friend, id, 'gone');
    if (_maglis.participantCount >= 4) return _answer(friend, id, 'full');
    if (_call != null) return; // They ask again in a moment.
    _begin(FriendCall(id, friend, '', FriendCallState.ringingHere));
    _expectNextRing();
    _maglis.onJoinRequest?.call();
  }

  void _expectNextRing() {
    _callTimer?.cancel();
    _callTimer = Timer(_ringSilence, _finishCall);
  }

  void _answer(MaglisFriend friend, String id, String type, {String? code}) {
    final more = {'c': id, 'r': ?code};
    _remember(id, type, more);
    _tell(type, [friend], more);
  }

  void _remember(String id, String type, Map<String, dynamic> more) {
    _answers[id] = (type, more);
    if (_answers.length > _mostAnswers) _answers.remove(_answers.keys.first);
  }

  Future<void> accept() async {
    final call = _call;
    if (call == null || call.state != FriendCallState.ringingHere) return;
    if (call.asksToJoin) {
      _answer(call.friend, call.id, 'yes', code: _maglis.roomCode);
      return _finishCall();
    }
    _answer(call.friend, call.id, 'yes');
    await _join(call, call.code);
  }

  Future<void> _join(FriendCall call, String code) async {
    _callTimer?.cancel();
    FriendRing.stop();
    _call = FriendCall(call.id, call.friend, code, FriendCallState.joining);
    notifyListeners();
    var isIn = false;
    try {
      isIn = await onJoin?.call(code) ?? false;
    } catch (_) {}
    if (_call?.id != call.id) return; // Ended meanwhile.
    _finishCall();
    if (!isIn) onCallEnded?.call(call.friend, FriendCallEnd.failed);
  }

  /// Declines, or gives up calling or joining.
  void hangUp() {
    final call = _call;
    if (call == null) return;
    // They hear of it first: ending the call can close the line.
    switch (call.state) {
      case FriendCallState.ringingHere:
        _answer(call.friend, call.id, 'no');
        _finishCall();
      case FriendCallState.ringingThere:
        _tell('stop', [call.friend], {'c': call.id});
        _finishCall();
        _leaveRoomOf(call);
      case FriendCallState.joining:
        _finishCall();
        unawaited(_maglis.leaveSession());
    }
  }

  void _onStop(MaglisFriend friend, String id) {
    // A ring that comes late does not start it again.
    _remember(id, 'no', {'c': id});
    final call = _call;
    if (call?.id != id || call?.friend.id != friend.id) return;
    if (call!.state == FriendCallState.ringingThere) return;
    _finishCall();
    // They gave up while we were on our way.
    if (call.state == FriendCallState.joining) {
      unawaited(_maglis.leaveSession());
    }
  }

  void _onAnswer(MaglisFriend friend, String id, String answer, Object? code) {
    final call = _call;
    if (call?.id != id || call?.friend.id != friend.id) return;
    if (call!.state != FriendCallState.ringingThere) return;
    if (answer == 'yes') {
      if (!call.asksToJoin) return _finishCall();
      if (code is String) return unawaited(_join(call, code));
    }
    _giveUp(
      call,
      switch (answer) {
        'no' => FriendCallEnd.declined,
        'busy' => FriendCallEnd.busy,
        'full' => FriendCallEnd.full,
        _ => FriendCallEnd.failed,
      },
    );
  }

  void _giveUp(FriendCall call, FriendCallEnd reason) {
    _finishCall();
    _leaveRoomOf(call);
    onCallEnded?.call(call.friend, reason);
  }

  /// The meeting was only opened for them, unless somebody else came.
  void _leaveRoomOf(FriendCall call) {
    if (!call.asksToJoin &&
        !_staysHere &&
        _maglis.roomCode == call.code &&
        _maglis.participantCount <= 1) {
      unawaited(_maglis.leaveSession());
    }
  }

  void _finishCall() {
    _callTimer?.cancel();
    FriendRing.stop();
    _call = null;
    _follow();
    notifyListeners();
  }
}
