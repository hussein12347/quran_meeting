/// The mushaf atlas: the whole-Quran index that answers cross-page lookups
/// without scanning the verse dataset.
///
/// This is a pure-Dart port of the atlas concept of
/// [Quran Engine](https://github.com/quran-ws/quran-engine) (`atlas.qva` /
/// `atlas.json`): one small index, loaded once, resolves which page holds an
/// ayah, the page range of a surah, where each juz and quarter starts, and a
/// surah by its name in Arabic or English.
library;

/// A surah entry of the atlas.
class AtlasSurah {
  /// The 1-based surah number (1-114).
  final int number;

  /// Transliterated name (e.g. `Al Fatiha`).
  final String name;

  /// English meaning (e.g. `The Opening`).
  final String english;

  /// Arabic name (e.g. `الفاتحة`).
  final String arabic;

  /// `Makkah` or `Madinah`.
  final String place;

  /// Number of ayahs in the surah.
  final int ayahCount;

  /// First mushaf page of the surah.
  final int startPage;

  /// Last mushaf page of the surah.
  final int endPage;

  /// The original raw record, kept for the `surah` data getter.
  final Map<String, dynamic> raw;

  /// Creates an [AtlasSurah].
  const AtlasSurah({
    required this.number,
    required this.name,
    required this.english,
    required this.place,
    required this.arabic,
    required this.ayahCount,
    required this.startPage,
    required this.endPage,
    required this.raw,
  });

  /// Builds an [AtlasSurah] from its atlas JSON record.
  factory AtlasSurah.fromJson(Map<String, dynamic> json) => AtlasSurah(
        number: (json['id'] as num).toInt(),
        name: json['name']?.toString() ?? '',
        english: json['english']?.toString() ?? '',
        place: json['place']?.toString() ?? '',
        arabic: json['arabic']?.toString() ?? '',
        ayahCount: (json['aya'] as num).toInt(),
        startPage: (json['start_page'] as num).toInt(),
        endPage: (json['end_page'] as num).toInt(),
        raw: json,
      );
}

/// One surah section of a page: ayahs [start]..[end] of [surah] appear on
/// the page.
class PageSection {
  /// The surah number.
  final int surah;

  /// First ayah of the section.
  final int start;

  /// Last ayah of the section.
  final int end;

  /// Creates a [PageSection].
  const PageSection({
    required this.surah,
    required this.start,
    required this.end,
  });

  /// Builds a [PageSection] from its atlas JSON record.
  factory PageSection.fromJson(Map<String, dynamic> json) => PageSection(
        surah: (json['surah'] as num).toInt(),
        start: (json['start'] as num).toInt(),
        end: (json['end'] as num).toInt(),
      );
}

/// A juz boundary: which ayah ranges of which surahs belong to the juz.
class JuzBoundary {
  /// The 1-based juz number (1-30).
  final int id;

  /// The surahs the juz touches.
  final List<int> surahs;

  /// `[firstAyah, lastAyah]` per surah number.
  final Map<int, List<int>> verses;

  /// Creates a [JuzBoundary].
  const JuzBoundary({
    required this.id,
    required this.surahs,
    required this.verses,
  });

  /// Builds a [JuzBoundary] from its atlas JSON record.
  factory JuzBoundary.fromJson(Map<String, dynamic> json) => JuzBoundary(
        id: (json['id'] as num).toInt(),
        surahs: [for (final s in json['surahs'] as List) (s as num).toInt()],
        verses: {
          for (final v in (json['verses'] as Map<String, dynamic>).entries)
            int.parse(v.key): [
              for (final n in v.value as List) (n as num).toInt()
            ],
        },
      );
}

/// A quarter (Rub el Hizb) boundary: the ayah where the quarter starts.
class QuarterBoundary {
  /// The surah number.
  final int surah;

  /// The ayah number within the surah.
  final int ayah;

  /// Creates a [QuarterBoundary].
  const QuarterBoundary({required this.surah, required this.ayah});

  /// Builds a [QuarterBoundary] from its atlas JSON record.
  factory QuarterBoundary.fromJson(Map<String, dynamic> json) =>
      QuarterBoundary(
        surah: (json['surah'] as num).toInt(),
        ayah: (json['ayah'] as num).toInt(),
      );
}

/// The whole-mushaf index, decoded from `assets/data/atlas.json.gz`.
///
/// Lookups are indexed: [pageOf] answers in O(1) from a precomputed map, not
/// by walking 604 pages.
class MushafAtlas {
  /// Total pages of the standard Madani mushaf.
  static const int pageCount = 604;

  /// Total surahs.
  static const int surahCount = 114;

  /// All 114 surahs, in order.
  final List<AtlasSurah> surahs;

  /// The surah sections of every page (index 0 = page 1).
  final List<List<PageSection>> pageSections;

  /// The 30 juz boundaries.
  final List<JuzBoundary> juzs;

  /// The 240 quarter boundaries, in mushaf order.
  final List<QuarterBoundary> quarters;

  /// The raw page-section records, kept for the `pageData` data getter.
  final List<dynamic> rawPageData;

  /// The raw juz records with normalized int keys, for the `juz` getter.
  final List<Map<String, dynamic>> rawJuzs;

  /// The raw quarter records, for the `quarters` getter.
  final List<Map<String, int>> rawQuarters;

  late final Map<int, int> _ayahPage = _buildAyahPageIndex();
  late final Map<String, int> _byName = _buildNameIndex();

