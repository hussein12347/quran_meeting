import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../errors/p2p_exception.dart';
import '../lan_hints.dart';
import '../relay_protocol.dart';
import '../signaling_adapter.dart';
import 'relay_hub.dart';

/// Signaling on a local network without Internet access or any server.
///
/// The host embeds a small WebSocket relay on a random port and announces the
/// room with UDP broadcast beacons. Joiners either use the addresses carried
/// by the invitation (preferred, works through QR codes) or listen for the
/// beacon of the room they want. This is plain UDP broadcast, not mDNS: it
/// needs no platform plugin but does not cross subnets and can be blocked by
/// client isolation on guest Wi-Fi.
///
/// After setup, media and data flow directly between devices on the LAN.
final class LocalNetworkSignalingAdapter implements SignalingAdapter {
  /// Creates an adapter.
  LocalNetworkSignalingAdapter({
    this.discoveryPort = 47474,
    this.discoveryTimeout = const Duration(seconds: 15),
    this.beaconInterval = const Duration(seconds: 2),
  });

  /// UDP port used for host beacons.
  final int discoveryPort;

  /// How long a joiner listens for a beacon when the invitation has no address.
  final Duration discoveryTimeout;

  /// Interval between beacons sent by the host.
  final Duration beaconInterval;

  /// Whether this platform can host a room and discover beacons.
  static const bool supportsHosting = true;

  final StreamController<SignalingMessage> _messages =
      StreamController<SignalingMessage>.broadcast();
  RelayHub? _hub;
  HttpServer? _server;
  RawDatagramSocket? _beaconSocket;
  Timer? _beaconTimer;
  RelayClient? _client;
  StreamSubscription<SignalingMessage>? _clientSubscription;
  SignalingSession? _session;
  Map<String, dynamic> _hints = const <String, dynamic>{};

  @override
  SignalingCapabilities get capabilities => const SignalingCapabilities(
        canReachAnyPeer: true,
        supportsBroadcast: true,
        supportsTrickleIce: true,
      );

  @override
  Map<String, dynamic> get invitationHints => _hints;

  @override
  Stream<SignalingMessage> get messages => _messages.stream;

  @override
  Future<void> connect(SignalingSession session) async {
    await disconnect();
    _session = session;
    if (session.isHost) {
      await _startHost(session);
    } else {
      await _startClient(session);
    }
  }

  Future<void> _startHost(SignalingSession session) async {
    final hub = RelayHub();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    server.listen((HttpRequest request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      try {
        hub.serve(await WebSocketTransformer.upgrade(request));
      } catch (_) {
        return;
      }
    }, onError: (Object _) {});
    final registered = hub.registerLocal(
      session.roomId,
      session.selfId,
      (String from, Map<String, dynamic> data) {
        if (!_messages.isClosed) {
          _messages.add(SignalingMessage(senderId: from, signal: data));
        }
      },
    );
    if (!registered) {
      await server.close(force: true);
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Could not register the host locally');
    }
    _hub = hub;
    _server = server;
    final addresses = await _localAddresses();
    _hints = <String, dynamic>{
      'lan': <String, dynamic>{'a': addresses, 'p': server.port},
    };
    await _startBeacon(session.roomId, server.port, addresses);
  }

  Future<List<String>> _localAddresses() async {
    final interfaces =
        await NetworkInterface.list(type: InternetAddressType.IPv4);
    return <String>[
      for (final networkInterface in interfaces)
        for (final address in networkInterface.addresses)
          if (!address.isLoopback) address.address,
    ];
  }

  Future<void> _startBeacon(String roomId, int port, List<String> local) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    _beaconSocket = socket;
    final payload = utf8.encode(
        jsonEncode(<String, dynamic>{'p2pr': 1, 'room': roomId, 'port': port}));
    final targets = <InternetAddress>{
      InternetAddress('255.255.255.255'),
      for (final address in local)
        InternetAddress('${address.substring(0, address.lastIndexOf('.'))}.255'),
    };
    void beacon() {
      for (final target in targets) {
        try {
          socket.send(payload, target, discoveryPort);
        } catch (_) {
          continue;
        }
      }
    }

    beacon();
    _beaconTimer = Timer.periodic(beaconInterval, (Timer _) => beacon());
  }

  Future<void> _startClient(SignalingSession session) async {
    final candidates = lanCandidates(session.hints);
    if (candidates.isEmpty) {
      candidates.add(await _discover(session.roomId));
    }
    final client = await connectToFirstReachable(candidates, session);
    _client = client;
    _clientSubscription = client.messages.listen(
      _messages.add,
      onError: (Object error) {
        if (!_messages.isClosed) _messages.addError(error);
      },
    );
  }

  Future<Uri> _discover(String roomId) async {
    final RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4, discoveryPort,
          reuseAddress: true);
    } catch (error) {
      throw P2PException(
          P2PErrorCode.signalingFailure, 'Cannot listen for LAN beacons',
          cause: error);
    }
    final found = Completer<Uri>();
    final subscription = socket.listen((RawSocketEvent event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null || datagram.data.length > 512) return;
      try {
        final decoded = jsonDecode(utf8.decode(datagram.data));
        if (decoded is Map &&
            decoded['p2pr'] == 1 &&
            decoded['room'] == roomId &&
            decoded['port'] is int &&
            !found.isCompleted) {
          found.complete(
              Uri.parse('ws://${datagram.address.address}:${decoded['port']}/'));
        }
      } catch (_) {
        return;
      }
    });
    try {
      return await found.future.timeout(discoveryTimeout);
    } on TimeoutException {
      throw const P2PException(P2PErrorCode.joinTimeout,
          'No host announcing this room was found on the local network');
    } finally {
      await subscription.cancel();
      socket.close();
    }
  }

  @override
  Future<void> sendSignal(String targetId, Map<String, dynamic> signal) async {
    final session = _session;
    if (session == null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling adapter is not connected');
    }
    final hub = _hub;
    if (hub != null) {
      hub.route(session.roomId, session.selfId, targetId, signal);
      return;
    }
    final client = _client;
    if (client == null) {
      throw const P2PException(
          P2PErrorCode.signalingFailure, 'Signaling adapter is not connected');
    }
    await client.send(targetId, signal);
  }

  @override
  Future<void> disconnect() async {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _beaconSocket?.close();
    _beaconSocket = null;
    await _clientSubscription?.cancel();
    _clientSubscription = null;
    final client = _client;
    _client = null;
    await client?.dispose();
    final hub = _hub;
    _hub = null;
    hub?.closeAll();
    final server = _server;
    _server = null;
    await server?.close(force: true);
    _session = null;
    _hints = const <String, dynamic>{};
  }
}
