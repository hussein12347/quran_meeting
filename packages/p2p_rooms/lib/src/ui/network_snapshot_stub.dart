/// Browsers do not expose network interfaces.
const bool networkSnapshotSupported = false;

/// Always unknown in browsers.
Future<String?> networkSnapshot() async => null;
