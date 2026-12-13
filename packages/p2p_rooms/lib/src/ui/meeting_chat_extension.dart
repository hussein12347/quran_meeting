import '../services/room_extension.dart';

/// Carries the built-in meeting chat.
final class MeetingChatExtension extends RoomExtension {
  /// Creates the extension.
  MeetingChatExtension({
    required String id,
    required this.selfId,
    required this.onIncomingMessage,
  }) : _id = id;

  final String _id;

  /// Local participant; its own messages are added locally on send.
  final String selfId;

  /// A message from another participant arrived.
  final void Function(String senderId, String text) onIncomingMessage;

  ExtensionContext? _context;

  @override
  String get id => _id;

  @override
  void attach(ExtensionContext context) => _context = context;

  /// Sends [text] to everybody.
  Future<void> sendMessage(String text) async {
    final context = _context;
    if (context == null) return;
    await context.send('msg', <String, dynamic>{'t': text});
  }

  @override
  void onMessage(ExtensionMessage message) {
    if (message.senderId == selfId) return;
    final data = message.data;
    if (data is Map && data['t'] is String) {
      onIncomingMessage(message.senderId, data['t'] as String);
    }
  }

  @override
  void detach() => _context = null;
}
