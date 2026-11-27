import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../config/data_config.dart';
import '../errors/p2p_exception.dart';
import '../models/enums.dart';

/// Topic carrying file transfer control messages.
const String fileControlTopic = 'p2p.file';

/// Topic carrying file data chunks.
const String fileDataTopic = 'p2p.file.d';

/// Topics starting with this prefix are reserved for the package.
const String reservedTopicPrefix = 'p2p.';

const int _chunkHeaderBytes = 8;

/// Direction of a transfer from the local point of view.
enum TransferDirection {
  /// The local participant sends the file.
  outgoing,

  /// The local participant receives the file.
  incoming,
}

/// Lifecycle of a transfer.
enum TransferState {
  /// Offered, waiting for the receiver.
  pending,

  /// Data is flowing.
  active,

  /// Fully delivered and verified.
  completed,

  /// Cancelled by either side.
  cancelled,

  /// The receiver declined the offer.
  rejected,

  /// Connection loss, stall, size or integrity failure.
  failed,
}

/// Progress snapshot of a transfer.
final class TransferProgress {
  /// Creates a snapshot.
  const TransferProgress(this.transferredBytes, this.totalBytes);

  /// Bytes sent (outgoing) or received (incoming) so far.
  final int transferredBytes;

  /// Declared file size.
  final int totalBytes;

  /// Completed share between 0 and 1 (1 for an empty file).
  double get fraction =>
      totalBytes == 0 ? 1 : (transferredBytes / totalBytes).clamp(0, 1);
}

/// One file transfer with one participant.
///
/// A transfer is not resumable: if the connection is rebuilt or lost, it
/// fails and must be started again from the beginning.
final class FileTransfer {
  FileTransfer._({
    required this.id,
    required this.peerId,
    required this.name,
    required this.size,
    required this.direction,
    required this.mimeType,
    required this.metadata,
  }) {
    _done.future.ignore();
  }

  /// Identifier chosen by the sender, unique per sender.
  final int id;

  /// The other participant.
  final String peerId;

  /// File name as announced by the sender. Never use it as a path without
  /// sanitizing it.
  final String name;

  /// Declared size in bytes.
  final int size;

  /// Local role.
  final TransferDirection direction;

  /// Media type announced by the sender, if any.
  final String? mimeType;

  /// Application metadata announced by the sender.
  final Map<String, dynamic> metadata;

  final Completer<void> _done = Completer<void>();
  final StreamController<TransferProgress> _progress =
      StreamController<TransferProgress>.broadcast();
  final Completer<bool> _accepted = Completer<bool>();
  final Completer<void> _delivered = Completer<void>();
  late final ByteConversionSink _hash = sha256.startChunkedConversion(_digest);
  final _DigestCollector _digest = _DigestCollector();

  StreamController<Uint8List>? _data;
  TransferState _state = TransferState.pending;
  P2PException? _failure;
  Completer<void>? _windowWait;
  Timer? _offerTimer;
  DateTime _lastProgress = DateTime.fromMillisecondsSinceEpoch(0);
  int _transferred = 0;
  int _acked = 0;
  int _nextIndex = 0;
  bool _consumerPaused = true;

  /// Current state.
  TransferState get state => _state;

  /// Bytes moved so far.
  int get transferredBytes => _transferred;

  /// Progress updates (throttled to about 20 per second, plus the last one).
  Stream<TransferProgress> get progress => _progress.stream;

  /// Completes when the receiver confirmed the verified file (outgoing) or
  /// the whole file was handed to [data] (incoming). Completes with a
  /// [P2PException] when the transfer is rejected, cancelled or fails.
  Future<void> get done => _done.future;

  /// Received bytes, in order (incoming transfers after accepting).
  ///
  /// Pausing the subscription pauses the sender once its window is full, so
  /// memory stays bounded by `DataConfig.fileWindowBytes`. Cancelling the
  /// subscription cancels the transfer.
  Stream<Uint8List>? get data => _data?.stream;

  /// Collects the whole incoming file in memory.
  Future<Uint8List> readAll() async {
    final stream = _data?.stream;
    if (stream == null) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'Only accepted incoming transfers have data');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    await done;
    return builder.takeBytes();
  }

  /// Cancels the transfer and tells the other side.
  Future<void> cancel({String reason = 'cancelled'}) =>
      _service?._cancelByUser(this, reason) ?? Future<void>.value();

  FileTransferService? _service;
}

