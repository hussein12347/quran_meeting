import '../errors/p2p_exception.dart';

/// Limits and tuning of the data transport.
final class DataConfig {
  /// Creates a configuration.
  const DataConfig({
    this.maxMessageSize = 16 * 1024 * 1024,
    this.maxUnreliableMessageSize = 16 * 1024,
    this.chunkSize = 16 * 1024,
    this.highWaterMark = 1024 * 1024,
    this.lowWaterMark = 256 * 1024,
    this.unreliableDropThreshold = 256 * 1024,
    this.sendTimeout = const Duration(seconds: 20),
    this.maxInFlightTransfers = 8,
    this.maxReassemblyBytes = 32 * 1024 * 1024,
    this.transferTimeout = const Duration(seconds: 30),
    this.dropStaleUnreliable = true,
    this.unreliableMaxRetransmits = 1,
    this.maxFileSize = 1024 * 1024 * 1024,
    this.fileWindowBytes = 512 * 1024,
    this.maxActiveTransfers = 8,
    this.fileOfferTimeout = const Duration(seconds: 60),
    this.fileStallTimeout = const Duration(seconds: 30),
  });

  /// Largest accepted reliable message (before chunking).
  final int maxMessageSize;

  /// Largest accepted unreliable message. Large datagram-like messages are
  /// fragmented by SCTP and lose entirely if one fragment is lost.
  final int maxUnreliableMessageSize;

  /// Payload bytes per chunk of a large reliable message.
  final int chunkSize;

  /// Senders wait while a channel buffers more than this many bytes.
  final int highWaterMark;

  /// Senders resume when the buffer falls below this many bytes.
  final int lowWaterMark;

  /// Unreliable messages are dropped while the buffer exceeds this size.
  final int unreliableDropThreshold;

  /// Maximum wait for a congested channel before failing the send.
  final Duration sendTimeout;

  /// Concurrent incomplete chunked messages accepted from one sender.
  final int maxInFlightTransfers;

  /// Total bytes buffered for incomplete messages from one sender.
  final int maxReassemblyBytes;

  /// Incomplete transfers are discarded after this much inactivity.
  final Duration transferTimeout;

  /// Discard unreliable messages older than the newest one already received
  /// from the same sender and topic.
  final bool dropStaleUnreliable;

  /// Retransmission attempts of the unreliable channel (1..10). Zero is not
  /// accepted: the browser implementation of flutter_webrtc ignores 0 and
  /// would silently make the channel fully reliable, so the smallest value
  /// that behaves the same on every platform is used.
  final int unreliableMaxRetransmits;

  /// Largest file a participant may offer or accept.
  final int maxFileSize;

  /// Bytes a sender may have in flight before the receiver confirms them.
  /// This bounds the memory a transfer can occupy on the receiving side.
  final int fileWindowBytes;

  /// Simultaneous file transfers (both directions together).
  final int maxActiveTransfers;

  /// How long an offer waits for accept or reject.
  final Duration fileOfferTimeout;

  /// A transfer without progress for this long fails.
  final Duration fileStallTimeout;

  /// Throws [P2PException] when a value is out of range.
  void validate() {
    if (chunkSize < 512 || chunkSize > 60 * 1024) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'chunkSize must be 512..61440');
    }
    if (maxMessageSize < chunkSize || maxMessageSize > 512 * 1024 * 1024) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'maxMessageSize must be between chunkSize and 512 MiB');
    }
    if (maxUnreliableMessageSize < 1 || maxUnreliableMessageSize > 60 * 1024) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'maxUnreliableMessageSize must be 1..61440');
    }
    if (lowWaterMark < 0 || highWaterMark <= lowWaterMark) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'highWaterMark must exceed lowWaterMark');
    }
    if (maxInFlightTransfers < 1 || maxReassemblyBytes < maxMessageSize) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'maxReassemblyBytes must be at least maxMessageSize');
    }
    if (unreliableMaxRetransmits < 1 || unreliableMaxRetransmits > 10) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'unreliableMaxRetransmits must be 1..10');
    }
    if (maxFileSize < 1 || maxFileSize > 0xFFFFFFFF * 1024) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'maxFileSize is out of range');
    }
    if (fileWindowBytes < chunkSize * 2) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'fileWindowBytes must be at least two chunks');
    }
    if (maxActiveTransfers < 1 ||
        fileOfferTimeout <= Duration.zero ||
        fileStallTimeout <= Duration.zero) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'file transfer limits and timeouts must be positive');
    }
    if (sendTimeout <= Duration.zero || transferTimeout <= Duration.zero) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'timeouts must be positive');
    }
  }
}
