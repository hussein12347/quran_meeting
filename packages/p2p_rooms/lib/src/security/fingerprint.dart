import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Extracts the first `a=fingerprint:` value (algorithm and hex digest) from
/// an SDP document, or null when it has none.
String? fingerprintFromSdp(String? sdp) {
  if (sdp == null) return null;
  for (final line in const LineSplitter().convert(sdp)) {
    if (line.startsWith('a=fingerprint:')) {
      final value = line.substring('a=fingerprint:'.length).trim();
      return value.isEmpty ? null : value.toLowerCase();
    }
  }
  return null;
}

/// Short human-comparable code derived from the two DTLS fingerprints of a
/// connection.
///
/// Both ends compute the same code only when they negotiated the same
/// certificates, so reading it aloud (or comparing it on screen) detects a
/// man in the middle on the signaling channel. The code carries 40 bits: it
/// is meant to be compared once per participant, not to be a secret.
String securityCodeFor(String localFingerprint, String remoteFingerprint) {
  final ordered = <String>[
    localFingerprint.toLowerCase(),
    remoteFingerprint.toLowerCase()
  ]..sort();
  final digest = sha256.convert(utf8.encode('p2p_rooms-sc1|${ordered.join('|')}')).bytes;
  var value = 0;
  for (var i = 0; i < 5; i++) {
    value = (value << 8) | digest[i];
  }
  final digits = (value % 1000000000000).toString().padLeft(12, '0');
  return '${digits.substring(0, 4)}-${digits.substring(4, 8)}-${digits.substring(8)}';
}
