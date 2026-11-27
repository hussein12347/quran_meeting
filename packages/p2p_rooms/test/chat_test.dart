import 'package:flutter_test/flutter_test.dart';
import 'package:p2p_rooms/p2p_rooms.dart';

import 'support/cluster.dart';
import 'support/fake_relay.dart';

// Protocol tests against an in-process relay and a wrapper without
// encryption. They prove routing, offline delivery, groups and meeting-link
// logic. They prove nothing about NIP-17 encryption, real relays or WebRTC.

class _User {
  _User(this.relay, {RetryPolicy? retry})
      : identity = ChatIdentity.generate(),
        store = MemoryChatStore() {
    pool = RelayPool(
      relays: [Uri.parse('wss://fake.relay')],
      opener: relay.open,
      retry: retry ??
          const RetryPolicy(
              maxAttempts: 1000,
              initialDelay: Duration(milliseconds: 30),
              maxDelay: Duration(milliseconds: 60),
              jitter: 0),
      connectTimeout: const Duration(milliseconds: 500),
    );
    chat = ChatService(
      identity: identity,
      pool: pool,
      wrapper: PlainWrapper(),
      store: store,
      flushInterval: const Duration(milliseconds: 100),
    );
  }

  final FakeRelay relay;
  final ChatIdentity identity;
  final MemoryChatStore store;
  late final RelayPool pool;
  late final ChatService chat;
  String get key => identity.publicKey;
}

Future<ChatMessage> firstMessage(
        ChatService chat, bool Function(ChatMessage) test) =>
    chat.messages.firstWhere(test).timeout(const Duration(seconds: 5));

