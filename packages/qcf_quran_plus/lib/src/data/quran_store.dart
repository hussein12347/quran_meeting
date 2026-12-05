/// In-memory store for the loaded verse records and atlas lists.
///
/// The store is populated once by [QuranRepository.ensureLoaded] from the
/// two small index assets (`atlas.json.gz` and `verses.json.gz`). Until then
/// every list is empty and the metadata helpers throw a [StateError]
/// explaining how to initialize.
library;

/// Singleton holder for the loaded dataset lists.
class QuranStore {
  QuranStore._();

  /// The shared instance.
  static final QuranStore instance = QuranStore._();

  /// The full verse-by-verse dataset (6,236 JSON maps).
  List<dynamic> quran = const [];

  /// Per-page surah ranges for all 604 pages.
  List<dynamic> pageData = const [];

  /// Metadata for all 114 surahs.
  List<dynamic> suwar = const [];

  /// Juz boundaries; `verses` maps surah number to `[firstAyah, lastAyah]`.
  List<Map<String, dynamic>> juzs = const [];

  /// Quarter boundaries as `{'surah': int, 'ayah': int}` maps.
  List<Map<String, int>> quarters = const [];

  /// Whether [populate] has run.
  bool get isPopulated => quran.isNotEmpty;

  /// Fills the store with loaded data. Called once by the repository.
  void populate({
    required List<dynamic> quran,
    required List<dynamic> pageData,
    required List<dynamic> suwar,
    required List<Map<String, dynamic>> juzs,
    required List<Map<String, int>> quarters,
  }) {
    this.quran = quran;
    this.pageData = pageData;
    this.suwar = suwar;
    this.juzs = juzs;
    this.quarters = quarters;
  }

  /// Throws a helpful error when data is accessed before initialization.
  void assertReady() {
    if (!isPopulated) {
      throw StateError(
        'qcf_quran_plus is not initialized yet. Call '
        '`await QcfQuranPlus.init()` (or '
        '`await QuranRepository.instance.ensureLoaded()`) from your '
        'splash screen before reading Quran data or showing Quran widgets.',
      );
    }
  }
}
