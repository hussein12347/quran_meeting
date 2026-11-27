import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../api/p2p_rooms.dart';
import '../config/p2p_config.dart';
import '../errors/p2p_exception.dart';
import '../events/room_events.dart';
import '../room/room.dart';
import '../signaling/nostr/nostr_signaling_adapter.dart';
import 'chat_service.dart';

/// Rumor kind: "a meeting is live" (content: JSON with the invitation).
const int meetingLiveKind = 25070;

/// Rumor kind: "the meeting ended".
const int meetingEndKind = 25071;

/// A permanent meeting address for one conversation.
///
/// The link never changes for a pair of people or a group. It carries no
/// secret: it only names the conversation. Whoever opens it joins the live
/// session announced in that conversation (or starts one), so only
/// participants of the conversation, who receive those announcements, can
/// get in.
final class MeetingLink {
  const MeetingLink._(this.kind, this.id);

  /// `direct` or `group`.
  final String kind;

  /// 32-hex identifier derived from the conversation (not reversible).
  final String id;

  /// Link of the direct conversation between two public keys.
  factory MeetingLink.direct(String a, String b) {
    final sorted = <String>[a, b]..sort();
    return MeetingLink._('direct', _hash('direct|${sorted.join('|')}'));
  }

  /// Link of group [groupId].
  factory MeetingLink.group(String groupId) =>
      MeetingLink._('group', _hash('group|$groupId'));

  static String _hash(String input) => sha256
      .convert(utf8.encode('p2p_rooms/meeting/v1|$input'))
      .toString()
      .substring(0, 32);

  /// `p2pmeet://m/<kind>/<id>`, or `<webBase>/m/<kind>/<id>` when [webBase]
  /// (a page you host that opens the app) is given.
  String toLink({String? webBase}) => webBase == null
      ? 'p2pmeet://m/$kind/$id'
      : '${webBase.replaceAll(RegExp(r'/+$'), '')}/m/$kind/$id';

  /// Parses either link form; null when it is not a meeting link.
  static MeetingLink? tryParse(String text) {
    final match =
        RegExp(r'(?:p2pmeet://|/)m/(direct|group)/([0-9a-f]{32})/?(?:[?#].*)?$')
            .firstMatch(text.trim());
    if (match == null) return null;
    return MeetingLink._(match.group(1)!, match.group(2)!);
  }

  @override
  bool operator ==(Object other) =>
      other is MeetingLink && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => toLink();
}

/// A room created or joined for a meeting, plus its cleanup.
final class MeetingSession {
  /// Creates a session.
  const MeetingSession(this.room, this.dispose);

  /// The room.
  final Room room;

  /// Releases the facade that owns [room].
  final Future<void> Function() dispose;
}

/// Creates and joins the WebRTC rooms behind a meeting.
abstract interface class MeetingRoomFactory {
  /// Creates a room as host.
  Future<MeetingSession> host();

  /// Joins the room described by [invitationCode].
  Future<MeetingSession> join(String invitationCode);
}

/// Default factory: one [P2PRooms] per meeting with Nostr signaling, so no
/// server of yours is needed. [config] supplies ICE (STUN/TURN) and timing;
/// its `signaling` field is replaced.
final class NostrMeetingRoomFactory implements MeetingRoomFactory {
  /// Creates the factory.
  NostrMeetingRoomFactory({
    required this.relays,
    this.config,
    this.options = const RoomOptions(maxParticipants: 8),
    this.joinOptions = const JoinOptions(),
  });

  /// Relays used for signaling (several recommended).
  final List<Uri> relays;

  /// Base configuration (ICE, timeouts).
  final P2PConfig? config;

  /// Room options for hosts.
  final RoomOptions options;

  /// Options for joiners.
  final JoinOptions joinOptions;

  Future<P2PRooms> _facade() async {
    final p2p = P2PRooms();
    final adapter = NostrSignalingAdapter(relays: relays);
    await p2p.initialize(
      config: config?.withSignaling(adapter) ?? P2PConfig(signaling: adapter),
    );
    return p2p;
  }

  @override
  Future<MeetingSession> host() async {
    final p2p = await _facade();
    try {
      final room = await p2p.createRoom(options: options);
      return MeetingSession(room, p2p.dispose);
    } catch (_) {
      await p2p.dispose();
      rethrow;
    }
  }

