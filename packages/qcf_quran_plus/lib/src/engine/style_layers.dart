/// The layered style stack, ported to pure Dart from
/// [Quran Engine](https://github.com/quran-ws/quran-engine)
/// (`docs/HOW-IT-WORKS.md`, "What colour each outline is"; `docs/API.md`,
/// styles).
///
/// Styles are rules on layers: base, theme, highlight, selection, top. A
/// rule addresses a scope (a whole surah, an ayah, one word of an ayah),
/// carries text and/or background colors, and returns a handle; removing the
/// handle undoes exactly that rule. Resolution follows the engine's order:
/// the higher layer wins, and within a layer the more specific selector
/// wins, then the newest rule.
library;

import 'dart:ui';

/// The style layers, lowest to highest precedence.
enum StyleLayer {
  /// The page's own colors.
  base,

  /// App theme overrides (dark mode, paper/ink choices).
  theme,

  /// Reading highlights (active recitation ayah, bookmarks).
  highlight,

  /// User selection.
  selection,

  /// Transient top-most effects.
  top,
}

/// The scope a [StyleRule] addresses. A `null` field is a wildcard, so
/// `StyleTarget(surah: 2)` colors every word of surah 2 and
/// `StyleTarget(surah: 2, ayah: 255, wordIndex: 3)` colors one word.
class StyleTarget {
  /// The surah number, or `null` for any surah.
  final int? surah;

  /// The ayah number, or `null` for any ayah.
  final int? ayah;

  /// The logical word index, or `null` for the whole ayah.
  final int? wordIndex;

  /// Creates a [StyleTarget].
  const StyleTarget({this.surah, this.ayah, this.wordIndex});

  /// Addresses one whole ayah.
  const StyleTarget.ayah(int surah, int ayah) : this(surah: surah, ayah: ayah);

  /// Addresses one word of an ayah.
  const StyleTarget.word(int surah, int ayah, int wordIndex)
      : this(surah: surah, ayah: ayah, wordIndex: wordIndex);

  /// How specific this target is: more non-null fields win inside a layer.
  int get specificity =>
      (surah != null ? 1 : 0) +
      (ayah != null ? 1 : 0) +
      (wordIndex != null ? 1 : 0);

  bool _matches(int surah, int ayah, int? wordIndex) {
    if (this.surah != null && this.surah != surah) return false;
    if (this.ayah != null && this.ayah != ayah) return false;
    if (this.wordIndex != null) {
      // A word rule never matches an ayah-level query, and only its own word.
      if (wordIndex == null || this.wordIndex != wordIndex) return false;
    }
    return true;
  }
}

/// A color rule: [target] on [layer] gets these colors.
class StyleRule {
  /// The scope the rule addresses.
  final StyleTarget target;

  /// The layer the rule sits on.
  final StyleLayer layer;

  /// Text (ink) color, or `null` to leave it to lower layers.
  final Color? textColor;

  /// Background (band) color, or `null` to leave it to lower layers.
  final Color? backgroundColor;

  /// Creates a [StyleRule].
  const StyleRule({
    required this.target,
    required this.layer,
    this.textColor,
    this.backgroundColor,
  });
}

/// The handle of an added rule. Removing it undoes exactly that rule.
class StyleHandle {
  /// The rule's id within its [StyleEngine].
  final int id;

  const StyleHandle._(this.id);

  @override
  bool operator ==(Object other) => other is StyleHandle && other.id == id;

  @override
  int get hashCode => id;
}

/// The colors one target resolves to.
class ResolvedStyle {
  /// The winning text color, or `null` when no rule supplies one.
  final Color? textColor;

  /// The winning background color, or `null` when no rule supplies one.
  final Color? backgroundColor;

  /// Creates a [ResolvedStyle].
  const ResolvedStyle({this.textColor, this.backgroundColor});

  /// No rule matched.
  static const ResolvedStyle empty = ResolvedStyle();
}

/// The style stack: rules on layers, resolved per word or per ayah.
class StyleEngine {
  final List<({int id, StyleRule rule})> _rules = [];
  var _nextId = 1;
  var _revision = 0;

  /// Increases every time a rule is added or removed, so a renderer that
  /// caches resolved colors knows when to resolve again.
  int get revision => _revision;

  /// Adds [rule] and returns its handle. Removing the handle undoes exactly
  /// this rule.
  StyleHandle addRule(StyleRule rule) {
    final handle = StyleHandle._(_nextId++);
    _rules.add((id: handle.id, rule: rule));
    _revision++;
    return handle;
  }

  /// Removes the rule of [handle]. Returns whether a rule was removed.
  bool remove(StyleHandle handle) {
    final before = _rules.length;
    _rules.removeWhere((entry) => entry.id == handle.id);
    final removed = _rules.length != before;
    if (removed) _revision++;
    return removed;
  }

  /// Removes every rule on [layer]. Returns how many rules were removed.
  int clearLayer(StyleLayer layer) {
    final before = _rules.length;
    _rules.removeWhere((entry) => entry.rule.layer == layer);
    final removed = before - _rules.length;
    if (removed > 0) _revision++;
    return removed;
  }

  /// Resolves the colors of (`surah`, `ayah`), or of one word of it when
  /// [wordIndex] is given.
  ///
  /// Per property, the highest layer with a matching rule wins; within a
  /// layer the more specific selector wins, then the newest rule (the same
  /// order the engine documents).
  ///
  /// An ayah-scoped rule's background is a band behind the whole ayah (the
  /// engine's "a highlight is a rule plus, optionally, a band"): when
  /// [wordIndex] is given it does not paint behind each word; only
  /// word-scoped rules contribute a word background.
  ResolvedStyle resolve({
    required int surah,
    required int ayah,
    int? wordIndex,
  }) {
    ({int rank, Color color})? text;
    ({int rank, Color color})? background;

    for (var i = 0; i < _rules.length; i++) {
      final rule = _rules[i].rule;
      if (!rule.target._matches(surah, ayah, wordIndex)) continue;
      // Rank: layer dominates, then specificity, then insertion order.
      final rank =
          (rule.layer.index << 24) | (rule.target.specificity << 16) | i;
      final textColor = rule.textColor;
      if (textColor != null && (text == null || rank > text.rank)) {
        text = (rank: rank, color: textColor);
      }
      final backgroundColor = rule.backgroundColor;
      // At word level, an ayah-scoped background is the ayah's band and is
      // left to the ayah-level resolve.
      final contributesBackground = backgroundColor != null &&
          (wordIndex == null || rule.target.wordIndex != null);
      if (contributesBackground &&
          (background == null || rank > background.rank)) {
        background = (rank: rank, color: backgroundColor);
      }
    }

    if (text == null && background == null) return ResolvedStyle.empty;
    return ResolvedStyle(
      textColor: text?.color,
      backgroundColor: background?.color,
    );
  }
}
