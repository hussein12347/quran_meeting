import '../errors/p2p_exception.dart';
import 'relay_protocol.dart';
import 'signaling_adapter.dart';

/// Relay endpoints a host advertised in its invitation (`hints['lan']`).
List<Uri> lanCandidates(Map<String, dynamic> hints) {
  final lan = hints['lan'];
  final candidates = <Uri>[];
  if (lan is Map) {
    final port = lan['p'];
    final addresses = lan['a'];
    if (port is int && addresses is List) {
      for (final address in addresses) {
        if (address is String) candidates.add(Uri.parse('ws://$address:$port/'));
      }
    }
  }
  return candidates;
}

/// Connects a [RelayClient] to the first reachable of [candidates].
Future<RelayClient> connectToFirstReachable(
  List<Uri> candidates,
  SignalingSession session,
) async {
  P2PException? last;
  for (final uri in candidates) {
    final client = RelayClient();
    try {
      await client.connect(
        uri,
        roomId: session.roomId,
        selfId: session.selfId,
        timeout: const Duration(seconds: 3),
      );
      return client;
    } on P2PException catch (error) {
      last = error;
      await client.dispose();
    }
  }
  throw last ??
      const P2PException(
          P2PErrorCode.signalingFailure, 'No local host address available');
}