  /// Creates a [MushafAtlas].
  MushafAtlas({
    required this.surahs,
    required this.pageSections,
    required this.juzs,
    required this.quarters,
    required this.rawPageData,
    required this.rawJuzs,
    required this.rawQuarters,
  });

  /// Decodes the atlas from its JSON payload.
  factory MushafAtlas.fromJson(Map<String, dynamic> json) {
    final rawPages = json['pages'] as List<dynamic>;
    final rawJuzList = json['juzs'] as List<dynamic>;
    final rawQuarterList = json['quarters'] as List<dynamic>;
    return MushafAtlas(
      surahs: [
        for (final s in json['surahs'] as List)
          AtlasSurah.fromJson(s as Map<String, dynamic>),
      ],
      pageSections: [
        for (final page in rawPages)
          [
            for (final section in page as List)
              PageSection.fromJson(section as Map<String, dynamic>),
          ],
      ],
      juzs: [
        for (final j in rawJuzList)
          JuzBoundary.fromJson(j as Map<String, dynamic>),
      ],
      quarters: [
        for (final q in rawQuarterList)
          QuarterBoundary.fromJson(q as Map<String, dynamic>),
      ],
      rawPageData: rawPages,
      rawJuzs: [
        for (final j in rawJuzList)
          {
            'id': (j as Map<String, dynamic>)['id'],
            'surahs': j['surahs'],
            'verses': <int, List<int>>{
              for (final v in (j['verses'] as Map<String, dynamic>).entries)
                int.parse(v.key): [
                  for (final n in v.value as List) (n as num).toInt(),
                ],
            },
          },
      ],
      rawQuarters: [
        for (final q in rawQuarterList)
          {
            'surah': ((q as Map<String, dynamic>)['surah'] as num).toInt(),
            'ayah': (q['ayah'] as num).toInt(),
          },
      ],
    );
  }

  Map<int, int> _buildAyahPageIndex() {
    final index = <int, int>{};
    for (var p = 0; p < pageSections.length; p++) {
      for (final section in pageSections[p]) {
        for (var a = section.start; a <= section.end; a++) {
          index[(section.surah << 16) | a] = p + 1;
        }
      }
    }
    return index;
  }

  Map<String, int> _buildNameIndex() {
    final index = <String, int>{};
    for (final surah in surahs) {
      index[surah.name.toLowerCase()] = surah.number;
      index[surah.english.toLowerCase()] = surah.number;
      index[surah.arabic] = surah.number;
    }
    return index;
  }

  /// The surah record for [surahNumber] (1-114).
  AtlasSurah surah(int surahNumber) {
    RangeError.checkValueInInterval(surahNumber, 1, surahCount, 'surahNumber');
    return surahs[surahNumber - 1];
  }

  /// The 1-based mushaf page holding (`surahNumber`, `ayahNumber`).
  ///
  /// Throws [ArgumentError] when the ayah is not part of the mushaf.
  int pageOf(int surahNumber, int ayahNumber) {
    final page = _ayahPage[(surahNumber << 16) | ayahNumber];
    if (page == null) {
      throw ArgumentError('Invalid verse: $surahNumber:$ayahNumber');
    }
    return page;
  }

  /// The `(startPage, endPage)` of [surahNumber].
  (int, int) pageRangeOfSurah(int surahNumber) {
    final s = surah(surahNumber);
    return (s.startPage, s.endPage);
  }

  /// Resolves a surah by its Arabic, transliterated or English name
  /// (case-insensitive for the Latin forms). Returns `null` when no surah
  /// matches [name].
  int? surahByName(String name) {
    final query = name.trim();
    if (query.isEmpty) return null;
    return _byName[query] ?? _byName[query.toLowerCase()];
  }

  /// The juz number (1-30) containing (`surahNumber`, `ayahNumber`), or -1
  /// when it cannot be mapped.
  int juzOf(int surahNumber, int ayahNumber) {
    for (final juz in juzs) {
      final range = juz.verses[surahNumber];
      if (range != null && ayahNumber >= range[0] && ayahNumber <= range[1]) {
        return juz.id;
      }
    }
    return -1;
  }

  /// The quarter (Rub el Hizb) number (1-240) that is active at
  /// (`surahNumber`, `ayahNumber`).
  int quarterOf(int surahNumber, int ayahNumber) {
    var current = 1;
    for (var i = 0; i < quarters.length; i++) {
      final q = quarters[i];
      if (surahNumber > q.surah ||
          (surahNumber == q.surah && ayahNumber >= q.ayah)) {
        current = i + 1;
      } else {
        break;
      }
    }
    return current;
  }

  /// The index (0-based) of the quarter that starts exactly on [pageNumber],
  /// or -1 when no quarter starts there.
  int quarterStartingOnPage(int pageNumber) {
    for (var i = 0; i < quarters.length; i++) {
      final q = quarters[i];
      final page = _ayahPage[(q.surah << 16) | q.ayah];
      if (page == pageNumber) return i;
    }
    return -1;
  }

  /// The index (0-based) of the quarter active at the top of [pageNumber].
  int quarterActiveOnPage(int pageNumber) {
    var current = 0;
    for (var i = 0; i < quarters.length; i++) {
      final q = quarters[i];
      final page = _ayahPage[(q.surah << 16) | q.ayah];
      if (page != null && pageNumber >= page) {
        current = i;
      } else {
        break;
      }
    }
    return current;
  }
}
