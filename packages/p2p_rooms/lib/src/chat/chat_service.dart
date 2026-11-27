import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../errors/p2p_exception.dart';
import '../signaling/nostr/nostr_crypto.dart';
import '../signaling/nostr/nostr_event.dart';
import 'chat_identity.dart';
import 'chat_models.dart';
import 'chat_store.dart';
import 'gift_wrap.dart';
import 'relay_pool.dart';

/// A decrypted inner event that is not a chat message (meeting announcements,
/// application protocols).
final class IncomingRumor {
  /// Creates the value.
  const IncomingRumor(this.rumor, this.wrapId);

  /// The verified rumor ([Rumor.pubkey] is authenticated).
  final Rumor rumor;

  /// Id of the carrying gift wrap.
  final String wrapId;
}

/// Private chat over Nostr relays, in the format of 0xchat's NIP-17 chats.
///
/// Offline behaviour:
/// * Sending while offline stores ready-made encrypted wraps in the
///   [ChatStore] outbox and publishes them when a relay is reachable.
/// * The recipient does not need to be online: relays keep gift wraps (when
///   their policy allows; many public relays prune or refuse them) and the
///   recipient fetches everything since its last sync when it reconnects.
///
/// A message counts as `sent` once relays accepted every recipient's wrap.
/// There are no delivery or read receipts.
final class ChatService {
  /// Creates the service. Nothing connects until [start].
  ChatService({
    required this.identity,
    required this.pool,
    GiftWrapper wrapper = const Nip17GiftWrapper(),
    ChatStore? store,
    this.maxAttempts = 8,
    this.acceptFrom,
    this.flushInterval = const Duration(seconds: 20),
    DateTime Function()? clock,
    Random? random,
  })  : _wrapper = wrapper,
        store = store ?? MemoryChatStore(),
        _clock = clock ?? DateTime.now,
        _random = random ?? Random.secure();

  /// My identity.
  final ChatIdentity identity;

  /// Relay access.
  final RelayPool pool;

  /// Persistence.
  final ChatStore store;

  /// Failed publication attempts before a message is marked failed.
  final int maxAttempts;

  /// Optional filter for unknown senders. Return false to drop.
  final bool Function(String senderPublicKey)? acceptFrom;

  /// How often the outbox is retried while running.
  final Duration flushInterval;

  final GiftWrapper _wrapper;
  final DateTime Function() _clock;
  final Random _random;

  final StreamController<ChatMessage> _messages =
      StreamController<ChatMessage>.broadcast();
  final StreamController<IncomingRumor> _rumors =
      StreamController<IncomingRumor>.broadcast();
  final StreamController<ChatGroup> _groups =
      StreamController<ChatGroup>.broadcast();
  final Set<String> blocked = <String>{};
  final Map<String, (DateTime, List<Uri>)> _inboxCache =
      <String, (DateTime, List<Uri>)>{};

  RelaySubscription? _subscription;
  StreamSubscription<Uri>? _readySub;
  Timer? _timer;
  bool _running = false;
  bool _flushing = false;
  int _lastSync = 0;
  int _syncStartedAt = 0;

  /// Incoming messages and status changes of my own messages.
  Stream<ChatMessage> get messages => _messages.stream;

  /// Verified non-chat rumors.
  Stream<IncomingRumor> get rumors => _rumors.stream;

  /// Group creations and updates.
  Stream<ChatGroup> get groupChanges => _groups.stream;

  /// Conversation key of a direct chat with [peer].
  static String directId(String peer) => 'd:$peer';

  /// Conversation key of group [id].
  static String groupConversationId(String id) => 'g:$id';

  /// My public key.
  String get me => identity.publicKey;

