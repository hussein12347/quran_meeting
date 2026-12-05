import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/quran_store.dart';
import '../engine/tajweed_ink.dart';
import '../engine/atlas.dart';
import '../engine/page_model.dart';
import '../models/ayah.dart';

/// Reads the bytes of a bundled data asset.
typedef DataAssetReader = Future<Uint8List> Function(String path);

/// The singleton repository that loads the mushaf atlas and verse records,
/// and loads and caches page tables on demand.
///
/// The design follows the architecture of
/// [Quran Engine](https://github.com/quran-ws/quran-engine):
///
/// * The whole-mushaf index ships as one small **atlas**
///   (`assets/data/atlas.json.gz`) and is loaded once at startup; it answers
///   every cross-page lookup (ayah → page, surah page ranges, juz and
///   quarter boundaries, surah by name) without scanning the verse dataset.
/// * Every mushaf page ships as its own small **page file**
///   (`assets/data/pages/pNNN.json.gz`) and is loaded on demand, the way the
///   engine loads `NNN.qvp` when the app shows a page. Loading builds the
///   page's tables (lines, per-word tables for taps and highlights) once and
///   holds them in an LRU cache; the pages around the visible one are warmed
///   ahead.
/// * The verse-by-verse text records ship as `assets/data/verses.json.gz`
///   (the counterpart of the engine's words sidecar), powering the surah
///   reader, the raw `quran` data list and search.
///
/// All units are small gzipped JSON, decoded directly with no isolate and
/// no intermediate archives.
///
/// Usage:
/// ```dart
/// await QuranRepository.instance.ensureLoaded();
/// final page = await QuranRepository.instance.pageAt(42);
/// ```
class QuranRepository {
  QuranRepository._();

  /// The shared instance.
  static final QuranRepository instance = QuranRepository._();

  /// The bundled atlas asset (the whole-mushaf index).
  static const String atlasAsset = 'assets/data/atlas.json.gz';

  /// The bundled verse records asset.
  /// The precomputed tajweed spans of every ayah.
  static const String tajweedAsset = 'assets/data/tajweed.json.gz';

  static const String versesAsset = 'assets/data/verses.json.gz';

  /// The path of one page file inside the bundle.
  static String pageAsset(int pageNumber) =>
      'assets/data/pages/p${pageNumber.toString().padLeft(3, '0')}.json.gz';

  /// Emits `true` once the repository is ready to use.
  final ValueNotifier<bool> readiness = ValueNotifier<bool>(false);

  /// Maximum number of page tables kept in memory at once.
  static const int maxCachedPages = 24;

  /// How many pages on each side of a loaded page are warmed ahead.
  static const int preloadRadius = 2;

  MushafAtlas? _atlas;
  List<dynamic>? _verses;
  Map<int, Ayah>? _verseIndex;
  Future<void>? _loadingFuture;

  /// The page table cache, LRU-ordered (most recently used last).
  final Map<int, QuranPageData> _pageCache = {};
  final Map<int, Future<QuranPageData>> _pageLoads = {};

  /// Injectable asset reader (tests read from disk instead of rootBundle).
  @visibleForTesting
  DataAssetReader? debugAssetReader;

  /// Whether the atlas and verse records are loaded.
  bool get isReady => _atlas != null && _verseIndex != null;

  /// The mushaf atlas. Only valid when [isReady].
  MushafAtlas get atlas => _atlas!;

  /// The raw verse records. Only valid when [isReady].
  List<dynamic> get verses => _verses!;

  /// How many pages currently hold in-memory tables.
  int get cachedPageCount => _pageCache.length;

  /// Ensures the atlas and verse records are loaded.
  ///
  /// Concurrent callers share the same load. [quranPagesCount] is accepted
  /// for compatibility and must be 604, the standard mushaf.
  Future<void> ensureLoaded([int quranPagesCount = 604]) {
    if (quranPagesCount != MushafAtlas.pageCount) {
      return Future.error(
        ArgumentError.value(quranPagesCount, 'quranPagesCount', 'must be 604'),
      );
    }
    if (isReady) return Future.value();
    return _loadingFuture ??= _load();
  }

  Future<void> _load() async {
    // Both files load at the same time.
    final loaded = await Future.wait<dynamic>([
      _readJsonAsset(atlasAsset),
      _readJsonAsset(versesAsset),
    ]);
    final atlasJson = loaded[0];
    final versesJson = loaded[1];

    _atlas = MushafAtlas.fromJson(atlasJson as Map<String, dynamic>);
    _verses = versesJson as List<dynamic>;

    final index = <int, Ayah>{};
    for (final entry in _verses!) {
      final ayah = Ayah.fromJson(entry as Map<String, dynamic>);
      index[(ayah.surahNumber << 16) | ayah.ayahNumber] = ayah;
    }
    _verseIndex = index;

    QuranStore.instance.populate(
      quran: _verses!,
      pageData: _atlas!.rawPageData,
      suwar: [for (final s in _atlas!.surahs) s.raw],
      juzs: _atlas!.rawJuzs,
      quarters: _atlas!.rawQuarters,
    );

    readiness.value = true;
  }

  /// The base [Ayah] record of (`surah`, `ayah`).
  Ayah verseAt(int surah, int ayah) {
    final verse = _verseIndex?[(surah << 16) | ayah];
    if (verse == null) {
      throw ArgumentError('No verse found for $surah:$ayah');
    }
    return verse;
  }

