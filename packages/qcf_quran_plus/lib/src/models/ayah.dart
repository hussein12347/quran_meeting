/// A model for a single ayah (verse) of the Holy Quran, with all the text
/// variants needed for rendering and search.
library;

/// Western digits and their Eastern Arabic-Indic counterparts.
const List<String> westernDigits = [
  '0',
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
];
const List<String> easternDigits = [
  '٠',
  '١',
  '٢',
  '٣',
  '٤',
  '٥',
  '٦',
  '٧',
  '٨',
  '٩',
];

/// Small string helpers used across the package.
extension StringExtensions on String {
  /// Inserts [text] into the string at [index] (the `qcf_quran_plus` name).
  String insert(String text, int index) =>
      substring(0, index) + text + substring(index);

  /// Converts every Western digit to an Eastern Arabic-Indic digit (the
  /// `qcf_quran_plus` name).
  String toArabic() => toArabicDigits();

  /// Inserts [text] at [index].
  String insertAt(String text, int index) =>
      substring(0, index) + text + substring(index);

  /// Converts every Western digit in the string to an Eastern Arabic-Indic
  /// digit.
  String toArabicDigits() {
    var out = this;
    for (var i = 0; i < westernDigits.length; i++) {
      out = out.replaceAll(westernDigits[i], easternDigits[i]);
    }
    return out;
  }
}

/// A single ayah with its location, text variants and rendering hints.
class Ayah {
  /// Unique id within the whole dataset (1-6236).
  final int id;

  /// The Juz number (1-30).
  final int jozz;

  /// The surah number (1-114).
  final int surahNumber;

  /// The mushaf page number (1-604).
  final int page;

  /// First line of the ayah on its page.
  final int lineStart;

  /// Last line of the ayah on its page.
  final int lineEnd;

  /// The ayah number within its surah.
  final int ayahNumber;

  /// The quarter (Rub el Hizb) number, or -1 when unresolved.
  final int quarter;

  /// The Hizb number, or -1 when unresolved.
  final int hizb;

  /// Transliterated surah name.
  final String surahNameEn;

  /// Arabic surah name.
  final String surahNameAr;

  /// Plain (Emlaey) spelling of the ayah.
  final String ayahText;

  /// The standard display text of the ayah.
  String ayah;

  /// The Uthmani script text of the ayah.
  String othmanicAyah;

  /// The QCF glyph data used for page rendering.
  String qcfData;

  /// Whether the ayah carries a prostration mark (Sajda Tilawah).
  final bool sajda;

  /// Whether the ayah should be centered on its line.
  bool centered;

  /// Whether the user bookmarked this ayah.
  bool isFavorite;

  /// Creates an [Ayah].
  Ayah({
    required this.id,
    required this.jozz,
    required this.surahNumber,
    required this.page,
    required this.lineStart,
    required this.lineEnd,
    required this.ayahNumber,
    required this.surahNameEn,
    required this.surahNameAr,
    required this.ayah,
    required this.othmanicAyah,
    required this.qcfData,
    required this.ayahText,
    this.quarter = -1,
    this.hizb = -1,
    this.sajda = false,
    this.centered = false,
    this.isFavorite = false,
  });

  /// Serializes this ayah back to a JSON-compatible map.
  Map<String, dynamic> toJson() => {
        'id': id,
        'jozz': jozz,
        'sora': surahNumber,
        'page': page,
        'line_start': lineStart,
        'line_end': lineEnd,
        'aya_no': ayahNumber,
        'sora_name_en': surahNameEn,
        'sora_name_ar': surahNameAr,
        'aya_text': ayah,
        'aya_text_othmanic': othmanicAyah,
        'qcfData': qcfData,
        'aya_text_emlaey': ayahText,
        'centered': centered,
      };

  /// Builds an [Ayah] from a dataset JSON map.
  ///
  /// Text fields get a guaranteed trailing space so concatenating line
  /// segments never glues glyphs together: a text that ends with a newline
  /// gets the space inserted before it, otherwise it is appended.
  factory Ayah.fromJson(Map<String, dynamic> json) {
    String pad(String? input) {
      var text = input ?? '';
      if (text.isEmpty) return text;
      if (text.endsWith('\n')) {
        return text.insertAt(' ', text.length - 1);
      }
      return '$text ';
    }

    int asInt(dynamic value) => (value as num).toInt();

    return Ayah(
      id: asInt(json['id']),
      jozz: asInt(json['jozz']),
      surahNumber: asInt(json['sora'] ?? 0),
      page: asInt(json['page']),
      lineStart: asInt(json['line_start']),
      lineEnd: asInt(json['line_end']),
      ayahNumber: asInt(json['aya_no']),
      surahNameEn: json['sora_name_en']?.toString() ?? '',
      surahNameAr: json['sora_name_ar']?.toString() ?? '',
      ayah: pad(json['aya_text']?.toString()),
      ayahText: json['aya_text_emlaey']?.toString() ?? '',
      othmanicAyah: pad(json['aya_text_othmanic']?.toString()),
      qcfData: pad(json['qcfData']?.toString()),
      sajda: (json['aya_text']?.toString() ?? '').contains('۩'),
      centered: json['centered'] == true,
    );
  }

  /// A copy of [ayah] with its text fields replaced, used when splitting an
  /// ayah across multiple page lines.
  factory Ayah.segment({
    required Ayah ayah,
    required String text,
    required String othmanicText,
    required String qcfSegment,
    required String plainText,
    bool centered = false,
  }) =>
      Ayah(
        id: ayah.id,
        jozz: ayah.jozz,
        surahNumber: ayah.surahNumber,
        page: ayah.page,
        lineStart: ayah.lineStart,
        lineEnd: ayah.lineEnd,
        ayahNumber: ayah.ayahNumber,
        quarter: ayah.quarter,
        hizb: ayah.hizb,
        surahNameEn: ayah.surahNameEn,
        surahNameAr: ayah.surahNameAr,
        isFavorite: ayah.isFavorite,
        sajda: ayah.sajda,
        ayah: text,
        othmanicAyah: othmanicText,
        qcfData: qcfSegment,
        ayahText: plainText,
        centered: centered,
      );
}
