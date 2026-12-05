import 'package:flutter/material.dart';

import '../tajweed/tajweed_api.dart';
import '../tajweed/tajweed_rule.dart';
import '../tajweed/tajweed_settings.dart';
import '../utils/quran_text_styles.dart';

/// The colour key of the tajweed rules: one row per rule with its colour,
/// Arabic name and (optionally) English name, grouped by family.
///
/// It follows [TajweedSettings]: your colour overrides are shown, rules you
/// switched off are hidden, and the natural madd appears only when it is on.
/// Tap a row with [onRuleTap] to open a rule card.
class TajweedLegend extends StatelessWidget {
  /// Whether the page the legend sits next to is dark.
  final bool isDark;

  /// Shows the English name under the Arabic one.
  final bool showEnglish;

  /// Called when a row is tapped.
  final void Function(TajweedRule rule)? onRuleTap;

  /// Text colour of the rule names. Defaults to the ambient text colour.
  final Color? textColor;

  /// Creates a [TajweedLegend].
  const TajweedLegend({
    super.key,
    this.isDark = false,
    this.showEnglish = true,
    this.onRuleTap,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TajweedSettings.instance,
      builder: (context, _) {
        final settings = TajweedSettings.instance;
        final color = textColor ?? DefaultTextStyle.of(context).style.color;
        final children = <Widget>[];
        for (final family in TajweedFamily.values) {
          final rules = [
            for (final r in TajweedRule.values)
              if (r.family == family && settings.isEnabled(r)) r,
          ];
          if (rules.isEmpty) continue;
          children.add(
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Text(
                showEnglish
                    ? '${family.label} · ${family.englishName}'
                    : family.label,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: color,
                ),
              ),
            ),
          );
          for (final rule in rules) {
            children.add(
              InkWell(
                onTap: onRuleTap == null ? null : () => onRuleTap!(rule),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        key: ValueKey('tajweed-swatch-${rule.name}'),
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: settings.colorOf(rule, isDark: isDark),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          showEnglish
                              ? '${rule.label}  ·  ${rule.englishName}'
                              : rule.label,
                          style: TextStyle(fontSize: 14, color: color),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
        }
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      },
    );
  }
}

/// A word drawn as text with its tajweed letters coloured, for rule cards and
/// word sheets. [rules] come from `getWordTajweedRules`.
class TajweedColoredWord extends StatelessWidget {
  /// The word text, as written in the ayah.
  final String word;

  /// The rules of the word.
  final List<TajweedLetterRule> rules;

  /// Dark colours when true.
  final bool isDark;

  /// Colour of the letters that carry no rule.
  final Color baseColor;

  /// Text size.
  final double fontSize;

  /// Creates a [TajweedColoredWord].
  const TajweedColoredWord({
    super.key,
    required this.word,
    required this.rules,
    required this.baseColor,
    this.isDark = false,
    this.fontSize = 28,
  });

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final r in rules) {
      if (r.start < cursor || r.end > word.length) continue;
      if (r.start > cursor) {
        spans.add(TextSpan(text: word.substring(cursor, r.start)));
      }
      spans.add(
        TextSpan(
          text: word.substring(r.start, r.end),
          style: TextStyle(
            color: TajweedSettings.instance.colorOf(r.rule, isDark: isDark),
          ),
        ),
      );
      cursor = r.end;
    }
    if (cursor < word.length) spans.add(TextSpan(text: word.substring(cursor)));
    return Text.rich(
      TextSpan(
        style: QuranTextStyles.tajweedHafsStyle(
          color: baseColor,
          fontSize: fontSize,
        ),
        children: spans,
      ),
      textDirection: TextDirection.rtl,
    );
  }
}
