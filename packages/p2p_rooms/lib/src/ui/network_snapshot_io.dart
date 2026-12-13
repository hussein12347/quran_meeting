import 'dart:io';

/// Whether [networkSnapshot] works on this platform.
const bool networkSnapshotSupported = true;

/// A stable fingerprint of the usable network addresses; empty when there
/// is none, null when the list could not be read.
///
/// IPv4 addresses are listed individually. For IPv6 only the interface
/// names count, because temporary (privacy) addresses rotate on their own
/// and would look like a network switch every few hours.
Future<String?> networkSnapshot() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final keys = <String>{};
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.isLoopback || address.isLinkLocal) continue;
        if (address.type == InternetAddressType.IPv4) {
          if (address.address.startsWith('169.254.')) continue;
          keys.add('${interface.name}|${address.address}');
        } else {
          keys.add('${interface.name}|v6');
        }
      }
    }
    final sorted = keys.toList()..sort();
    return sorted.join(',');
  } catch (_) {
    return null;
  }
}
