import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'tajweed_rule.dart';

/// App-wide tajweed display settings: which rules are drawn, in which
/// colours, and whether the very frequent rules are included.
///
/// The widgets read these settings every time they paint, so a change shows
/// at once with no rebuild of your own. [revision] is a [ValueListenable] you
/// can listen to (for example to refresh a legend).
///
/// ```dart
/// TajweedSettings.instance
///   ..setColor(TajweedRule.ikhfa, Colors.teal)
///   ..setEnabled(TajweedRule.tafkhim, false);
/// ```
class TajweedSettings extends ChangeNotifier {
  TajweedSettings._();

  /// The one settings object.
  static final TajweedSettings instance = TajweedSettings._();

  final Map<TajweedRule, Color> _colors = {};
  final Set<TajweedRule> _disabled = {};
  bool _includeNaturalMadd = false;
  bool _includeTafkhim = true;
  int _revision = 0;

  /// Increases at every change. Used as a cache key by the painters.
  int get revision => _revision;

  /// Whether the natural madd (two counts) is coloured. Off by default,
  /// because it is by far the most frequent rule.
  bool get includeNaturalMadd => _includeNaturalMadd;

  /// Whether tafkhim / tarqiq (ra, isti'la letters, lam of the divine name)
  /// is coloured. On by default, as in qcf_quran_lite.
  bool get includeTafkhim => _includeTafkhim;

  /// The colours you set, per rule (both light and dark pages).
  Map<TajweedRule, Color> get colorOverrides => Map.unmodifiable(_colors);

  /// The rules switched off.
  Set<TajweedRule> get disabledRules => Set.unmodifiable(_disabled);

  /// Whether [rule] is drawn.
  bool isEnabled(TajweedRule rule) {
    if (_disabled.contains(rule)) return false;
    if (rule.isNaturalMadd && !_includeNaturalMadd) return false;
    if (rule.family == TajweedFamily.tafkhim && !_includeTafkhim) return false;
    return true;
  }

  /// Colours [rule] with [color] on every page, or restores its default when
  /// [color] is `null`.
  void setColor(TajweedRule rule, Color? color) {
    if (color == null) {
      if (_colors.remove(rule) == null) return;
    } else {
      if (_colors[rule] == color) return;
      _colors[rule] = color;
    }
    _changed();
  }

  /// Switches [rule] on or off.
  void setEnabled(TajweedRule rule, bool enabled) {
    final changed = enabled ? _disabled.remove(rule) : _disabled.add(rule);
    if (changed) _changed();
  }

  /// Switches the natural madd on or off.
  void setIncludeNaturalMadd(bool value) {
    if (_includeNaturalMadd == value) return;
    _includeNaturalMadd = value;
    _changed();
  }

  /// Switches tafkhim / tarqiq on or off.
  void setIncludeTafkhim(bool value) {
    if (_includeTafkhim == value) return;
    _includeTafkhim = value;
    _changed();
  }

  /// Back to the defaults.
  void reset() {
    _colors.clear();
    _disabled.clear();
    _includeNaturalMadd = false;
    _includeTafkhim = true;
    _changed();
  }

  void _changed() {
    _revision++;
    notifyListeners();
  }

  /// The colour [rule] is drawn in on a light or dark page: your override if
  /// you set one, else the package colour (lifted towards white on dark).
  Color colorOf(TajweedRule rule, {required bool isDark}) =>
      _colors[rule] ?? (isDark ? _darkDefault(rule) : rule.color);

  static final Map<TajweedRule, Color> _darkCache = {};
  static Color _darkDefault(TajweedRule rule) => _darkCache.putIfAbsent(
        rule,
        () => Color.lerp(rule.color, const Color(0xFFFFFFFF), 0.42)!,
      );
}
