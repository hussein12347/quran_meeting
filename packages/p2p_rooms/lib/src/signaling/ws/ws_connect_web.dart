import 'package:web_socket_channel/web_socket_channel.dart';

import '../../errors/p2p_exception.dart';

/// Opens a WebSocket in a browser. Browsers cannot attach custom headers to a
/// WebSocket upgrade, so a non-empty [headers] map is rejected instead of
/// being silently dropped; carry credentials in the URL query instead.
WebSocketChannel openWebSocket(Uri uri, {Map<String, dynamic>? headers}) {
  if (headers != null && headers.isNotEmpty) {
    throw const P2PException(P2PErrorCode.unsupported,
        'Browsers cannot send custom WebSocket headers; pass credentials in the URL query');
  }
  return WebSocketChannel.connect(uri);
}
