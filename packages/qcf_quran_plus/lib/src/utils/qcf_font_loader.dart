import 'dart:async';

import '../services/page_ink_store.dart';

/// How downloaded page data is stored. Kept from `qcf_quran_plus`, where it
/// controlled the extracted font files.
enum FontStorageMode {
  /// Page files are written to the app support directory once and reused on
  /// every later launch.
  permanentDisk,

  /// Nothing is written to disk by the loader.
  memoryOnly,
}

/// Compatibility adapter for `QcfFontLoader` of `qcf_quran_plus`.
///
/// `qcf_quran_plus` does not use fonts to draw the mushaf. Like Quran Engine
/// it draws each page from vector outlines, so there are no per-page fonts to
/// register. This class keeps the whole `qcf_quran_plus` surface so existing
/// code compiles and behaves sensibly:
///
/// | `qcf_quran_plus` meaning | here |
/// |---|---|
/// | register the font of a page | load (and cache) the page's vector file |
/// | `isFontLoaded(page)` | the page is decoded in memory |
/// | `preloadPages` | warm the pages around the current one |
/// | `setupFontsAtStartup` | warm the bundled first pages; the rest load on demand |
/// | `clearCache` | delete downloaded page files |
/// | family name getters | return the same names; no such fonts exist |
abstract final class QcfFontLoader {
  /// Total pages in the standard mushaf.
  static const int totalPages = 604;

  static int _generation = 0;
  static FontStorageMode _mode = FontStorageMode.permanentDisk;

  /// The storage mode last passed to [setupFontsAtStartup].
  static FontStorageMode get storageMode => _mode;

  // -------------------------------------------------------------------------
  // Family naming (names only; the mushaf is not drawn with these fonts)
  // -------------------------------------------------------------------------

  /// The base family name for [pageNumber] (page 7 →
  /// `QCF4007_COLOR-Regular`).
  static String getBaseFontFamily(int pageNumber) =>
      'QCF4${pageNumber.toString().padLeft(3, '0')}_COLOR-Regular';

  /// Tajweed light variant (identical to the base family).
  static String getTajweedLightFamily(int pageNumber) =>
      getBaseFontFamily(pageNumber);

  /// Tajweed dark variant.
  static String getTajweedDarkFamily(int pageNumber) =>
      '${getBaseFontFamily(pageNumber)}-d';

  /// No-tajweed light variant.
  static String getNoTajweedLightFamily(int pageNumber) =>
      '${getBaseFontFamily(pageNumber)}-n';

  /// No-tajweed dark variant.
  static String getNoTajweedDarkFamily(int pageNumber) =>
      '${getBaseFontFamily(pageNumber)}-nd';

  /// Uniform red variant.
  static String getRedFamily(int pageNumber) =>
      '${getBaseFontFamily(pageNumber)}-nr';

  // -------------------------------------------------------------------------
  // Startup and loading
  // -------------------------------------------------------------------------

  /// Warms the first pages and reports [onProgress] as `0.0..1.0`.
  ///
  /// In `qcf_quran_plus` this registered all 604 fonts. Here pages load on
  /// demand, so this only decodes the bundled pages 1 and 2 and returns;
  /// call [preloadPages] to warm others.
  static Future<void> setupFontsAtStartup({
    required void Function(double progress) onProgress,
    FontStorageMode mode = FontStorageMode.permanentDisk,
  }) async {
    _mode = mode;
    await ensureFontLoaded(1);
    onProgress(0.5);
    await ensureFontLoaded(2);
    onProgress(1.0);
  }

  /// Loads the vector page of [pageNumber] (1-604) if not already loaded.
  static Future<void> ensureFontLoaded(int pageNumber) {
    if (pageNumber < 1 || pageNumber > totalPages) {
      return Future.error(RangeError('Invalid Quran page: $pageNumber'));
    }
    return PageInkStore.instance.load(pageNumber).then((_) {});
  }

  /// Whether [pageNumber] is already decoded in this session.
  static bool isFontLoaded(int pageNumber) =>
      PageInkStore.instance.isLoaded(pageNumber);

  /// Warms [currentPage] and its neighbours within [radius], alternating
  /// forward and backward. A newer call cancels older work.
  static Future<void> preloadPages(int currentPage, {int radius = 5}) async {
    currentPage = currentPage.clamp(1, totalPages);
    final myGeneration = ++_generation;

    await ensureFontLoaded(currentPage);
    if (myGeneration != _generation) return;

    final neighbors = <int>[
      for (var i = 1; i <= radius; i++) ...[
        if (currentPage + i <= totalPages) currentPage + i,
        if (currentPage - i >= 1) currentPage - i,
      ],
    ];

    for (final page in neighbors) {
      if (myGeneration != _generation) return;
      if (PageInkStore.instance.isLoaded(page)) continue;
      await Future<void>.delayed(Duration.zero);
      if (myGeneration != _generation) return;
      try {
        await ensureFontLoaded(page);
      } catch (_) {
        // Best effort: a page that failed is fetched again on demand.
      }
    }
  }

  /// Deletes the downloaded page files and forgets every loaded page.
  static Future<void> clearCache() async {
    _generation++;
    await PageInkStore.instance.clearCache();
  }
}