  /// Starts relays, sync and the outbox. Safe to call offline: everything
  /// resumes by itself when a relay becomes reachable.
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _lastSync = await store.lastSync();
    pool.start();
    _subscription = pool.subscribe(
      _filters,
      onEvent: (Map<String, dynamic> e, Uri relay) => unawaited(_onWrap(e)),
      onEose: (Uri _) => unawaited(_markSynced()),
    );
    _readySub = pool.onRelayReady.listen((Uri _) => unawaited(flushOutbox()));
    _timer = Timer.periodic(flushInterval, (_) => unawaited(flushOutbox()));
    unawaited(flushOutbox());
  }

  /// Stops syncing. Queued messages stay in the store.
  Future<void> stop() async {
    _running = false;
    _timer?.cancel();
    await _readySub?.cancel();
    _subscription?.close();
    await pool.stop();
  }

  /// Releases streams (call after [stop]).
  Future<void> dispose() async {
    await stop();
    await _messages.close();
    await _rumors.close();
    await _groups.close();
  }

  List<Map<String, dynamic>> _filters() {
    _syncStartedAt = _clock().millisecondsSinceEpoch ~/ 1000;
    // Wrap timestamps are randomized up to two days into the past, so look
    // back three days from the last sync (the same margin 0xchat uses).
    final since = _lastSync > 0 ? max(0, _lastSync - 3 * 24 * 3600) : null;
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'kinds': <int>[1059],
        '#p': <String>[me],
        if (since != null) 'since': since,
        'limit': 500,
      }
    ];
  }

  Future<void> _markSynced() async {
    if (_syncStartedAt > _lastSync) {
      _lastSync = _syncStartedAt;
      await store.setLastSync(_lastSync);
    }
  }

  // -------------------------------------------------------------------- send

  /// Sends [text] to one person. Returns immediately after the message is
  /// stored; delivery continues in the background.
  Future<ChatMessage> sendDirect(String peer, String text, {String? replyTo}) async {
    final peerKey = ChatIdentity.normalizePublicKey(peer);
    if (peerKey == me) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Cannot message yourself');
    }
    _checkText(text);
    return _sendChat(
      conversationId: directId(peerKey),
      recipients: <String>[peerKey],
      tags: <List<String>>[
        <String>['p', peerKey],
        if (replyTo != null) <String>['e', replyTo, '', 'reply'],
      ],
      text: text,
      replyTo: replyTo,
    );
  }

  /// Creates a group owned by me and tells every member.
  Future<ChatGroup> createGroup(String name, Iterable<String> memberKeys) async {
    final others = <String>{
      for (final k in memberKeys) ChatIdentity.normalizePublicKey(k)
    }..remove(me);
    if (others.isEmpty) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'A group needs at least one other member');
    }
    if (others.length > 199) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'Groups are limited to 200 members (every message is sent once per member)');
    }
    final id = randomHex(16, _random);
    final now = _now();
    final group = ChatGroup(
        id: id, name: name, owner: me, members: <String>[me, ...others], updatedAt: now);
    await store.saveGroup(group);
    await _dispatch(
      rumor: Rumor(
        pubkey: me,
        createdAt: now,
        kind: 14,
        tags: _groupTags(group, control: 'create'),
        content: '',
      ),
      recipients: others.toList(),
    );
    _groups.add(group);
    return group;
  }

  /// Owner only: renames the group and/or replaces its members.
  Future<ChatGroup> updateGroup(String groupId,
      {String? name, Iterable<String>? members}) async {
    final group = await store.group(groupId);
    if (group == null) {
      throw const P2PException(P2PErrorCode.invalidConfiguration, 'Unknown group');
    }
    if (group.owner != me) {
      throw const P2PException(P2PErrorCode.notAuthorized, 'Only the owner can change the group');
    }
    final next = <String>{
      me,
      ...(members?.map(ChatIdentity.normalizePublicKey) ?? group.members),
    };
    final updated = ChatGroup(
        id: group.id,
        name: name ?? group.name,
        owner: me,
        members: next.toList(),
        updatedAt: max(_now(), group.updatedAt + 1));
    await store.saveGroup(updated);
    final audience = <String>{...group.members, ...updated.members}..remove(me);
    await _dispatch(
      rumor: Rumor(
          pubkey: me,
          createdAt: updated.updatedAt,
          kind: 14,
          tags: _groupTags(updated, control: 'update'),
          content: ''),
      recipients: audience.toList(),
    );
    _groups.add(updated);
    return updated;
  }

  /// Sends [text] to every member of [groupId].
  Future<ChatMessage> sendGroup(String groupId, String text, {String? replyTo}) async {
    final group = await store.group(groupId);
    if (group == null || !group.members.contains(me)) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'Unknown group, or you are no longer a member');
    }
    _checkText(text);
    return _sendChat(
      conversationId: groupConversationId(groupId),
      recipients: group.members.where((String m) => m != me).toList(),
      tags: <List<String>>[
        ..._groupTags(group),
        if (replyTo != null) <String>['e', replyTo, '', 'reply'],
      ],
      text: text,
      replyTo: replyTo,
    );
  }

  /// Sends an application rumor (for example a meeting announcement) to
  /// [recipients], and a copy to my other devices. It is not shown as a chat
  /// message.
  Future<void> sendControl({
    required int kind,
    required Iterable<String> recipients,
    List<List<String>> tags = const <List<String>>[],
    String content = '',
  }) {
    if (kind == 14) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Kind 14 is reserved for chat messages');
    }
    return _dispatch(
      rumor: Rumor(pubkey: me, createdAt: _now(), kind: kind, tags: tags, content: content),
      recipients: recipients.where((String r) => r != me).toList(),
    );
  }

  /// Resets and retries a failed message.
  Future<void> retry(String messageId) async {
    for (final item in await store.outbox()) {
      if (item.messageId == messageId) {
        item.attempts = 0;
        await store.saveOutbox(item);
      }
    }
    final message = await store.message(messageId);
    if (message != null && message.status == ChatMessageStatus.failed) {
      await _setStatus(message, ChatMessageStatus.queued);
    }
    unawaited(flushOutbox());
  }

  void _checkText(String text) {
    if (text.isEmpty || utf8.encode(text).length > 16 * 1024) {
      throw const P2PException(P2PErrorCode.messageTooLarge,
          'A message must be between 1 byte and 16 KiB');
    }
  }

  List<List<String>> _groupTags(ChatGroup group, {String? control}) => <List<String>>[
        for (final m in group.members)
          if (m != me) <String>['p', m],
        <String>['g', group.id],
        <String>['subject', group.name],
        <String>['owner', group.owner],
        if (control != null) <String>['gc', control],
      ];

  Future<ChatMessage> _sendChat({
    required String conversationId,
    required List<String> recipients,
    required List<List<String>> tags,
    required String text,
    String? replyTo,
  }) async {
    final rumor = Rumor(
        pubkey: me, createdAt: _now(), kind: 14, tags: tags, content: text);
    final message = ChatMessage(
      id: rumor.id,
      conversationId: conversationId,
      senderId: me,
      text: text,
      createdAt: rumor.createdAt,
      status: ChatMessageStatus.queued,
      replyTo: replyTo,
    );
    await store.markSeen('r:${rumor.id}');
    await store.saveMessage(message);
    _messages.add(message);
    await _dispatch(rumor: rumor, recipients: recipients);
    return message;
  }

  Future<void> _dispatch({required Rumor rumor, required List<String> recipients}) async {
    await store.markSeen('r:${rumor.id}');
    for (final recipient in recipients) {
      final wrap = await _wrapper.wrap(rumor, identity, recipient);
      await store.saveOutbox(
          OutboxItem(wrap: wrap, recipient: recipient, messageId: rumor.id));
    }
    final selfWrap = await _wrapper.wrap(rumor, identity, me);
    await store.saveOutbox(OutboxItem(
        wrap: selfWrap, recipient: me, messageId: rumor.id, copyForSelf: true));
    unawaited(flushOutbox());
  }

  // ------------------------------------------------------------------ outbox

  /// Publishes every queued wrap that can be published now.
  Future<void> flushOutbox() async {
    if (_flushing || !pool.isConnected) return;
    _flushing = true;
    try {
      final items = await store.outbox();
      final touched = <String>{};
      for (final item in items) {
        if (item.attempts >= maxAttempts) {
          touched.add(item.messageId);
          continue;
        }
        List<Uri> extra = const <Uri>[];
        try {
          extra = await inboxRelaysOf(item.recipient);
          final result = await pool.publish(item.wrap, extra: extra);
          if (result.ok) {
            await store.removeOutbox(item.id);
          } else {
            item.attempts++;
            await store.saveOutbox(item);
          }
        } catch (_) {
          item.attempts++;
          await store.saveOutbox(item);
        }
        touched.add(item.messageId);
      }
      final remaining = await store.outbox();
      for (final id in touched) {
        final message = await store.message(id);
        if (message == null || message.senderId != me) continue;
        final mine = remaining.where((OutboxItem i) => i.messageId == id && !i.copyForSelf);
        final status = mine.isEmpty
            ? ChatMessageStatus.sent
            : mine.every((OutboxItem i) => i.attempts >= maxAttempts)
                ? ChatMessageStatus.failed
                : ChatMessageStatus.queued;
        if (status != message.status) await _setStatus(message, status);
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> _setStatus(ChatMessage message, ChatMessageStatus status) async {
    final updated = message.withStatus(status);
    await store.saveMessage(updated);
    if (!_messages.isClosed) _messages.add(updated);
  }

  // ------------------------------------------------------------ inbox relays

  /// Inbox relays (NIP-17 kind 10050) published by [publicKey]; empty when
  /// none were found (the pool's own relays are used then).
  Future<List<Uri>> inboxRelaysOf(String publicKey) async {
    final cached = _inboxCache[publicKey];
    if (cached != null &&
        _clock().difference(cached.$1) < const Duration(hours: 1)) {
      return cached.$2;
    }
    var relays = <Uri>[];
    try {
      final events = await pool.query(<Map<String, dynamic>>[
        <String, dynamic>{
          'kinds': <int>[10050],
          'authors': <String>[publicKey],
          'limit': 1,
        }
      ]);
      events.sort((a, b) => (b['created_at'] as int).compareTo(a['created_at'] as int));
      if (events.isNotEmpty) {
        for (final tag in (events.first['tags'] as List)) {
          if (tag is List && tag.length >= 2 && tag[0] == 'relay') {
            final uri = Uri.tryParse('${tag[1]}');
            if (uri != null && (uri.scheme == 'wss' || uri.scheme == 'ws')) {
              relays.add(uri);
            }
          }
        }
      }
    } catch (_) {}
    relays = relays.take(5).toList();
    _inboxCache[publicKey] = (_clock(), relays);
    return relays;
  }

  /// Publishes my inbox relay list so others deliver to these relays.
  Future<PublishResult> publishInboxRelays(List<Uri> relays) async {
    final signer = identity.signer;
    final tags = <List<String>>[
      for (final r in relays) <String>['relay', r.toString()]
    ];
    final createdAt = _now();
    final id = computeNostrEventId(
        pubkey: me, createdAt: createdAt, kind: 10050, tags: tags, content: '');
    final event = <String, dynamic>{
      'id': id,
      'pubkey': me,
      'created_at': createdAt,
      'kind': 10050,
      'tags': tags,
      'content': '',
      'sig': await signer.sign(id),
    };
    return pool.publish(event);
  }

  // ----------------------------------------------------------------- receive

  Future<void> _onWrap(Map<String, dynamic> event) async {
    try {
      final id = event['id'];
      if (id is! String || event['kind'] != 1059) return;
      if (jsonEncode(event).length > 256 * 1024) return;
      if (!await store.markSeen(id)) return;
      final rumor = await _wrapper.unwrap(event, identity);
      if (rumor == null) return;
      if (!await store.markSeen('r:${rumor.id}')) return;
      if (blocked.contains(rumor.pubkey)) return;
      if (rumor.pubkey != me && acceptFrom != null && !acceptFrom!(rumor.pubkey)) return;
      if (rumor.kind == 14) {
        await _onChat(rumor);
      } else if (!_rumors.isClosed) {
        _rumors.add(IncomingRumor(rumor, id));
      }
    } catch (_) {
      // A broken event must never stop the sync.
    }
  }

  Future<void> _onChat(Rumor rumor) async {
    final recipients = rumor.tagValues('p');
    final groupTag = rumor.tag('g')?.firstOrNull;
    final isGroup = groupTag != null || recipients.length >= 2;
    final mine = rumor.pubkey == me;
    if (!isGroup) {
      final peer = mine ? (recipients.isEmpty ? null : recipients.first) : rumor.pubkey;
      if (peer == null || peer == me) return;
      await _storeIncoming(rumor, directId(peer), mine);
      return;
    }
    final members = <String>{rumor.pubkey, ...recipients};
    final groupId = groupTag ?? _implicitGroupId(members);
    var group = await store.group(groupId);
    final control = rumor.tag('gc')?.firstOrNull;
    final subject = rumor.tag('subject')?.firstOrNull ?? group?.name ?? '';
    final claimedOwner = rumor.tag('owner')?.firstOrNull;

    if (group == null) {
      // Unknown group: accept its creation (or a later message when the
      // creation was missed). The creator is the owner.
      group = ChatGroup(
        id: groupId,
        name: subject,
        owner: (control == 'create' ? rumor.pubkey : claimedOwner) ?? rumor.pubkey,
        members: members.toList(),
        updatedAt: rumor.createdAt,
      );
      if (control == 'update' && rumor.pubkey != group.owner) return;
      await store.saveGroup(group);
      _groups.add(group);
    } else if (control == 'update' || control == 'create') {
      if (rumor.pubkey != group.owner || rumor.createdAt <= group.updatedAt) return;
      group = ChatGroup(
        id: groupId,
        name: subject,
        owner: group.owner,
        members: members.toList(),
        updatedAt: rumor.createdAt,
      );
      await store.saveGroup(group);
      _groups.add(group);
    } else if (!group.members.contains(rumor.pubkey)) {
      return; // ordinary message from someone outside the group
    }
    if (rumor.content.isNotEmpty) {
      await _storeIncoming(rumor, groupConversationId(groupId), mine);
    }
  }

  Future<void> _storeIncoming(Rumor rumor, String conversationId, bool mine) async {
    if (rumor.content.isEmpty) return;
    final reply = rumor.tag('e')?.firstOrNull;
    final message = ChatMessage(
      id: rumor.id,
      conversationId: conversationId,
      senderId: rumor.pubkey,
      text: rumor.content,
      createdAt: rumor.createdAt,
      status: mine ? ChatMessageStatus.sent : ChatMessageStatus.received,
      replyTo: reply,
    );
    await store.saveMessage(message);
    if (!_messages.isClosed) _messages.add(message);
  }

  String _implicitGroupId(Set<String> members) {
    final sorted = members.toList()..sort();
    return sha256.convert(utf8.encode(sorted.join(','))).toString().substring(0, 32);
  }

  // ------------------------------------------------------------------- reads

  /// Messages of [conversationId], oldest first.
  Future<List<ChatMessage>> history(String conversationId, {int limit = 100}) =>
      store.messages(conversationId, limit: limit);

  /// Known participants other than me for [conversationId].
  Future<List<String>> membersOf(String conversationId) async {
    if (conversationId.startsWith('d:')) return <String>[conversationId.substring(2)];
    if (conversationId.startsWith('g:')) {
      final group = await store.group(conversationId.substring(2));
      return group?.members.where((String m) => m != me).toList() ?? <String>[];
    }
    return <String>[];
  }

  /// All conversations with their newest message.
  Future<List<Conversation>> conversations() async {
    final result = <Conversation>[];
    for (final id in await store.conversationIds()) {
      final history = await store.messages(id, limit: 1);
      if (id.startsWith('g:')) {
        final group = await store.group(id.substring(2));
        result.add(Conversation(
          id: id,
          type: ConversationType.group,
          members: group?.members ?? const <String>[],
          title: group?.name,
          lastMessage: history.isEmpty ? null : history.last,
        ));
      } else {
        result.add(Conversation(
          id: id,
          type: ConversationType.direct,
          members: <String>[id.substring(2)],
          lastMessage: history.isEmpty ? null : history.last,
        ));
      }
    }
    return result;
  }

  int _now() => _clock().millisecondsSinceEpoch ~/ 1000;
}
