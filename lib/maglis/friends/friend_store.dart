import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/maglis_signal.dart';

/// Somebody who agreed to be called by us, and to call us.
class MaglisFriend {
  /// The public half of the key their app keeps for good. Only friends know it.
  final String id;

  /// What they call themselves now, and what they did when we became friends.
  String name, firstName;

  /// What we call them. Nobody else knows.
  String alias;

  /// The word they gave us with their request. They know us by it until they
  /// have heard from us once: then it is null.
  String? token;

  /// When we became friends, and last called each other, in milliseconds. 0 for
  /// never.
  int addedAt, calledAt;

  MaglisFriend({
    required this.id,
    required this.name,
    String? firstName,
    this.alias = '',
    this.token,
    this.addedAt = 0,
    this.calledAt = 0,
  }) : firstName = firstName ?? name;

  String get shortTitle => alias.isNotEmpty ? alias : name;

  /// The name on the screen. Whoever has a new one is still recognised by the
  /// old one behind it. The invisible signs keep Arabic and Latin names apart.
  String get title => alias.isNotEmpty || name == firstName
      ? shortTitle
      : '\u2068$name\u2069 (\u2068$firstName\u2069)';

  /// Returns whether that is a new name.
  bool rename(String name) {
    if (name.isEmpty || name == this.name) return false;
    this.name = name;
    if (firstName.isEmpty) firstName = name;
    return true;
  }

  static const int maxName = 30;

  static String cleanName(Object? name) =>
      name is String ? String.fromCharCodes(name.trim().runes.take(maxName)) : '';

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'f': firstName,
        'a': alias,
        'k': ?token,
        'added': addedAt,
        'called': calledAt,
      };

  static MaglisFriend? fromJson(Object? json) => switch (json) {
        {'id': final String id} => MaglisFriend(
            id: id,
            name: cleanName(json['n']),
            firstName: json['f'] as String?,
            alias: cleanName(json['a']),
            token: json['k'] as String?,
            addedAt: json['added'] as int? ?? 0,
            calledAt: json['called'] as int? ?? 0,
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
