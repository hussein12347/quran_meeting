/// Deterministic offer-initiator rule that eliminates SDP glare by construction.
///
/// For any pair `(localId, remoteId)`, the peer with the lexicographically
/// smaller ID is always the offerer (`localId.compareTo(remoteId) < 0`).
/// The other peer never initiates offers; when it needs renegotiation it sends
/// a `renegotiate` signal and waits.
abstract final class InitiatorPolicy {
  /// Returns `true` if [localParticipantId] must initiate offers to
  /// [remoteParticipantId].
  static bool isInitiator({
    required String localParticipantId,
    required String remoteParticipantId,
  }) {
    if (localParticipantId == remoteParticipantId) {
      throw ArgumentError('localParticipantId and remoteParticipantId must differ');
    }
    return localParticipantId.compareTo(remoteParticipantId) < 0;
  }
}

