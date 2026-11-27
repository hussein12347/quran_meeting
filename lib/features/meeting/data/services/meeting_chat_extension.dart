import 'package:p2p_rooms/p2p_rooms.dart';

final class MeetingChatExtension extends RoomExtension {
  MeetingChatExtension({
    required this.selfId,
    required this.onIncomingMessage,
  });

  final String selfId;
  final void Function(String senderId, String text) onIncomingMessage;
  ExtensionContext? _context;

  @override
  String get id => 'quran_meeting_chat';

  @override
  void attach(ExtensionContext context) => _context = context;

  Future<void> sendMessage(String text) async {
    final context = _context;
    if (context == null) return;
    await context.send('msg', <String, dynamic>{'t': text});
  }

  @override
  void onMessage(ExtensionMessage message) {
    // Prevent duplicate messages: local messages are added directly on send.
    if (message.senderId == selfId) return;

    final data = message.data;
    if (data is Map && data['t'] is String) {
      onIncomingMessage(message.senderId, data['t'] as String);
    }
  }

  @override
  void detach() => _context = null;
}

