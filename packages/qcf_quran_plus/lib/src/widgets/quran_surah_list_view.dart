import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../qcf_quran_plus.dart' show quran;
import '../models/highlight_verse.dart';
import '../models/highlight_word.dart';
import 'basmallah_widget.dart';
import 'surah_header_widget.dart';
import 'ayah_ink_text.dart';
import 'ayah_marker.dart';
import 'letter_highlight.dart';

/// A vertically scrollable reader for one surah.
///
/// RTL out of the box, with a surah header and basmallah at the top, then a
/// card per ayah. Supports word taps, verse long-presses, word and verse
/// highlights, tajweed and dark mode, and a fully custom [ayahBuilder].
///
/// Requires the dataset to be loaded first (see `QcfQuranPlus.init`).
class QuranSurahListView extends StatelessWidget {
  /// The 1-based surah number (1-114) to display.
  final int surahNumber;

  /// Verse-level highlights (active audio verse, bookmarks, ...).
  final List<HighlightVerse> highlights;

  /// Word-level highlights.
  final List<WordHighlight> wordHighlights;

  /// Called when a verse is long-pressed: `(surah, verse, details)`.
  final void Function(
    int surahNumber,
    int verseNumber,
    LongPressStartDetails details,
  )? onLongPress;

  /// Called when a word is tapped: `(surah, verse, wordIndex, word)`.
  final void Function(
    int surahNumber,
    int verseNumber,
    int wordIndex,
    String word,
  )? onWordTap;

  /// Optional override for the ayah text style; replaces the default QCF
  /// style when provided.
  final TextStyle? ayahStyle;

  /// Custom surah header builder. Defaults to [SurahHeaderWidget].
  final Widget Function(BuildContext context, int surahNumber)?
      surahHeaderBuilder;

  /// Custom basmallah builder. Defaults to [BasmallahWidget]. Not shown for
  /// surah At-Tawbah (9).
  final Widget Function(BuildContext context, int surahNumber)?
      basmallahBuilder;

  /// Fully custom ayah container builder. Receives the pre-built ayah text
  /// widget plus its highlight state, so you can wrap it in your own
  /// decoration, audio controls, tafsir cards, etc.
  final Widget Function(
    BuildContext context,
    int surahNumber,
    int verseNumber,
    int pageNumber,
    Widget ayahWidget,
    bool isHighlighted,
    Color highlightColor,
  )? ayahBuilder;

  /// Controller for programmatic scrolling to an ayah index.
  final ItemScrollController? itemScrollController;

  /// Listener for the currently visible indices.
  final ItemPositionsListener? itemPositionsListener;

  /// The first visible index (0 is the surah header).
  final int initialScrollIndex;

  /// Whether to render with tajweed coloring.
  final bool isTajweed;

  /// Whether dark mode is active.
  final bool isDarkMode;

  /// Colour of the ayah-end medallion. Null keeps the default green.
  final Color? ayahMarkerColor;

  /// Colour of the ayah-end medallion in dark mode.
  final Color? ayahMarkerDarkColor;

  /// Replaces the ayah-end medallion with your own widget. See
  /// [AyahMarkerTheme].
  final AyahMarkerBuilder? ayahMarkerBuilder;

  /// Letters to highlight. See [LetterHighlight].
  final List<LetterHighlight> letterHighlights;

  /// Called when a letter is tapped: surah, ayah, 0-based word, 0-based
  /// letter, the letter's character.
  final LetterTapCallback? onLetterTap;

  /// Optional font size override for the ayah text.
  final double? fontSize;

  /// Creates a [QuranSurahListView].
  const QuranSurahListView({
    super.key,
    required this.surahNumber,
    required this.highlights,
    this.wordHighlights = const [],
    this.onWordTap,
    this.onLongPress,
    this.ayahStyle,
    this.surahHeaderBuilder,
    this.basmallahBuilder,
    this.ayahBuilder,
    this.itemScrollController,
    this.itemPositionsListener,
    this.initialScrollIndex = 0,
    this.isTajweed = true,
    this.ayahMarkerColor,
    this.ayahMarkerDarkColor,
    this.ayahMarkerBuilder,
    this.letterHighlights = const [],
    this.onLetterTap,
    this.isDarkMode = false,
    this.fontSize,
  });

