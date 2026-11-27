import 'enums.dart';

/// Outcome of a send operation.
final class SendReport {
  /// Creates a report.
  const SendReport({
    required this.deliveredTo,
    required this.dropped,
    required this.failed,
    required this.sizeBytes,
  });

  /// Participants whose channel accepted the message.
  final List<String> deliveredTo;

  /// Participants skipped because their unreliable channel was congested.
  final List<String> dropped;

  /// Participants for which sending failed, with the cause.
  final Map<String, Object> failed;

  /// Encoded payload size.
  final int sizeBytes;

  /// Whether every addressed participant accepted the message.
  bool get complete => dropped.isEmpty && failed.isEmpty;
}

/// A message received over a data channel.
final class DataMessage {
  /// Creates a message.
  const DataMessage({
    required this.senderId,
    required this.data,
    required this.kind,
    required this.reliability,
    required this.topic,
    required this.sequence,
    required this.sizeBytes,
    required this.receivedAt,
  });

  /// Participant that sent the message.
  final String senderId;

  /// Decoded payload: JSON value, [String] or `Uint8List` depending on [kind].
  final Object? data;

  /// Payload type.
  final DataKind kind;

  /// Channel the message used.
  final DataReliability reliability;

  /// Application-defined label.
  final String topic;

  /// Per-sender counter within the reliability class.
  final int sequence;

  /// Encoded payload size.
  final int sizeBytes;

  /// Local reception time.
  final DateTime receivedAt;
}

/// Transport statistics of one peer connection.
final class ConnectionStats {
  /// Creates statistics.
  const ConnectionStats({
    required this.participantId,
    required this.bytesSent,
    required this.bytesReceived,
    required this.messagesSent,
    required this.messagesReceived,
    required this.unreliableDropped,
    this.roundTrip,
    this.availableOutgoingBitrate,
    this.candidateType,
    this.usesRelay = false,
    this.packetsLost,
  });

  /// Remote participant.
  final String participantId;

  /// Bytes sent on the selected candidate pair (0 if unavailable).
  final int bytesSent;

  /// Bytes received on the selected candidate pair (0 if unavailable).
  final int bytesReceived;

  /// Application messages sent over data channels.
  final int messagesSent;

  /// Application messages received over data channels.
  final int messagesReceived;

  /// Unreliable messages dropped locally because of congestion.
  final int unreliableDropped;

  /// Current round-trip time reported by ICE.
  final Duration? roundTrip;

  /// Congestion-controller estimate in bits per second.
  final double? availableOutgoingBitrate;

  /// Type of the selected local candidate: host, srflx, prflx or relay.
  final String? candidateType;

  /// Whether traffic goes through a TURN relay.
  final bool usesRelay;

  /// Inbound RTP packets lost across all media streams.
  final int? packetsLost;
}