/// A file offered by another participant.
final class FileOffer {
  FileOffer._(this._transfer, this._service);

  final FileTransfer _transfer;
  final FileTransferService _service;
  bool _answered = false;

  /// Offering participant.
  String get from => _transfer.peerId;

  /// Transfer identifier.
  int get id => _transfer.id;

  /// Announced file name (untrusted).
  String get name => _transfer.name;

  /// Declared size in bytes.
  int get size => _transfer.size;

  /// Announced media type, if any.
  String? get mimeType => _transfer.mimeType;

  /// Application metadata.
  Map<String, dynamic> get metadata => _transfer.metadata;

  /// Accepts the file; read it from [FileTransfer.data].
  Future<FileTransfer> accept() {
    _claim();
    return _service._accept(_transfer);
  }

  /// Declines the file.
  Future<void> reject([String reason = 'rejected']) {
    _claim();
    return _service._rejectByUser(_transfer, reason);
  }

  void _claim() {
    if (_answered || _transfer._state != TransferState.pending) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'The offer was already answered or expired');
    }
    _answered = true;
  }
}

/// What the transfer service needs from its room.
abstract interface class FileTransferHost {
  /// Sends one message over the reliable channel to [peerId].
  Future<bool> sendReliable(
      String peerId, DataKind kind, String topic, Uint8List payload);

  /// An offer arrived.
  void onOffer(FileOffer offer);

  /// Diagnostics.
  void log(String message);
}

final class _DigestCollector implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Streaming file transfer over the reliable data channel.
///
/// Protocol (all messages ordered on one reliable channel): the sender sends
/// an offer; the receiver accepts or rejects; the sender streams numbered
/// chunks while at most `fileWindowBytes` are unconfirmed; the receiver
/// confirms consumed bytes, which is how a slow consumer slows the sender;
/// finally the sender sends the SHA-256 of the file and the receiver confirms
/// it after verifying size and hash.
final class FileTransferService {
  /// Creates a service.
  FileTransferService({required this.config, required this.host});

  /// Limits.
  final DataConfig config;

  /// Owner.
  final FileTransferHost host;

  final Map<String, FileTransfer> _transfers = <String, FileTransfer>{};
  final Random _random = Random.secure();
  bool _disposed = false;

  /// Transfers that are not finished.
  List<FileTransfer> get active =>
      List<FileTransfer>.unmodifiable(_transfers.values);

  static String _key(TransferDirection direction, String peerId, int id) =>
      '${direction.name}|$peerId|$id';

  int get _chunkPayload => config.chunkSize - _chunkHeaderBytes;

  // ------------------------------------------------------------------ sending