void main() {
  late FakeRelay relay;
  final users = <_User>[];

  _User user() {
    final u = _User(relay);
    users.add(u);
    return u;
  }

  setUp(() {
    relay = FakeRelay();
    users.clear();
  });
  tearDown(() async {
    for (final u in users) {
      await u.chat.stop();
    }
  });

  test('direct message arrives while both are online', () async {
    final a = user(), b = user();
    await a.chat.start();
    await b.chat.start();
    await eventually(() => a.pool.isConnected && b.pool.isConnected,
        what: 'relay');
    final got = firstMessage(b.chat, (m) => m.text == 'hello');
    await a.chat.sendDirect(b.key, 'hello');
    final m = await got;
    expect(m.senderId, a.key);
    expect(m.conversationId, ChatService.directId(a.key));
    expect(m.status, ChatMessageStatus.received);
  });

  test('recipient offline: message waits on the relay and arrives later',
      () async {
    final a = user(), b = user();
    await a.chat.start();
    await eventually(() => a.pool.isConnected, what: 'relay');
    final sent = await a.chat.sendDirect(b.key, 'while you were away');
    await eventually(() => relay.stored.length >= 2,
        what: 'relay stored wraps');
    expect((await a.store.message(sent.id))!.status, ChatMessageStatus.sent);

    // B was never connected; now comes online.
    final got = firstMessage(b.chat, (m) => m.text == 'while you were away');
    await b.chat.start();
    expect((await got).senderId, a.key);
    expect((await b.chat.history(ChatService.directId(a.key))), hasLength(1));
  });

  test('sender offline: queued, then delivered when the relay returns',
      () async {
    final a = user(), b = user();
    relay.goOffline();
    await a.chat.start();
    final sent = await a.chat.sendDirect(b.key, 'queued text');
    expect(sent.status, ChatMessageStatus.queued);
    expect(await a.store.outbox(), isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(relay.stored, isEmpty);

    relay.goOnline();
    await eventually(
        () => relay.stored
            .any((e) => (e['content'] as String).contains('queued text')),
        what: 'delivery after reconnect');
    await eventually(() => a.pool.isConnected, what: 'reconnect');
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while ((await a.store.message(sent.id))!.status != ChatMessageStatus.sent) {
      if (DateTime.now().isAfter(deadline)) fail('never marked sent');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect((await a.store.outbox()).where((i) => !i.copyForSelf), isEmpty);
  });

  test('the same message is not stored twice', () async {
    final a = user(), b = user();
    await a.chat.start();
    await b.chat.start();
    await eventually(() => a.pool.isConnected && b.pool.isConnected,
        what: 'relay');
    await a.chat.sendDirect(b.key, 'once');
    await firstMessage(b.chat, (m) => m.text == 'once');
    await b.chat.stop();
    await b.chat.start(); // resync replays the wrap
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(await b.chat.history(ChatService.directId(a.key)), hasLength(1));
  });

  group('groups', () {
    test('members receive messages; strangers are ignored; only owner edits',
        () async {
      final a = user(), b = user(), c = user(), x = user();
      for (final u in [a, b, c, x]) {
        await u.chat.start();
      }
      await eventually(() => users.every((u) => u.pool.isConnected),
          what: 'relay');
      final group = await a.chat.createGroup('team', [b.key, c.key]);
      final gotB = firstMessage(b.chat, (m) => m.text == 'hi team');
      final gotC = firstMessage(c.chat, (m) => m.text == 'hi team');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(await b.store.group(group.id), isNotNull);
      await a.chat.sendGroup(group.id, 'hi team');
      expect((await gotB).conversationId,
          ChatService.groupConversationId(group.id));
      await gotC;

      // A non-member claims the group id: dropped.
      final forged = Rumor(
          pubkey: x.key,
          createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          kind: 14,
          tags: [
            ['p', a.key],
            ['p', b.key],
            ['g', group.id],
          ],
          content: 'let me in');
      final wrap = await PlainWrapper().wrap(forged, x.identity, b.key);
      relay.stored.add(wrap);
      await b.chat.stop();
      await b.chat.start();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final history =
          await b.chat.history(ChatService.groupConversationId(group.id));
      expect(history.map((m) => m.text), ['hi team']);

      // Only the owner may change membership.
      await expectLater(b.chat.updateGroup(group.id, name: 'mine now'),
          throwsA(isA<P2PException>()));
      final updated =
          await a.chat.updateGroup(group.id, name: 'renamed', members: [b.key]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect((await c.store.group(group.id))!.members, isNot(contains(c.key)));
      expect(updated.name, 'renamed');
    });
  });

  group('meeting links', () {
    test('a link is stable, symmetric and round-trips', () {
      final a = ChatIdentity.generate().publicKey;
      final b = ChatIdentity.generate().publicKey;
      expect(MeetingLink.direct(a, b), MeetingLink.direct(b, a));
      expect(MeetingLink.direct(a, b), isNot(MeetingLink.direct(a, a)));
      final link = MeetingLink.group('g1');
      expect(link, MeetingLink.group('g1'));
      expect(MeetingLink.tryParse(link.toLink()), link);
      expect(
          MeetingLink.tryParse(
              link.toLink(webBase: 'https://meet.example.com/')),
          link);
      expect(MeetingLink.tryParse('https://example.com/other'), isNull);
    });

    test('second person opening the link joins the first one\'s session',
        () async {
      final cluster = Cluster();
      addTearDown(cluster.dispose);
      final a = user(), b = user();
      await a.chat.start();
      await b.chat.start();
      await eventually(() => a.pool.isConnected && b.pool.isConnected,
          what: 'relay');
      // They already chat, so the conversation exists on both sides.
      await a.chat.sendDirect(b.key, 'hi');
      await firstMessage(b.chat, (m) => m.text == 'hi');
      await b.chat.sendDirect(a.key, 'hey');
      await firstMessage(a.chat, (m) => m.text == 'hey');

      final byInvitation = <String, Room>{};
      final factory = _ClusterFactory(cluster, byInvitation);
      final ma = MeetingService(chat: a.chat, rooms: factory);
      final mb = MeetingService(chat: b.chat, rooms: factory);
      addTearDown(ma.dispose);
      addTearDown(mb.dispose);

      final link = ma.linkWith(b.key);
      expect(mb.linkWith(a.key), link, reason: 'same permanent link for both');

      final announced = mb.events
          .firstWhere((e) => e is MeetingStarted)
          .timeout(const Duration(seconds: 5));
      final sessionA = await ma.open(link);
      await announced;
      expect(mb.liveFor(link), isNotNull);

      final sessionB = await mb.open(link);
      expect(sessionB.room.hostId, sessionA.room.selfId);
      await eventually(() => sessionA.room.participants.length == 2,
          what: 'both in room');
    });

    test('a link of an unknown conversation is refused', () async {
      final cluster = Cluster();
      addTearDown(cluster.dispose);
      final a = user();
      await a.chat.start();
      final svc =
          MeetingService(chat: a.chat, rooms: _ClusterFactory(cluster, {}));
      addTearDown(svc.dispose);
      await expectLater(
          svc.open(MeetingLink.group('nope')), throwsA(isA<P2PException>()));
    });
  });
}

final class _ClusterFactory implements MeetingRoomFactory {
  _ClusterFactory(this.cluster, this.byInvitation);

  final Cluster cluster;
  final Map<String, Room> byInvitation;

  @override
  Future<MeetingSession> host() async {
    final room = await cluster.host();
    byInvitation[room.invitation.encode()] = room;
    return MeetingSession(room, () async {});
  }

  @override
  Future<MeetingSession> join(String invitationCode) async {
    final host = byInvitation[invitationCode];
    if (host == null) throw StateError('unknown invitation');
    return MeetingSession(await cluster.join(host), () async {});
  }
}
