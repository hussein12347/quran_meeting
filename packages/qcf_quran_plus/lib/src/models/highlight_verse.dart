import 'dart:ui';

/// A request to highlight one verse on a mushaf page or in the surah
/// reader.
class HighlightVerse {
  /// The ayah number within its surah.
  final int verseNumber;

  /// The surah number (1-114).
  final int surah;

  /// The mushaf page the verse is on (1-604).
  final int page;

  /// The highlight color.
  final Color color;

  /// Creates a [HighlightVerse].
  const HighlightVerse({
    required this.verseNumber,
    required this.page,
    required this.surah,
    required this.color,
  });

  /// A copy with the given fields replaced.
  HighlightVerse copyWith({
    int? verseNumber,
    int? page,
    int? surah,
    Color? color,
  }) =>
      HighlightVerse(
        verseNumber: verseNumber ?? this.verseNumber,
        page: page ?? this.page,
        surah: surah ?? this.surah,
        color: color ?? this.color,
      );

  /// Serializes to a JSON-compatible map.
  Map<String, dynamic> toMap() => {
        'verseNumber': verseNumber,
        'surah': surah,
        'page': page,
        'color': color.toARGB32(),
      };

  /// Restores a [HighlightVerse] from [HighlightVerse.toMap] output.
  factory HighlightVerse.fromMap(Map<String, dynamic> map) => HighlightVerse(
        verseNumber: (map['verseNumber'] as num).toInt(),
        page: (map['page'] as num).toInt(),
        surah: (map['surah'] as num).toInt(),
        color: Color((map['color'] as num).toInt()),
      );

  @override
  String toString() =>
      'HighlightVerse(surah: $surah, verseNumber: $verseNumber, page: $page, '
      'color: ${color.toARGB32()})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HighlightVerse &&
          other.verseNumber == verseNumber &&
          other.surah == surah &&
          other.page == page &&
          other.color.toARGB32() == color.toARGB32());

  @override
  int get hashCode => Object.hash(verseNumber, surah, page, color.toARGB32());
}
