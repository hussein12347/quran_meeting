import 'chat_models.dart';

/// Persistence the chat needs. The package ships only [MemoryChatStore];
/// for a real app implement this over SQLite, Isar, Hive or files, otherwise
/// messages and the outbox are lost when the app closes.
abstract interface class ChatStore {
  /// Records a wrap/rumor id; returns true when it was not seen before.
  Future<bool> markSeen(String id);

  /// Unix seconds of the last completed relay sync.
  Future<int> lastSync();

  /// Stores the sync time.
  Future<void> setLastSync(int unixSeconds);

  /// Inserts or replaces a message.
  Future<void> saveMessage(ChatMessage message);

  /// A message by id.
  Future<ChatMessage?> message(String id);

  /// Messages of a conversation, oldest first.
  Future<List<ChatMessage>> messages(String conversationId, {int limit = 100});

  /// Conversation ids that have messages or groups.
  Future<List<String>> conversationIds();

  /// Inserts or replaces a group.
  Future<void> saveGroup(ChatGroup group);

  /// A group by id.
  Future<ChatGroup?> group(String id);

  /// All groups.
  Future<List<ChatGroup>> groups();

  /// Adds wraps waiting for publication.
  Future<void> saveOutbox(OutboxItem item);

  /// All waiting wraps.
  Future<List<OutboxItem>> outbox();

  /// Removes a wrap after publication.
  Future<void> removeOutbox(String wrapId);
}

/// In-memory store (tests, demos).
final class MemoryChatStore implements ChatStore {
  final Set<String> _seen = <String>{};
  int _lastSync = 0;
  final Map<String, ChatMessage> _messages = <String, ChatMessage>{};
  final Map<String, ChatGroup> _groups = <String, ChatGroup>{};
  final Map<String, OutboxItem> _outbox = <String, OutboxItem>{};

  @override
  Future<bool> markSeen(String id) async => _seen.add(id);

  @override
  Future<int> lastSync() async => _lastSync;

  @override
  Future<void> setLastSync(int unixSeconds) async => _lastSync = unixSeconds;

  @override
  Future<void> saveMessage(ChatMessage message) async =>
      _messages[message.id] = message;

  @override
  Future<ChatMessage?> message(String id) async => _messages[id];

  @override
  Future<List<ChatMessage>> messages(String conversationId,
      {int limit = 100}) async {
    final list = _messages.values
        .where((ChatMessage m) => m.conversationId == conversationId)
        .toList()
      ..sort((ChatMessage a, ChatMessage b) => a.createdAt != b.createdAt
          ? a.createdAt.compareTo(b.createdAt)
          : a.id.compareTo(b.id));
    return list.length > limit ? list.sublist(list.length - limit) : list;
  }

  @override
  Future<List<String>> conversationIds() async => <String>{
        for (final m in _messages.values) m.conversationId,
        for (final g in _groups.values) 'g:${g.id}',
      }.toList();

  @override
  Future<void> saveGroup(ChatGroup group) async => _groups[group.id] = group;

  @override
  Future<ChatGroup?> group(String id) async => _groups[id];

  @override
  Future<List<ChatGroup>> groups() async => _groups.values.toList();

  @override
  Future<void> saveOutbox(OutboxItem item) async => _outbox[item.id] = item;

  @override
  Future<List<OutboxItem>> outbox() async => _outbox.values.toList();

  @override
  Future<void> removeOutbox(String wrapId) async => _outbox.remove(wrapId);
}