  /// Offers a file to [peerId] and streams [source] once accepted.
  ///
  /// [source] must produce exactly [size] bytes.
  Future<FileTransfer> send({
    required String peerId,
    required String name,
    required int size,
    required Stream<List<int>> source,
    String? mimeType,
    Map<String, dynamic>? metadata,
  }) async {
    if (_disposed) {
      throw const P2PException(
          P2PErrorCode.disposed, 'The room was disposed');
    }
    if (name.isEmpty || name.length > 255) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'name must be 1..255 characters');
    }
    if (size < 0 || size > config.maxFileSize) {
      throw P2PException(P2PErrorCode.messageTooLarge,
          'File of $size bytes exceeds the limit of ${config.maxFileSize}');
    }
    if (_transfers.length >= config.maxActiveTransfers) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'Too many active transfers');
    }
    final meta = metadata ?? const <String, dynamic>{};
    final announcement = jsonEncode(meta);
    if (announcement.length > 4096) {
      throw const P2PException(P2PErrorCode.messageTooLarge,
          'metadata exceeds 4096 characters');
    }
    var id = _random.nextInt(0x7FFFFFFE) + 1;
    while (_transfers.containsKey(_key(TransferDirection.outgoing, peerId, id))) {
      id = _random.nextInt(0x7FFFFFFE) + 1;
    }
    final transfer = FileTransfer._(
      id: id,
      peerId: peerId,
      name: name,
      size: size,
      direction: TransferDirection.outgoing,
      mimeType: mimeType,
      metadata: Map<String, dynamic>.unmodifiable(meta),
    ).._service = this;
    final key = _key(TransferDirection.outgoing, peerId, id);
    _transfers[key] = transfer;
    try {
      await _sendControl(transfer, <String, dynamic>{
        't': 'o',
        'id': id,
        'n': name,
        's': size,
        if (mimeType != null) 'm': mimeType,
        'x': meta,
      });
    } catch (error) {
      _transfers.remove(key);
      _closeStreams(transfer);
      rethrow;
    }
    unawaited(_runSender(transfer, source));
    return transfer;
  }

  Future<void> _runSender(
      FileTransfer transfer, Stream<List<int>> source) async {
    final iterator = StreamIterator<List<int>>(source);
    try {
      final accepted = await transfer._accepted.future.timeout(
        config.fileOfferTimeout + const Duration(seconds: 5),
        onTimeout: () => throw const P2PException(P2PErrorCode.transferFailed,
            'The receiver did not answer the offer'),
      );
      _ensureRunning(transfer);
      if (!accepted) return;
      transfer._state = TransferState.active;
      while (await iterator.moveNext()) {
        final part = iterator.current;
        final bytes = part is Uint8List ? part : Uint8List.fromList(part);
        for (var offset = 0; offset < bytes.length; offset += _chunkPayload) {
          final end = min(offset + _chunkPayload, bytes.length);
          await _sendChunk(transfer, Uint8List.sublistView(bytes, offset, end));
        }
      }
      _ensureRunning(transfer);
      if (transfer._transferred != transfer.size) {
        throw P2PException(
            P2PErrorCode.invalidConfiguration,
            'The source produced ${transfer._transferred} of '
            '${transfer.size} declared bytes');
      }
      transfer._hash.close();
      await _sendControl(transfer, <String, dynamic>{
        't': 'd',
        'id': transfer.id,
        'h': transfer._digest.value.toString(),
      });
      await transfer._delivered.future.timeout(
        config.fileStallTimeout,
        onTimeout: () => throw const P2PException(P2PErrorCode.transferFailed,
            'The receiver did not confirm the file'),
      );
    } catch (error) {
      if (!_isFinished(transfer)) {
        final failure = error is P2PException
            ? error
            : P2PException(P2PErrorCode.transferFailed, 'Sending failed',
                cause: error, peerId: transfer.peerId);
        unawaited(_sendControl(transfer, <String, dynamic>{
          't': 'c',
          'id': transfer.id,
          'why': failure.message,
        }).catchError((Object _) {}));
        _finish(transfer, TransferState.failed, failure);
      }
    } finally {
      try {
        await iterator.cancel();
      } catch (_) {}
    }
  }

  Future<void> _sendChunk(FileTransfer transfer, Uint8List slice) async {
    _ensureRunning(transfer);
    while (transfer._transferred - transfer._acked >= config.fileWindowBytes) {
      final wait = transfer._windowWait = Completer<void>();
      await wait.future.timeout(
        config.fileStallTimeout,
        onTimeout: () => throw P2PException(P2PErrorCode.transferFailed,
            'The transfer stalled', peerId: transfer.peerId),
      );
      _ensureRunning(transfer);
    }
    if (transfer._transferred + slice.length > transfer.size) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'The source produced more bytes than the declared size');
    }
    final payload = Uint8List(_chunkHeaderBytes + slice.length);
    ByteData.sublistView(payload)
      ..setUint32(0, transfer.id)
      ..setUint32(4, transfer._nextIndex);
    payload.setRange(_chunkHeaderBytes, payload.length, slice);
    final accepted = await host.sendReliable(
        transfer.peerId, DataKind.binary, fileDataTopic, payload);
    if (!accepted) {
      throw P2PException(P2PErrorCode.dataChannelClosed,
          'The channel refused a file chunk',
          peerId: transfer.peerId);
    }
    transfer._hash.add(slice);
    transfer._nextIndex++;
    transfer._transferred += slice.length;
    _emitProgress(transfer);
  }

  // ---------------------------------------------------------------- receiving

  /// Handles a message addressed to the file protocol.
  void handleFrame(
      String peerId, String topic, DataKind kind, Uint8List payload) {
    if (_disposed) return;
    if (topic == fileDataTopic && kind == DataKind.binary) {
      _onChunk(peerId, payload);
    } else if (topic == fileControlTopic && kind == DataKind.json) {
      try {
        final decoded = jsonDecode(utf8.decode(payload));
        if (decoded is Map<String, dynamic>) _onControl(peerId, decoded);
      } catch (error) {
        host.log('malformed file control message from $peerId: $error');
      }
    }
  }

  void _onControl(String peerId, Map<String, dynamic> message) {
    final id = message['id'];
    if (id is! int) return;
    switch (message['t']) {
      case 'o':
        _onOffer(peerId, id, message);
      case 'a':
        final transfer = _transfers[_key(TransferDirection.outgoing, peerId, id)];
        if (transfer != null && !transfer._accepted.isCompleted) {
          transfer._accepted.complete(true);
        }
      case 'r':
        final transfer = _transfers[_key(TransferDirection.outgoing, peerId, id)];
        if (transfer != null) {
          _finish(
              transfer,
              TransferState.rejected,
              P2PException(P2PErrorCode.transferRejected,
                  'The receiver declined: ${_text(message['why'])}',
                  peerId: peerId));
        }
      case 'k':
        _onAck(peerId, id, message);
      case 'd':
        _onDone(peerId, id, message);
      case 'c':
        for (final direction in TransferDirection.values) {
          final transfer = _transfers[_key(direction, peerId, id)];
          if (transfer != null) {
            _finish(
                transfer,
                TransferState.cancelled,
                P2PException(P2PErrorCode.transferCancelled,
                    'The other side cancelled: ${_text(message['why'])}',
                    peerId: peerId));
          }
        }
    }
  }

  static String _text(Object? value) =>
      value is String ? (value.length > 120 ? value.substring(0, 120) : value) : '';

  void _onOffer(String peerId, int id, Map<String, dynamic> message) {
    final key = _key(TransferDirection.incoming, peerId, id);
    if (_transfers.containsKey(key)) return;
    final name = message['n'];
    final size = message['s'];
    final mime = message['m'];
    final meta = message['x'];
    String? refusal;
    if (name is! String || name.isEmpty || name.length > 255) {
      refusal = 'invalid name';
    } else if (size is! int || size < 0) {
      refusal = 'invalid size';
    } else if (size > config.maxFileSize) {
      refusal = 'file too large';
    } else if (_transfers.length >= config.maxActiveTransfers) {
      refusal = 'busy';
    } else if (meta != null && meta is! Map) {
      refusal = 'invalid metadata';
    }
    if (refusal != null) {
      _sendRaw(peerId, <String, dynamic>{'t': 'r', 'id': id, 'why': refusal});
      return;
    }
    final transfer = FileTransfer._(
      id: id,
      peerId: peerId,
      name: name as String,
      size: size as int,
      direction: TransferDirection.incoming,
      mimeType: mime is String && mime.length <= 128 ? mime : null,
      metadata: meta is Map
          ? Map<String, dynamic>.unmodifiable(Map<String, dynamic>.from(meta))
          : const <String, dynamic>{},
    ).._service = this;
    _transfers[key] = transfer;
    transfer._offerTimer = Timer(config.fileOfferTimeout, () {
      if (transfer._state == TransferState.pending) {
        unawaited(_rejectByUser(transfer, 'no answer'));
      }
    });
    host.onOffer(FileOffer._(transfer, this));
  }

  Future<FileTransfer> _accept(FileTransfer transfer) async {
    if (_isFinished(transfer)) {
      throw P2PException(P2PErrorCode.transferFailed,
          'The offer is no longer valid',
          peerId: transfer.peerId);
    }
    transfer._offerTimer?.cancel();
    transfer._state = TransferState.active;
    final controller = StreamController<Uint8List>(
      onListen: () {
        transfer._consumerPaused = false;
        _maybeAck(transfer, force: transfer._transferred > transfer._acked);
      },
      onPause: () => transfer._consumerPaused = true,
      onResume: () {
        transfer._consumerPaused = false;
        _maybeAck(transfer, force: transfer._transferred > transfer._acked);
      },
      onCancel: () {
        if (!_isFinished(transfer)) {
          unawaited(_cancelByUser(transfer, 'the receiver stopped reading'));
        }
      },
    );
    transfer._data = controller;
    try {
      await _sendControl(transfer, <String, dynamic>{
        't': 'a',
        'id': transfer.id,
      });
    } catch (error) {
      _finish(
          transfer,
          TransferState.failed,
          error is P2PException
              ? error
              : P2PException(P2PErrorCode.transferFailed,
                  'Could not accept the file',
                  cause: error, peerId: transfer.peerId));
      rethrow;
    }
    return transfer;
  }

  Future<void> _rejectByUser(FileTransfer transfer, String reason) async {
    if (_isFinished(transfer)) return;
    unawaited(_sendControl(transfer, <String, dynamic>{
      't': 'r',
      'id': transfer.id,
      'why': reason,
    }).catchError((Object _) {}));
    _finish(
        transfer,
        TransferState.rejected,
        P2PException(P2PErrorCode.transferRejected, 'Offer rejected: $reason',
            peerId: transfer.peerId));
  }

  void _onChunk(String peerId, Uint8List payload) {
    if (payload.length <= _chunkHeaderBytes) return;
    final header = ByteData.sublistView(payload, 0, _chunkHeaderBytes);
    final id = header.getUint32(0);
    final index = header.getUint32(4);
    final transfer = _transfers[_key(TransferDirection.incoming, peerId, id)];
    final controller = transfer?._data;
    if (transfer == null ||
        controller == null ||
        transfer._state != TransferState.active) {
      return;
    }
    final chunk = Uint8List.sublistView(payload, _chunkHeaderBytes);
    if (index != transfer._nextIndex ||
        transfer._transferred + chunk.length > transfer.size) {
      _abort(transfer, 'chunk out of order or beyond the declared size');
      return;
    }
    transfer._hash.add(chunk);
    transfer._nextIndex++;
    transfer._transferred += chunk.length;
    if (!controller.isClosed) controller.add(chunk);
    _emitProgress(transfer);
    _maybeAck(transfer);
  }

  void _onDone(String peerId, int id, Map<String, dynamic> message) {
    final transfer = _transfers[_key(TransferDirection.incoming, peerId, id)];
    if (transfer == null || transfer._state != TransferState.active) return;
    transfer._hash.close();
    final expected = message['h'];
    if (transfer._transferred != transfer.size ||
        expected is! String ||
        expected != transfer._digest.value.toString()) {
      _abort(transfer, 'size or checksum mismatch');
      return;
    }
    _sendRaw(peerId, <String, dynamic>{
      't': 'k',
      'id': id,
      'b': transfer.size,
      'f': 1,
    });
    _finish(transfer, TransferState.completed, null);
  }

  void _onAck(String peerId, int id, Map<String, dynamic> message) {
    final transfer = _transfers[_key(TransferDirection.outgoing, peerId, id)];
    final bytes = message['b'];
    if (transfer == null || bytes is! int) return;
    if (bytes < transfer._acked || bytes > transfer._transferred) return;
    transfer._acked = bytes;
    final wait = transfer._windowWait;
    if (wait != null && !wait.isCompleted) wait.complete();
    if (message['f'] == 1 && bytes == transfer.size) {
      if (!transfer._delivered.isCompleted) transfer._delivered.complete();
      _finish(transfer, TransferState.completed, null);
    }
  }

  void _maybeAck(FileTransfer transfer, {bool force = false}) {
    if (transfer._consumerPaused || _isFinished(transfer)) return;
    final step = max(config.chunkSize, config.fileWindowBytes ~/ 4);
    if (force || transfer._transferred - transfer._acked >= step) {
      transfer._acked = transfer._transferred;
      _sendRaw(transfer.peerId, <String, dynamic>{
        't': 'k',
        'id': transfer.id,
        'b': transfer._acked,
      });
    }
  }

  // ------------------------------------------------------------------- common

  Future<void> _cancelByUser(FileTransfer transfer, String reason) async {
    if (_isFinished(transfer)) return;
    unawaited(_sendControl(transfer, <String, dynamic>{
      't': 'c',
      'id': transfer.id,
      'why': reason,
    }).catchError((Object _) {}));
    _finish(
        transfer,
        TransferState.cancelled,
        P2PException(P2PErrorCode.transferCancelled, 'Cancelled: $reason',
            peerId: transfer.peerId));
  }

  void _abort(FileTransfer transfer, String reason) {
    _sendRaw(transfer.peerId,
        <String, dynamic>{'t': 'c', 'id': transfer.id, 'why': reason});
    _finish(
        transfer,
        TransferState.failed,
        P2PException(P2PErrorCode.protocolViolation, reason,
            peerId: transfer.peerId));
  }

  /// Fails every transfer with [peerId]; the connection was lost or rebuilt.
  void peerLost(String peerId) {
    for (final transfer in List<FileTransfer>.of(_transfers.values)) {
      if (transfer.peerId != peerId) continue;
      _finish(
          transfer,
          TransferState.failed,
          P2PException(P2PErrorCode.dataChannelClosed,
              'The connection to the participant was lost during the transfer',
              peerId: peerId));
    }
  }

  /// Fails every transfer; the room ends.
  void dispose() {
    _disposed = true;
    for (final transfer in List<FileTransfer>.of(_transfers.values)) {
      _finish(
          transfer,
          TransferState.failed,
          P2PException(P2PErrorCode.disposed, 'The room ended',
              peerId: transfer.peerId));
    }
  }

  bool _isFinished(FileTransfer transfer) =>
      transfer._state == TransferState.completed ||
      transfer._state == TransferState.cancelled ||
      transfer._state == TransferState.rejected ||
      transfer._state == TransferState.failed;

  void _ensureRunning(FileTransfer transfer) {
    if (_isFinished(transfer)) {
      throw transfer._failure ??
          P2PException(P2PErrorCode.transferCancelled, 'Transfer finished',
              peerId: transfer.peerId);
    }
  }

  void _finish(
      FileTransfer transfer, TransferState state, P2PException? failure) {
    if (_isFinished(transfer)) return;
    transfer._state = state;
    transfer._failure = failure;
    transfer._offerTimer?.cancel();
    _transfers.remove(_key(transfer.direction, transfer.peerId, transfer.id));
    if (!transfer._accepted.isCompleted) transfer._accepted.complete(false);
    final wait = transfer._windowWait;
    if (wait != null && !wait.isCompleted) wait.complete();
    if (failure == null) {
      transfer._transferred = transfer.size;
      _emitProgress(transfer, force: true);
      if (!transfer._done.isCompleted) transfer._done.complete();
    } else if (!transfer._done.isCompleted) {
      transfer._done.completeError(failure);
    }
    if (!transfer._delivered.isCompleted) {
      if (failure == null) {
        transfer._delivered.complete();
      } else {
        transfer._delivered.completeError(failure);
        transfer._delivered.future.ignore();
      }
    }
    _closeStreams(transfer, failure: failure);
  }

  void _closeStreams(FileTransfer transfer, {P2PException? failure}) {
    final data = transfer._data;
    if (data != null && !data.isClosed) {
      if (failure != null && data.hasListener) data.addError(failure);
      unawaited(data.close());
    }
    if (!transfer._progress.isClosed) unawaited(transfer._progress.close());
  }

  void _emitProgress(FileTransfer transfer, {bool force = false}) {
    if (transfer._progress.isClosed || !transfer._progress.hasListener) return;
    final now = DateTime.now();
    if (!force &&
        now.difference(transfer._lastProgress) <
            const Duration(milliseconds: 50)) {
      return;
    }
    transfer._lastProgress = now;
    transfer._progress
        .add(TransferProgress(transfer._transferred, transfer.size));
  }

  Future<void> _sendControl(FileTransfer transfer, Map<String, dynamic> body) =>
      _sendBody(transfer.peerId, body);

  Future<void> _sendBody(String peerId, Map<String, dynamic> body) async {
    final accepted = await host.sendReliable(peerId, DataKind.json,
        fileControlTopic, Uint8List.fromList(utf8.encode(jsonEncode(body))));
    if (!accepted) {
      throw P2PException(P2PErrorCode.dataChannelClosed,
          'The channel refused a file control message',
          peerId: peerId);
    }
  }

  void _sendRaw(String peerId, Map<String, dynamic> body) {
    unawaited(_sendBody(peerId, body).catchError((Object error) {
      host.log('file control message to $peerId failed: $error');
    }));
  }
}
