import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Opens a WebSocket on native platforms. [headers] are sent with the upgrade
/// request; pings detect half-open connections.
WebSocketChannel openWebSocket(Uri uri, {Map<String, dynamic>? headers}) {
  return IOWebSocketChannel.connect(
    uri,
    headers: headers,
    pingInterval: const Duration(seconds: 20),
  );
}