  @override
  Future<MeetingSession> join(String invitationCode) async {
    final p2p = await _facade();
    try {
      final room =
          await p2p.joinRoom(invitationCode: invitationCode, options: joinOptions);
      return MeetingSession(room, p2p.dispose);
    } catch (_) {
      await p2p.dispose();
      rethrow;
    }
  }
}

/// A meeting somebody announced.
final class MeetingAnnouncement {
  /// Creates the value.
  const MeetingAnnouncement({
    required this.link,
    required this.conversationId,
    required this.from,
    required this.invitation,
    required this.startedAt,
  });

  /// Permanent link of the conversation.
  final MeetingLink link;

  /// Conversation it belongs to.
  final String conversationId;

  /// Announcing participant (verified).
  final String from;

  /// Current session invitation (changes every session; the link does not).
  final String invitation;

  /// Unix seconds.
  final int startedAt;
}

/// Started or ended meetings seen in chats.
sealed class MeetingEvent {
  const MeetingEvent(this.link);

  /// The permanent link.
  final MeetingLink link;
}

/// Somebody started (or moved) a meeting.
final class MeetingStarted extends MeetingEvent {
  /// Creates the event.
  const MeetingStarted(super.link, this.announcement);

  /// Details, including the invitation to join.
  final MeetingAnnouncement announcement;
}

/// The announced meeting ended.
final class MeetingEnded extends MeetingEvent {
  /// Creates the event.
  const MeetingEnded(super.link, this.from);

  /// Participant who ended it.
  final String from;
}

