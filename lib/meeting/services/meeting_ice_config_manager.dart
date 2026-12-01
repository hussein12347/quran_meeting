import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:p2p_rooms/p2p_rooms.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Multi-tier dynamic relay & ICE (STUN/TURN) manager modeled after
/// MaglisConfigManager in Recite-Quran/Natlu.
///
/// Tier 1: Cloudflare Edge Worker (`/config`)
/// Tier 2: jsDelivr Global CDN
/// Tier 3: GitHub Raw
/// Tier 4: Built-in hardcoded defaults from `maglis_config.json`
class MeetingIceConfigManager {
  static const List<String> defaultRelays = [
    'wss://quran-maglis.recitequrankarem.workers.dev',
    'wss://relay.damus.io',
    'wss://relay.primal.net',
    'wss://relay.snort.social',
  ];

  static const List<String> _deadDomains = [
    'nostr.mom',
    'nos.lol',
    'offchain.pub',
    'nostr.bitcoiner.social',
    'relay.nostr.band',
    'relay.0xchat.com',
  ];

  static const List<Map<String, dynamic>> defaultIceServerMaps = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
    {'urls': 'stun:stun.cloudflare.com:3478'},
    {'urls': 'stun:stun.relay.metered.ca:80'},
    {'urls': 'stun:free.expressturn.com:3478'},
    {
      'urls': 'turn:global.relay.metered.ca:80',
      'username': '44f9116bb80fac8c92b6bd6c',
      'credential': 'YunizT++uS0H1GRg',
    },
    {
      'urls': 'turn:global.relay.metered.ca:80?transport=tcp',
      'username': '44f9116bb80fac8c92b6bd6c',
      'credential': 'YunizT++uS0H1GRg',
    },
    {
      'urls': 'turn:global.relay.metered.ca:443',
      'username': '44f9116bb80fac8c92b6bd6c',
      'credential': 'YunizT++uS0H1GRg',
    },
    {
      'urls': 'turns:global.relay.metered.ca:443?transport=tcp',
      'username': '44f9116bb80fac8c92b6bd6c',
      'credential': 'YunizT++uS0H1GRg',
    },
    {
      'urls': 'turn:free.expressturn.com:3478',
      'username': '000000002109057653',
      'credential': 'mtGI2hInpxcwhvd4+cP1mdqXcSo=',
    },
    {
      'urls': 'turn:free.expressturn.com:3478?transport=tcp',
      'username': '000000002109057653',
      'credential': 'mtGI2hInpxcwhvd4+cP1mdqXcSo=',
    },
  ];

  static const _configEndpoints = [
    'https://quran-maglis.recitequrankarem.workers.dev/config',
    'https://cdn.jsdelivr.net/gh/Recite-Quran/Natlu@Natlu-%D8%A7%D9%84%D8%AD%D9%85%D8%AF%D9%84%D9%84%D9%87/maglis_relay/maglis_config.json',
    'https://raw.githubusercontent.com/Recite-Quran/Natlu/Natlu-%D8%A7%D9%84%D8%AD%D9%85%D8%AF%D9%84%D9%84%D9%87/maglis_relay/maglis_config.json',
  ];

  static const String _prefsRelaysKey = 'maglis_cached_relays';
  static const String _prefsRtcKey = 'maglis_cached_rtc';
  static const String _prefsVersionKey = 'maglis_config_version';
  static const int _syncTtlMs = 15 * 60 * 1000;

  static int _currentVersion = 6;
  static int _lastSuccessfulSyncMs = 0;
  static Future<void>? _syncFuture;

  static List<String> _relays = List<String>.from(defaultRelays);
  static List<IceServer> _iceServers = _parseServerList(defaultIceServerMaps);

  static List<Uri> get relays => _relays.map(Uri.parse).toList(growable: false);
  static List<IceServer> get iceServers =>
      List<IceServer>.unmodifiable(_iceServers);

  static Future<void> syncRemoteConfig() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_lastSuccessfulSyncMs > 0 &&
        (now - _lastSuccessfulSyncMs) < _syncTtlMs) {
      return Future<void>.value();
    }
    if (_syncFuture != null) return _syncFuture!;
    _syncFuture = _performSync().whenComplete(() {
      _syncFuture = null;
    });
    return _syncFuture!;
  }

  static Future<void> _performSync() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _loadCachedConfig(prefs);

      http.Response? bestRes;
      int highestVersion = _currentVersion;

      for (final url in _configEndpoints) {
        try {
          final res = await http
              .get(Uri.parse(url))
              .timeout(const Duration(milliseconds: 2500));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body);
            if (data is Map<String, dynamic>) {
              final v = (data['version'] as int?) ?? 0;
              if (v >= highestVersion) {
                bestRes = res;
                highestVersion = v;
                if (v > _currentVersion) break;
              }
            }
          }
        } catch (_) {}
      }

      if (bestRes != null && bestRes.statusCode == 200) {
        final data = jsonDecode(bestRes.body);
        if (data is Map<String, dynamic>) {
          final v = (data['version'] as int?) ?? highestVersion;
          _currentVersion = v;
          await prefs.setInt(_prefsVersionKey, v);

          if (data['relays'] is List) {
            final cleanedRelays = _filterRelays(data['relays'] as List);
            if (cleanedRelays.length >= 2) {
              _relays = cleanedRelays;
              await prefs.setString(_prefsRelaysKey, jsonEncode(cleanedRelays));
            }
          }

          if (data['iceServers'] is List &&
              (data['iceServers'] as List).isNotEmpty) {
            final parsed = _parseServerList(data['iceServers'] as List);
            if (parsed.isNotEmpty) {
              _iceServers = parsed;
              await prefs.setString(
                _prefsRtcKey,
                jsonEncode({'version': v, 'iceServers': data['iceServers']}),
              );
            }
          }
          _lastSuccessfulSyncMs = DateTime.now().millisecondsSinceEpoch;
        }
      }
    } catch (_) {
      // Fall back silently to cached or built-in defaults.
    }
  }

  static void _loadCachedConfig(SharedPreferences prefs) {
    try {
      final cachedRelaysJson = prefs.getString(_prefsRelaysKey);
      if (cachedRelaysJson != null) {
        final decoded = jsonDecode(cachedRelaysJson);
        if (decoded is List) {
          final cleaned = _filterRelays(decoded);
          if (cleaned.length >= 2) {
            _relays = cleaned;
          }
        }
      }

      final cachedVer = prefs.getInt(_prefsVersionKey) ?? 0;
      if (cachedVer > _currentVersion) {
        _currentVersion = cachedVer;
      }

      final cachedRtcJson = prefs.getString(_prefsRtcKey);
      if (cachedRtcJson != null) {
        final rtc = jsonDecode(cachedRtcJson);
        if (rtc is Map<String, dynamic>) {
          final ice = rtc['iceServers'];
          if (ice is List && ice.isNotEmpty && !_containsDeadTurn(ice)) {
            final rtcVer = (rtc['version'] as int?) ?? cachedVer;
            if (rtcVer >= _currentVersion) {
              final parsed = _parseServerList(ice);
              if (parsed.isNotEmpty) {
                _iceServers = parsed;
              }
            }
          }
        }
      }
    } catch (_) {}
  }

  static List<String> _filterRelays(List<dynamic> raw) {
    final cleaned = raw
        .map((e) => e.toString().trim())
        .where(
          (s) =>
              (s.startsWith('ws://') || s.startsWith('wss://')) &&
              !_deadDomains.any(s.contains),
        )
        .toList();
    if (cleaned.isNotEmpty && !cleaned.contains(defaultRelays.first)) {
      cleaned.insert(0, defaultRelays.first);
    }
    return cleaned;
  }

  static bool _containsDeadTurn(List<dynamic> ice) {
    return ice.any((entry) {
      if (entry is Map) {
        final user = entry['username']?.toString() ?? '';
        final urls = entry['urls']?.toString() ?? '';
        return user == '0xchat' ||
            user == 'openrelayproject' ||
            urls.contains('openrelay.metered.ca') ||
            urls.contains('52.76.210.159');
      }
      return false;
    });
  }

  static List<IceServer> _parseServerList(List<dynamic> rawList) {
    try {
      final parsed = parseIceServers({'iceServers': rawList});
      // Group entries with identical credentials so libwebrtc receives compact
      // IceServer entries (same structure as TurnServers.metered / PublicStun).
      final grouped = <String, List<String>>{};
      final creds = <String, ({String? user, String? pass})>{};
      for (final s in parsed) {
        final key = '${s.username ?? ''}\u0000${s.credential ?? ''}';
        grouped.putIfAbsent(key, () => <String>[]).addAll(s.urls);
        creds[key] = (user: s.username, pass: s.credential);
      }
      return grouped.entries
          .map((e) {
            final c = creds[e.key]!;
            return IceServer(
              urls: e.value.toSet().toList(growable: false),
              username: c.user,
              credential: c.pass,
            );
          })
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }
}

/// Supplies live ICE/TURN servers from [MeetingIceConfigManager] to P2PRooms.
class MaglisIceServerProvider implements IceServerProvider {
  const MaglisIceServerProvider();

  @override
  Future<List<IceServer>> fetch() async {
    await MeetingIceConfigManager.syncRemoteConfig();
    return MeetingIceConfigManager.iceServers;
  }
}
