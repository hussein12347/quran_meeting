import 'dart:typed_data';

import '../config/data_config.dart';
import '../errors/p2p_exception.dart';
import 'frame.dart';

final class _Transfer {
  _Transfer(this.first, this.buffer, this.now);

  final DataFrame first;
  final Uint8List buffer;
  int nextIndex = 1;
  int written = 0;
  DateTime now;
}

/// Reassembles chunked messages from one sender with bounded memory.
final class Reassembler {
  /// Creates a reassembler honoring [config].
  Reassembler(this.config, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  /// Limits to enforce.
  final DataConfig config;

  final DateTime Function() _clock;
  final Map<int, _Transfer> _transfers = <int, _Transfer>{};
  int _bufferedBytes = 0;

  /// Bytes currently held for incomplete messages.
  int get bufferedBytes => _bufferedBytes;

  /// Number of incomplete messages.
  int get inFlight => _transfers.length;

  /// Feeds [frame]; returns the complete message or null if more chunks are
  /// needed. Throws [P2PException] when limits or ordering are violated, in
  /// which case the offending transfer is discarded.
  DataFrame? add(DataFrame frame) {
    if (!frame.isChunk) return frame;
    expire();
    final existing = _transfers[frame.messageId];
    if (existing == null) {
      if (frame.chunkIndex != 0) {
        throw const P2PException(
            P2PErrorCode.protocolViolation, 'Chunk of unknown transfer');
      }
      if (frame.totalSize > config.maxMessageSize) {
        throw const P2PException(
            P2PErrorCode.messageTooLarge, 'Incoming message exceeds limit');
      }
      if (_transfers.length >= config.maxInFlightTransfers ||
          _bufferedBytes + frame.totalSize > config.maxReassemblyBytes) {
        throw const P2PException(P2PErrorCode.protocolViolation,
            'Too many concurrent incoming transfers');
      }
      final transfer =
          _Transfer(frame, Uint8List(frame.totalSize), _clock());
      _transfers[frame.messageId] = transfer;
      _bufferedBytes += frame.totalSize;
      return _append(transfer, frame);
    }
    if (frame.chunkIndex != existing.nextIndex ||
        frame.chunkCount != existing.first.chunkCount ||
        frame.totalSize != existing.first.totalSize) {
      _discard(frame.messageId);
      throw const P2PException(
          P2PErrorCode.protocolViolation, 'Out-of-order or inconsistent chunk');
    }
    return _append(existing, frame);
  }

  DataFrame? _append(_Transfer transfer, DataFrame frame) {
    final end = transfer.written + frame.payload.length;
    if (end > transfer.buffer.length) {
      _discard(frame.messageId);
      throw const P2PException(
          P2PErrorCode.protocolViolation, 'Chunk exceeds declared size');
    }
    transfer.buffer.setRange(transfer.written, end, frame.payload);
    transfer.written = end;
    transfer.nextIndex = frame.chunkIndex + 1;
    transfer.now = _clock();
    if (frame.chunkIndex + 1 < frame.chunkCount) return null;
    _discard(frame.messageId);
    if (end != transfer.buffer.length) {
      throw const P2PException(
          P2PErrorCode.protocolViolation, 'Chunks do not add up to total size');
    }
    return DataFrame(
      kind: transfer.first.kind,
      topic: transfer.first.topic,
      messageId: transfer.first.messageId,
      sequence: transfer.first.sequence,
      payload: transfer.buffer,
    );
  }

  /// Drops transfers that saw no chunk for [DataConfig.transferTimeout].
  int expire() {
    final now = _clock();
    final stale = <int>[
      for (final entry in _transfers.entries)
        if (now.difference(entry.value.now) > config.transferTimeout) entry.key,
    ];
    stale.forEach(_discard);
    return stale.length;
  }

  void _discard(int messageId) {
    final removed = _transfers.remove(messageId);
    if (removed != null) _bufferedBytes -= removed.buffer.length;
  }

  /// Releases all buffered data.
  void clear() {
    _transfers.clear();
    _bufferedBytes = 0;
  }
}
