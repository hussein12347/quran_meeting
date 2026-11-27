import 'dart:convert';
import 'dart:typed_data';

import '../errors/p2p_exception.dart';
import '../models/enums.dart';

/// Decoded data frame.
final class DataFrame {
  /// Creates a frame.
  const DataFrame({
    required this.kind,
    required this.topic,
    required this.messageId,
    required this.sequence,
    required this.payload,
    this.chunkIndex = 0,
    this.chunkCount = 1,
    this.totalSize = 0,
  });

  /// Payload type of the whole message.
  final DataKind kind;

  /// Application-defined label (may be empty).
  final String topic;

  /// Identifier shared by all chunks of one message.
  final int messageId;

  /// Per-sender counter of messages with the same reliability.
  final int sequence;

  /// Frame payload (a slice for chunked messages).
  final Uint8List payload;

  /// Zero-based chunk number.
  final int chunkIndex;

  /// Number of chunks of the message.
  final int chunkCount;

  /// Total payload size of the whole message.
  final int totalSize;

  /// Whether this frame is a part of a larger message.
  bool get isChunk => chunkCount > 1;
}

/// Binary wire format of application data.
///
/// Header (big endian): version u8, kind u8, flags u8, topicLength u8,
/// messageId u32, sequence u32, topic bytes, then for chunked messages
/// index u32, count u32, totalSize u32, followed by the payload.
abstract final class FrameCodec {
  static const int _version = 1;
  static const int _flagChunk = 1;

  /// Maximum topic size in UTF-8 bytes.
  static const int maxTopicBytes = 255;

  /// Upper bound for the encoded header.
  static const int maxHeaderBytes = 12 + maxTopicBytes + 12;

  /// Encodes one frame.
  static Uint8List encode(DataFrame frame) {
    final topic = utf8.encode(frame.topic);
    if (topic.length > maxTopicBytes) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'topic exceeds 255 bytes');
    }
    final chunked = frame.isChunk;
    final headerLength = 12 + topic.length + (chunked ? 12 : 0);
    final out = Uint8List(headerLength + frame.payload.length);
    final view = ByteData.sublistView(out);
    view.setUint8(0, _version);
    view.setUint8(1, frame.kind.index);
    view.setUint8(2, chunked ? _flagChunk : 0);
    view.setUint8(3, topic.length);
    view.setUint32(4, frame.messageId);
    view.setUint32(8, frame.sequence);
    out.setRange(12, 12 + topic.length, topic);
    var offset = 12 + topic.length;
    if (chunked) {
      view.setUint32(offset, frame.chunkIndex);
      view.setUint32(offset + 4, frame.chunkCount);
      view.setUint32(offset + 8, frame.totalSize);
      offset += 12;
    }
    out.setRange(offset, out.length, frame.payload);
    return out;
  }

  /// Decodes [bytes]; throws [P2PException] with `protocolViolation`.
  static DataFrame decode(Uint8List bytes) {
    if (bytes.length < 12) throw _bad('frame too short');
    final view = ByteData.sublistView(bytes);
    if (view.getUint8(0) != _version) throw _bad('unsupported frame version');
    final kindIndex = view.getUint8(1);
    if (kindIndex >= DataKind.values.length) throw _bad('unknown payload kind');
    final flags = view.getUint8(2);
    final topicLength = view.getUint8(3);
    var offset = 12 + topicLength;
    if (bytes.length < offset) throw _bad('truncated topic');
    final String topic;
    try {
      topic = utf8.decode(bytes.sublist(12, offset));
    } on FormatException {
      throw _bad('topic is not UTF-8');
    }
    var chunkIndex = 0;
    var chunkCount = 1;
    var totalSize = 0;
    if (flags & _flagChunk != 0) {
      if (bytes.length < offset + 12) throw _bad('truncated chunk header');
      chunkIndex = view.getUint32(offset);
      chunkCount = view.getUint32(offset + 4);
      totalSize = view.getUint32(offset + 8);
      offset += 12;
      if (chunkCount < 2 || chunkIndex >= chunkCount) {
        throw _bad('invalid chunk numbering');
      }
    }
    return DataFrame(
      kind: DataKind.values[kindIndex],
      topic: topic,
      messageId: view.getUint32(4),
      sequence: view.getUint32(8),
      payload: Uint8List.sublistView(bytes, offset),
      chunkIndex: chunkIndex,
      chunkCount: chunkCount,
      totalSize: totalSize,
    );
  }

  /// Splits [payload] into frames of at most [chunkSize] payload bytes.
  static Iterable<DataFrame> split({
    required DataKind kind,
    required String topic,
    required int messageId,
    required int sequence,
    required Uint8List payload,
    required int chunkSize,
  }) sync* {
    if (payload.length <= chunkSize) {
      yield DataFrame(
        kind: kind,
        topic: topic,
        messageId: messageId,
        sequence: sequence,
        payload: payload,
      );
      return;
    }
    final count = (payload.length + chunkSize - 1) ~/ chunkSize;
    for (var index = 0; index < count; index++) {
      final start = index * chunkSize;
      final end = start + chunkSize > payload.length
          ? payload.length
          : start + chunkSize;
      yield DataFrame(
        kind: kind,
        topic: topic,
        messageId: messageId,
        sequence: sequence,
        payload: Uint8List.sublistView(payload, start, end),
        chunkIndex: index,
        chunkCount: count,
        totalSize: payload.length,
      );
    }
  }

  static P2PException _bad(String message) =>
      P2PException(P2PErrorCode.protocolViolation, 'Invalid data frame: $message');
}

/// Whether sequence number [a] is newer than [b] (RFC 1982 serial arithmetic).
bool isNewerSequence(int a, int b) {
  final diff = (a - b) & 0xFFFFFFFF;
  return diff != 0 && diff < 0x80000000;
}
