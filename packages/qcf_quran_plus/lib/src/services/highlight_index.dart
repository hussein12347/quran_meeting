/// Memoized O(1) lookup indexes for verse and word highlights.
///
/// Rebuilding a `where(...).firstOrNull` scan for every word on every build
/// is what made audio-synced highlighting expensive in older renderers.
/// These indexes cost O(n) to build and are only rebuilt when the content
/// signature of the highlight list actually changes.
library;

import '../models/highlight_verse.dart';
import '../models/highlight_word.dart';

/// Fast lookup for [WordHighlight]s keyed by `surah-verse-wordIndex`.
class WordHighlightIndex {
  final Map<String, WordHighlight> _byWord;

  /// Content signature of the list this index was built from.
  final int signature;

  WordHighlightIndex._(this._byWord, this.signature);

  /// An index that matches nothing.
  static const WordHighlightIndex empty = _EmptyWordHighlightIndex();

  /// Builds an index from [highlights].
  factory WordHighlightIndex.build(List<WordHighlight> highlights) {
    final map = <String, WordHighlight>{};
    for (final h in highlights) {
      map['${h.surah}-${h.verseNumber}-${h.wordIndex}'] = h;
    }
    return WordHighlightIndex._(map, signatureOf(highlights));
  }

  /// Returns the highlight for exactly (`surah`, `verse`, `wordIndex`).
  WordHighlight? lookup(int surah, int verse, int wordIndex) =>
      _byWord['$surah-$verse-$wordIndex'];

  /// A cheap content hash (identity-independent), so a freshly rebuilt list
  /// with the same content still hits the memoized index.
  static int signatureOf(List<WordHighlight> list) {
    var hash = list.length;
    for (final h in list) {
      hash = 0x1fffffff &
          (hash +
              Object.hash(
                h.surah,
                h.verseNumber,
                h.wordIndex,
                h.textColor,
                h.backgroundColor,
              ));
    }
    return hash;
  }
}

class _EmptyWordHighlightIndex implements WordHighlightIndex {
  const _EmptyWordHighlightIndex();

  @override
  Map<String, WordHighlight> get _byWord => const {};

  @override
  int get signature => 0;

  @override
  WordHighlight? lookup(int surah, int verse, int wordIndex) => null;
}

/// Fast lookup for verse-level [HighlightVerse]s keyed by `surah-verse`.
class BookmarkIndex {
  final Map<String, HighlightVerse> _byAyah;

  /// Content signature of the list this index was built from.
  final int signature;

  BookmarkIndex._(this._byAyah, this.signature);

  /// An index that matches nothing.
  static const BookmarkIndex empty = _EmptyBookmarkIndex();

  /// Builds an index from [bookmarks].
  factory BookmarkIndex.build(List<HighlightVerse> bookmarks) {
    final map = <String, HighlightVerse>{};
    for (final b in bookmarks) {
      map['${b.surah}-${b.verseNumber}'] = b;
    }
    return BookmarkIndex._(map, signatureOf(bookmarks));
  }

  /// Whether (`surah`, `verse`) is highlighted.
  bool isHighlighted(int surah, int verse) =>
      _byAyah.containsKey('$surah-$verse');

  /// Returns the highlight for (`surah`, `verse`), or `null`.
  HighlightVerse? lookup(int surah, int verse) => _byAyah['$surah-$verse'];

  /// A cheap content hash (identity-independent).
  static int signatureOf(List<HighlightVerse> list) {
    var hash = list.length;
    for (final b in list) {
      hash = 0x1fffffff &
          (hash + Object.hash(b.surah, b.verseNumber, b.color.toARGB32()));
    }
    return hash;
  }
}

class _EmptyBookmarkIndex implements BookmarkIndex {
  const _EmptyBookmarkIndex();

  @override
  Map<String, HighlightVerse> get _byAyah => const {};

  @override
  int get signature => 0;

  @override
  bool isHighlighted(int surah, int verse) => false;

  @override
  HighlightVerse? lookup(int surah, int verse) => null;
}

/// Rebuilds a [WordHighlightIndex] only when the content signature changes.
class MemoizedWordHighlightIndex {
  WordHighlightIndex _current = WordHighlightIndex.empty;

  /// Returns the current index for [highlights], rebuilding only on change.
  WordHighlightIndex refresh(List<WordHighlight> highlights) {
    final signature = WordHighlightIndex.signatureOf(highlights);
    if (signature != _current.signature) {
      _current = WordHighlightIndex.build(highlights);
    }
    return _current;
  }
}

/// Rebuilds a [BookmarkIndex] only when the content signature changes.
class MemoizedBookmarkIndex {
  BookmarkIndex _current = BookmarkIndex.empty;

  /// Returns the current index for [bookmarks], rebuilding only on change.
  BookmarkIndex refresh(List<HighlightVerse> bookmarks) {
    final signature = BookmarkIndex.signatureOf(bookmarks);
    if (signature != _current.signature) {
      _current = BookmarkIndex.build(bookmarks);
    }
    return _current;
  }
}
