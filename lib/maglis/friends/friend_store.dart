import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/maglis_signal.dart';

/// Somebody who agreed to be called by us, and to call us.
class MaglisFriend {
  /// The public half of the key their app keeps for good. Only friends know it.
  final String id;
  final String name;

  /// The word they gave us with their request. They know us by it until they
  /// have heard from us once: then it is null.
  final String? token;

  const MaglisFriend({required this.id, required this.name, this.token});

  static const int maxName = 30;

  static String cleanName(Object? name) =>
      name is String ? String.fromCharCodes(name.trim().runes.take(maxName)) : '';

  Map<String, dynamic> toJson() => {'id': id, 'n': name, 'k': ?token};

  static MaglisFriend? fromJson(Object? json) => switch (json) {
        {'id': final String id} => MaglisFriend(
            id: id,
            name: cleanName(json['n']),
            token: json['k'] as String?,
          ),
        _ => null,
      };
}

/// Keeps our key and our friends on this device. Only a backup of the phone has
/// them, too.
class FriendStore {
  static const String _keyKey = 'maglis_friend_key';
  static const String _friendsKey = 'maglis_friends';
  static const String _asksKey = 'maglis_friend_asks';

  late final String privateKey;
  List<MaglisFriend> friends = [];

  /// The words we gave with requests that nobody has accepted yet.
  List<String> asks = [];

  /// Throws when the device does not let us read: a new key would then replace
  /// the one our friends know.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    var key = prefs.getString(_keyKey);
    if (key == null) {
      key = MaglisCrypto.randomHex32();
      await prefs.setString(_keyKey, key);
    }
    privateKey = key;
    asks = prefs.getStringList(_asksKey) ?? [];
    try {
      final saved = jsonDecode(prefs.getString(_friendsKey) ?? '[]') as List;
      friends = [for (final item in saved) ?MaglisFriend.fromJson(item)];
    } catch (_) {} // Damaged: nothing of it can be used.
  }

  Future<void> save() async {
    final list = jsonEncode([for (final friend in friends) friend.toJson()]);
    final words = List.of(asks);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_friendsKey, list);
    await prefs.setStringList(_asksKey, words);
  }
}
