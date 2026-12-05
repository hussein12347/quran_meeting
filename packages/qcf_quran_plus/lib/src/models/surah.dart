import 'ayah.dart';

/// A surah of the Holy Quran: its metadata and its ayahs.
class Surah {
  /// The 1-based surah index (1-114).
  final int index;

  /// The page the surah starts on.
  final int startPage;

  /// The page the surah ends on.
  int endPage;

  /// The transliterated surah name.
  final String nameEn;

  /// The Arabic surah name.
  final String nameAr;

  /// The ayahs of this surah.
  List<Ayah> ayahs;

  /// Creates a [Surah].
  Surah({
    required this.index,
    required this.startPage,
    required this.endPage,
    required this.nameEn,
    required this.nameAr,
    required this.ayahs,
  });

  /// Builds a [Surah] from a JSON map whose `ayahs` entries match
  /// [Ayah.fromJson].
  factory Surah.fromJson(Map<String, dynamic> json) => Surah(
        index: (json['index'] as num).toInt(),
        startPage: (json['start_page'] as num).toInt(),
        endPage: (json['end_page'] as num).toInt(),
        nameEn: json['name_en']?.toString() ?? '',
        nameAr: json['name_ar']?.toString() ?? '',
        ayahs: (json['ayahs'] as List)
            .map<Ayah>((a) => Ayah.fromJson(a as Map<String, dynamic>))
            .toList(),
      );

  /// Serializes this surah to a JSON-compatible map.
  Map<String, dynamic> toJson() => {
        'index': index,
        'start_page': startPage,
        'end_page': endPage,
        'name_en': nameEn,
        'name_ar': nameAr,
        'ayahs': ayahs.map((a) => a.toJson()).toList(),
      };
}