  static final RegExp _wordSplit = RegExp(r'\s+');
  static final RegExp _digitsOnly = RegExp(
    '^[\\d٠-٩۩۞ۤ\\u06D6-\\u06DC\\u06DE\\u06E4\\u06E9]+\$',
  );

  @override
  Widget build(BuildContext context) {
    final surahAyahs =
        quran.where((a) => (a['sora'] as num).toInt() == surahNumber).toList();

    return LetterHighlightTheme(
      highlights: letterHighlights,
      onLetterTap: onLetterTap,
      child: AyahMarkerTheme(
        color: ayahMarkerColor,
        darkColor: ayahMarkerDarkColor,
        builder: ayahMarkerBuilder,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: ScrollablePositionedList.builder(
            itemScrollController: itemScrollController,
            itemPositionsListener: itemPositionsListener,
            initialScrollIndex: initialScrollIndex,
            physics: const BouncingScrollPhysics(),
            // +1 reserves index 0 for the header section.
            itemCount: surahAyahs.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  children: [
                    const SizedBox(height: 16),
                    surahHeaderBuilder?.call(context, surahNumber) ??
                        SurahHeaderWidget(
                          suraNumber: surahNumber,
                          isDark: isDarkMode,
                        ),
                    if (surahNumber != 9)
                      basmallahBuilder?.call(context, surahNumber) ??
                          BasmallahWidget(surahNumber, isDark: isDarkMode),
                    const SizedBox(height: 16),
                  ],
                );
              }

              final ayahData = surahAyahs[index - 1] as Map<String, dynamic>;
              final verseNumber = (ayahData['aya_no'] as num).toInt();
              final pageNumber = (ayahData['page'] as num).toInt();

              final plainText =
                  ayahData['aya_text'].toString().replaceAll('\n', ' ').trim();

              final logicalWords = plainText
                  .split(_wordSplit)
                  .where((w) => w.isNotEmpty && !_digitsOnly.hasMatch(w))
                  .toList();

              final defaultStyle = ayahStyle ?? const TextStyle();
              final ink = defaultStyle.color ??
                  DefaultTextStyle.of(context).style.color ??
                  (isDarkMode ? Colors.white : Colors.black);

              // O(1) per-word highlight lookup for this verse.
              final verseHighlights = <int, WordHighlight>{};
              for (final h in wordHighlights) {
                if (h.surah == surahNumber && h.verseNumber == verseNumber) {
                  verseHighlights[h.wordIndex] = h;
                }
              }

              final ayahWidget = AyahInkText(
                surah: surahNumber,
                ayah: verseNumber,
                page: pageNumber,
                wordCount: logicalWords.length,
                logicalWords: logicalWords,
                fontSize: fontSize ?? defaultStyle.fontSize ?? 26,
                color: ink,
                isDark: isDarkMode,
                family: isTajweed,
                highlights: verseHighlights,
                onWordTap: onWordTap,
              );

              HighlightVerse? match;
              for (final h in highlights) {
                if (h.surah == surahNumber && h.verseNumber == verseNumber) {
                  match = h;
                  break;
                }
              }
              final isHighlighted = match != null;
              final highlightColor = match?.color ?? Colors.transparent;

              final child = GestureDetector(
                onLongPressStart: (details) =>
                    onLongPress?.call(surahNumber, verseNumber, details),
                child: ayahBuilder != null
                    ? ayahBuilder!(
                        context,
                        surahNumber,
                        verseNumber,
                        pageNumber,
                        ayahWidget,
                        isHighlighted,
                        highlightColor,
                      )
                    : Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        margin: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isHighlighted
                              ? highlightColor.withValues(alpha: 0.3)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ayahWidget,
                      ),
              );

              return KeyedSubtree(
                key: ValueKey('ayah_${surahNumber}_$verseNumber'),
                child: child,
              );
            },
          ),
        ),
      ),
    );
  }
}