/// Opens meetings behind permanent links.
///
/// How it works: the host announces its current session invitation through
/// end-to-end encrypted chat to every participant of the conversation, even
/// those who are offline, so everyone can ring in later. Opening the link
/// joins the newest live session, or starts one when none is live.
///
/// Limits: two participants who open the link at the same instant while no
/// session is live may each start their own session (split); the second to
/// notice can simply rejoin the first. Announcements older than [liveTtl]
/// are ignored. This has never run against real relays or devices.
final class MeetingService {
  /// Creates the service and starts listening to announcements.
  MeetingService({
    required this.chat,
    required this.rooms,
    this.liveTtl = const Duration(hours: 6),
    this.joinTimeout = const Duration(seconds: 25),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _sub = chat.rumors.listen(_onRumor);
  }

  /// Chat transport.
  final ChatService chat;

  /// Room factory.
  final MeetingRoomFactory rooms;

  /// How long an announcement stays joinable.
  final Duration liveTtl;

  /// How long joining an announced session may take before starting a new one.
  final Duration joinTimeout;

  final DateTime Function() _clock;
  final StreamController<MeetingEvent> _events =
      StreamController<MeetingEvent>.broadcast();
  final Map<MeetingLink, MeetingAnnouncement> _live =
      <MeetingLink, MeetingAnnouncement>{};
  StreamSubscription<IncomingRumor>? _sub;

  /// Announcements and endings.
  Stream<MeetingEvent> get events => _events.stream;

  /// Newest live announcement for [link], if still fresh.
  MeetingAnnouncement? liveFor(MeetingLink link) {
    final a = _live[link];
    if (a == null) return null;
    final age = _clock().millisecondsSinceEpoch ~/ 1000 - a.startedAt;
    return age > liveTtl.inSeconds ? null : a;
  }

  /// The permanent link of a direct chat.
  MeetingLink linkWith(String peer) => MeetingLink.direct(chat.me, peer);

  /// The permanent link of a group.
  MeetingLink linkOfGroup(String groupId) => MeetingLink.group(groupId);

  /// Finds the conversation that [link] belongs to.
  Future<String?> conversationOf(MeetingLink link) async {
    for (final conversation in await chat.conversations()) {
      final candidate = conversation.id.startsWith('g:')
          ? MeetingLink.group(conversation.id.substring(2))
          : MeetingLink.direct(chat.me, conversation.id.substring(2));
      if (candidate == link) return conversation.id;
    }
    return null;
  }

  /// Joins the live session of [link], or starts one and announces it.
  /// Throws when the link does not belong to any of my conversations.
  Future<MeetingSession> open(MeetingLink link) async {
    final conversationId = await conversationOf(link);
    if (conversationId == null) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'This meeting link does not belong to any of your conversations');
    }
    final live = liveFor(link);
    if (live != null && live.from != chat.me) {
      try {
        return await rooms.join(live.invitation).timeout(joinTimeout);
      } on Object {
        // Stale or unreachable: start a fresh session below.
      }
    }
    final session = await rooms.host();
    unawaited(_announce(link, conversationId, session.room));
    _watchHost(link, conversationId, session);
    return session;
  }

  void _watchHost(MeetingLink link, String conversationId, MeetingSession session) {
    late final StreamSubscription<RoomEvent> sub;
    sub = session.room.events.listen((RoomEvent event) {
      if (event is HostChanged && session.room.isHost) {
        unawaited(_announce(link, conversationId, session.room));
      }
    }, onDone: () {
      if (session.room.participants.length <= 1 || session.room.isHost) {
        unawaited(_announceEnd(link, conversationId));
      }
      sub.cancel();
    });
  }

  Future<void> _announce(MeetingLink link, String conversationId, Room room) async {
    final recipients = await chat.membersOf(conversationId);
    final startedAt = _clock().millisecondsSinceEpoch ~/ 1000;
    await chat.sendControl(
      kind: meetingLiveKind,
      recipients: recipients,
      tags: <List<String>>[
        <String>['d', link.id],
        <String>['k', link.kind],
      ],
      content: jsonEncode(<String, dynamic>{
        'inv': room.invitation.encode(),
        'ttl': liveTtl.inSeconds,
      }),
    );
    final announcement = MeetingAnnouncement(
      link: link,
      conversationId: conversationId,
      from: chat.me,
      invitation: room.invitation.encode(),
      startedAt: startedAt,
    );
    _live[link] = announcement;
  }

  Future<void> _announceEnd(MeetingLink link, String conversationId) async {
    _live.remove(link);
    final recipients = await chat.membersOf(conversationId);
    await chat.sendControl(
      kind: meetingEndKind,
      recipients: recipients,
      tags: <List<String>>[
        <String>['d', link.id],
      ],
    );
  }

  Future<void> _onRumor(IncomingRumor incoming) async {
    final rumor = incoming.rumor;
    if (rumor.kind != meetingLiveKind && rumor.kind != meetingEndKind) return;
    final linkId = rumor.tag('d')?.firstOrNull;
    final kind = rumor.tag('k')?.firstOrNull;
    if (linkId == null) return;
    // Find which of my conversations this id belongs to; this also proves the
    // sender is a participant of that conversation.
    for (final conversation in await chat.conversations()) {
      final isGroup = conversation.id.startsWith('g:');
      final candidate = isGroup
          ? MeetingLink.group(conversation.id.substring(2))
          : MeetingLink.direct(chat.me, conversation.id.substring(2));
      if (candidate.id != linkId) continue;
      final participants = <String>{...conversation.members, chat.me};
      if (!participants.contains(rumor.pubkey)) return;
      if (rumor.kind == meetingEndKind) {
        final current = _live[candidate];
        if (current != null && current.from == rumor.pubkey) _live.remove(candidate);
        if (!_events.isClosed) _events.add(MeetingEnded(candidate, rumor.pubkey));
        return;
      }
      if (kind != null && kind != candidate.kind) return;
      try {
        final body = jsonDecode(rumor.content);
        if (body is! Map || body['inv'] is! String) return;
        final announcement = MeetingAnnouncement(
          link: candidate,
          conversationId: conversation.id,
          from: rumor.pubkey,
          invitation: body['inv'] as String,
          startedAt: rumor.createdAt,
        );
        final age = _clock().millisecondsSinceEpoch ~/ 1000 - announcement.startedAt;
        if (age > liveTtl.inSeconds) return;
        final previous = _live[candidate];
        if (previous == null || previous.startedAt <= announcement.startedAt) {
          _live[candidate] = announcement;
        }
        if (!_events.isClosed) _events.add(MeetingStarted(candidate, announcement));
      } catch (_) {
        return;
      }
      return;
    }
  }

  /// Stops listening.
  Future<void> dispose() async {
    await _sub?.cancel();
    await _events.close();
  }
}