  /// The cached tables of [pageNumber], or `null` when not loaded yet.
  QuranPageData? peekPage(int pageNumber) {
    final cached = _pageCache.remove(pageNumber);
    if (cached == null) return null;
    // Re-insert at the end to mark the page as most recently used.
    _pageCache[pageNumber] = cached;
    return cached;
  }

  /// Loads the tables of [pageNumber] (or returns them from the cache) and
  /// warms the neighbouring pages.
  ///
  /// Concurrent callers for the same page share one load.
  Future<QuranPageData> pageAt(int pageNumber) {
    RangeError.checkValueInInterval(
      pageNumber,
      1,
      MushafAtlas.pageCount,
      'pageNumber',
    );
    if (!isReady) {
      return Future.error(
        StateError(
          'qcf_quran_plus is not initialized yet. Call `await QcfQuranPlus.init()` '
          'before loading pages.',
        ),
      );
    }

    final cached = peekPage(pageNumber);
    if (cached != null) {
      _preloadAround(pageNumber);
      return Future.value(cached);
    }

    final existing = _pageLoads[pageNumber];
    if (existing != null) return existing;

    final task = _loadPage(pageNumber);
    _pageLoads[pageNumber] = task;
    unawaited(
      task.then((_) {}, onError: (_) {}).whenComplete(() {
        _pageLoads.remove(pageNumber);
      }),
    );
    // Only user-driven loads warm the neighbourhood; the warm-up itself
    // must not cascade through the whole mushaf.
    unawaited(task.then((_) => _preloadAround(pageNumber)));
    return task;
  }

  /// Warms the pages within [radius] of [pageNumber]. Failures are ignored;
  /// warming is best effort.
  Future<void> preloadAround(
    int pageNumber, {
    int radius = preloadRadius,
  }) async {
    _preloadAround(pageNumber, radius: radius);
  }

  Future<QuranPageData> _loadPage(int pageNumber) async {
    final json = await _readJsonAsset(pageAsset(pageNumber));
    final data = buildQuranPageData(
      pageNumber: pageNumber,
      layout: json as Map<String, dynamic>,
      verseLookup: verseAt,
      glyphLookup: _glyphAt,
    );

    _pageCache[pageNumber] = data;
    while (_pageCache.length > maxCachedPages) {
      _pageCache.remove(_pageCache.keys.first);
    }

    return data;
  }

  String _glyphAt(int surah, int ayah) {
    final qcf = verseAt(surah, ayah).qcfData.trimRight();
    if (qcf.isEmpty) {
      throw ArgumentError('No QCF glyph for $surah:$ayah');
    }
    return qcf.substring(qcf.length - 1);
  }

  void _preloadAround(int pageNumber, {int radius = preloadRadius}) {
    for (var i = 1; i <= radius; i++) {
      for (final neighbor in [pageNumber + i, pageNumber - i]) {
        if (neighbor < 1 || neighbor > MushafAtlas.pageCount) continue;
        if (_pageCache.containsKey(neighbor) ||
            _pageLoads.containsKey(neighbor)) {
          continue;
        }
        // Warm-up loads run through _loadPage directly so they do not
        // trigger further rounds of preloading.
        final task = _loadPage(neighbor);
        _pageLoads[neighbor] = task;
        // Best effort: a failed warm-up is retried on demand.
        unawaited(
          task.then((_) {}, onError: (_) {}).whenComplete(() {
            _pageLoads.remove(neighbor);
          }),
        );
      }
    }
  }

  Future<void>? _tajweedLoad;

  /// Loads the precomputed tajweed spans, once. The reader calls this the
  /// first time tajweed colours are shown, so a reader that never turns
  /// tajweed on never pays for the file. Until it has loaded, the live
  /// annotator is used. The file is parsed on a background isolate.
  Future<void> ensureTajweedLoaded() {
    return _tajweedLoad ??= () async {
      try {
        final reader = debugAssetReader ?? _readBundledAsset;
        final bytes = await reader(tajweedAsset);
        final parsed =
            kIsWeb ? _parseTajweed(bytes) : await compute(_parseTajweed, bytes);
        TajweedInk.installPrecomputed(parsed.rules, parsed.spans);
      } catch (_) {
        // Optional: without the file the annotator runs.
      }
    }();
  }

  Future<dynamic> _readJsonAsset(String path) async {
    final reader = debugAssetReader ?? _readBundledAsset;
    final bytes = await reader(path);
    final plain = const GZipDecoder().decodeBytes(bytes);
    return jsonDecode(utf8.decode(plain));
  }

  static Future<Uint8List> _readBundledAsset(String path) async {
    // A package's assets are addressed with the `packages/<name>/` prefix
    // when the package is used from an app; the plain key works inside the
    // package's own tests.
    ByteData data;
    try {
      data = await rootBundle.load('packages/qcf_quran_plus/$path');
    } catch (_) {
      data = await rootBundle.load(path);
    }
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  /// Resets all state, including the page cache. Intended for tests.
  @visibleForTesting
  void debugReset() {
    _atlas = null;
    _verses = null;
    _verseIndex = null;
    _loadingFuture = null;
    _pageCache.clear();
    _pageLoads.clear();
    readiness.value = false;
  }
}

({List<String> rules, Map<String, List<int>> spans}) _parseTajweed(
  Uint8List bytes,
) {
  final json = jsonDecode(utf8.decode(const GZipDecoder().decodeBytes(bytes)))
      as Map<String, dynamic>;
  final a = json['a'] as Map<String, dynamic>;
  return (
    rules: (json['rules'] as List).cast<String>(),
    spans: {
      for (final e in a.entries)
        e.key: [for (final n in e.value as List) (n as num).toInt()],
    },
  );
}
