/// Delivery state of a message I sent.
enum ChatMessageStatus {
  /// Waiting in the outbox (offline, or relays not reachable yet).
  queued,

  /// Every recipient's wrap was accepted by at least one relay. This is not a
  /// read or delivered-to-device receipt.
  sent,

  /// Gave up after repeated attempts; [ChatService.retry] tries again.
  failed,

  /// Received from someone else.
  received,
}

/// Direct or group conversation.
enum ConversationType {
  /// Two people.
  direct,

  /// Several people.
  group,
}

/// One chat message.
final class ChatMessage {
  /// Creates a message.
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.text,
    required this.createdAt,
    required this.status,
    this.replyTo,
  });

  /// Rumor id (same on every device and for every recipient).
  final String id;

  /// Conversation key, see [ChatService.directId] and [ChatService.groupId].
  final String conversationId;

  /// Author public key (hex).
  final String senderId;

  /// Text.
  final String text;

  /// Unix seconds (author's clock).
  final int createdAt;

  /// Delivery state.
  final ChatMessageStatus status;

  /// Id of the message this replies to.
  final String? replyTo;

  /// Whether [senderId] is [me].
  bool isMine(String me) => senderId == me;

  /// Copy with another [status].
  ChatMessage withStatus(ChatMessageStatus value) => ChatMessage(
      id: id,
      conversationId: conversationId,
      senderId: senderId,
      text: text,
      createdAt: createdAt,
      status: value,
      replyTo: replyTo);

  /// Serialization for stores.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'c': conversationId,
        's': senderId,
        't': text,
        'at': createdAt,
        'st': status.name,
        if (replyTo != null) 'r': replyTo,
      };

  /// Inverse of [toJson].
  static ChatMessage fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String,
        conversationId: json['c'] as String,
        senderId: json['s'] as String,
        text: json['t'] as String,
        createdAt: json['at'] as int,
        status: ChatMessageStatus.values.byName(json['st'] as String),
        replyTo: json['r'] as String?,
      );
}

/// A group of people who share one conversation.
final class ChatGroup {
  /// Creates a group.
  const ChatGroup({
    required this.id,
    required this.name,
    required this.owner,
    required this.members,
    required this.updatedAt,
  });

  /// Stable group id (random, chosen by the creator).
  final String id;

  /// Display name.
  final String name;

  /// Public key allowed to change the name and the members.
  final String owner;

  /// Every member's public key, including the owner.
  final List<String> members;

  /// Unix seconds of the last accepted change.
  final int updatedAt;

  /// Serialization for stores.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'n': name,
        'o': owner,
        'm': members,
        'u': updatedAt,
      };

  /// Inverse of [toJson].
  static ChatGroup fromJson(Map<String, dynamic> json) => ChatGroup(
        id: json['id'] as String,
        name: json['n'] as String,
        owner: json['o'] as String,
        members: List<String>.from(json['m'] as List),
        updatedAt: json['u'] as int,
      );
}

/// A conversation summary.
final class Conversation {
  /// Creates a summary.
  const Conversation({
    required this.id,
    required this.type,
    required this.members,
    this.title,
    this.lastMessage,
  });

  /// Conversation key.
  final String id;

  /// Direct or group.
  final ConversationType type;

  /// Other participants (direct: the peer; group: all members).
  final List<String> members;

  /// Group name, when known.
  final String? title;

  /// Newest message, when any.
  final ChatMessage? lastMessage;
}

/// A wrap waiting to be published.
final class OutboxItem {
  /// Creates an item.
  OutboxItem({
    required this.wrap,
    required this.recipient,
    required this.messageId,
    this.attempts = 0,
    this.relayHints = const <String>[],
    this.copyForSelf = false,
  });

  /// The signed kind-1059 event.
  final Map<String, dynamic> wrap;

  /// Recipient public key (inbox relays are looked up by it).
  final String recipient;

  /// Message this wrap belongs to.
  final String messageId;

  /// Failed attempts so far.
  int attempts;

  /// Extra relay URLs known for the recipient.
  final List<String> relayHints;

  /// Wrap addressed to myself (multi-device sync); never blocks `sent`.
  final bool copyForSelf;

  /// Wrap event id.
  String get id => wrap['id'] as String;

  /// Serialization for stores.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'w': wrap,
        'r': recipient,
        'm': messageId,
        'a': attempts,
        'h': relayHints,
        's': copyForSelf,
      };

  /// Inverse of [toJson].
  static OutboxItem fromJson(Map<String, dynamic> json) => OutboxItem(
        wrap: Map<String, dynamic>.from(json['w'] as Map),
        recipient: json['r'] as String,
        messageId: json['m'] as String,
        attempts: json['a'] as int? ?? 0,
        relayHints: List<String>.from(json['h'] as List? ?? const <String>[]),
        copyForSelf: json['s'] == true,
      );
}
