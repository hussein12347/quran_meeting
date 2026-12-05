import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../engine/qvl_layer.dart';
import '../engine/qvp_page.dart';
import '../engine/tajweed_ink.dart';
import '../engine/qvp_paint.dart';

/// Reads the raw bytes of page [pageNumber] from a custom source.
typedef PageBytesReader = Future<Uint8List> Function(int pageNumber);

/// Loads, verifies and caches the vector page files (`NNN.qvp`).
///
/// This is the counterpart of how Quran Engine apps get their page data: the
/// engine ships code only, the page files are a published data release, and a
/// reader fetches the pages near its position and keeps them. A page is looked
/// up in this order:
///
/// 1. the in-memory LRU cache ([maxCachedPages] decoded pages);
/// 2. a page file bundled as an app asset (`assets/pages/NNN.qvp`, filled by
///    `dart run qcf_quran_plus:fetch_pages` in your app copies all 604 into
///    the app's own `assets/pages/`, which is looked up too);
/// 3. the on-disk cache, written the first time a page is downloaded;
/// 4. the data release on the CDN ([baseUrl]), which is then cached on disk.
///
/// Every file is checked on decode (magic, version, table bounds and the page
/// number), so a damaged or wrong file is rejected, deleted from the disk
/// cache and fetched again.
class PageInkStore {
  PageInkStore._();

  /// The shared instance.
  static final PageInkStore instance = PageInkStore._();

  /// The data release the package is built against.
  static const String dataVersion = 'v0.7.0';

  /// Where page files are downloaded from. Change it to point at your own
  /// mirror of the release folder.
  String baseUrl = 'https://cdn.quran.ws/qvp/$dataVersion/';

  /// How many decoded pages stay in memory.
  static const int maxCachedPages = 32;

  final Map<int, InkPage> _cache = {};
  final Map<int, Future<InkPage>> _loads = {};
  final Set<int> _known = {};
  Directory? _dir;

  /// Replaces every source (tests and custom delivery).
  @visibleForTesting
  PageBytesReader? debugBytesReader;

  /// Replaces the source of letter layers (`NNN.qvl`) in tests. When
  /// [debugBytesReader] is set and this is not, no layer is loaded.
  @visibleForTesting
  PageBytesReader? debugLayerBytesReader;

  final Set<int> _layerTried = {};

  /// Whether page loading may use the network.
  bool allowNetwork = true;

  /// The path of one bundled page file.
  static String bundledAsset(int pageNumber) =>
      'assets/pages/${pageNumber.toString().padLeft(3, '0')}.qvp';

  /// The path of one bundled surah-name file.
  static String surahNameAsset(int surahNumber) =>
      'assets/surah_names/${surahNumber.toString().padLeft(3, '0')}.qvp';

  /// The decoded page when it is already in memory, else `null`.
  InkPage? peek(int pageNumber) {
    final cached = _cache.remove(pageNumber);
    if (cached == null) return null;
    _cache[pageNumber] = cached;
    if (TajweedInk.prewarmEnabled && !_layerTried.contains(pageNumber)) {
      unawaited(ensureLayer(pageNumber));
    }
    return cached;
  }

  /// Whether [pageNumber] has been loaded at least once in this session.
  bool isLoaded(int pageNumber) => _known.contains(pageNumber);

  /// Loads [pageNumber] (1-604).
  Future<InkPage> load(int pageNumber) {
    RangeError.checkValueInInterval(pageNumber, 1, 604, 'pageNumber');
    final cached = peek(pageNumber);
    if (cached != null) return Future.value(cached);
    return _loads[pageNumber] ??= _load(pageNumber).whenComplete(() {
      _loads.remove(pageNumber);
    });
  }

  /// Loads the pages from [first] to [last] in the background. Failures are
  /// ignored; a page that failed is fetched again when it is asked for.
  Future<void> prefetch(int first, int last) async {
    for (var p = first.clamp(1, 604); p <= last.clamp(1, 604); p++) {
      try {
        await load(p);
      } catch (_) {}
    }
  }

  int? _lastWarm;
  final List<int> _warmQueue = [];
  int _warmRunning = 0;

  /// How many background page loads run at once.
  static const int warmConcurrency = 2;

  /// Warms [pageNumber] and the pages around it so a swipe lands on a page
  /// that is already decoded in memory.
  ///
  /// The reading direction is taken from the previous call: pages ahead of
  /// the reader get [ahead] steps, pages behind get [behind]. The current
  /// page goes first, then the nearest ahead, then one behind, and so on.
  /// Each call replaces the queue of the previous one, so jumping to another
  /// part of the mushaf drops the loads that are no longer wanted. A load
  /// already in flight is left to finish.
  void warmAround(
    int pageNumber, {
    int ahead = 5,
    int behind = 2,
    int? radius,
  }) {
    if (radius != null) {
      ahead = radius;
      behind = radius;
    }
    final last = _lastWarm;
    _lastWarm = pageNumber;
    final dir = (last != null && pageNumber < last) ? -1 : 1;
    _warmQueue.clear();
    final order = <int>[pageNumber];
    for (var i = 1; i <= (ahead > behind ? ahead : behind); i++) {
      if (i <= ahead) order.add(pageNumber + dir * i);
      if (i <= behind) order.add(pageNumber - dir * i);
    }
    for (final p in order) {
      if (p < 1 || p > 604 || _cache.containsKey(p)) continue;
      _warmQueue.add(p);
    }
    // The page on screen is not throttled.
    if (_warmQueue.isNotEmpty && _warmQueue.first == pageNumber) {
      load(_warmQueue.removeAt(0)).then((_) {}, onError: (Object _) {});
    }
    _pumpWarm();
  }

  void _pumpWarm() {
    while (_warmRunning < warmConcurrency && _warmQueue.isNotEmpty) {
      final p = _warmQueue.removeAt(0);
      if (_cache.containsKey(p)) continue;
      _warmRunning++;
      load(p).then((_) {}, onError: (Object _) {}).whenComplete(() {
        _warmRunning--;
        _pumpWarm();
      });
    }
  }

  Future<InkPage> _load(int pageNumber) async {
    _layerTried.remove(pageNumber);
    final read = await _readBytes(pageNumber);
    final QvpPage decoded;
    try {
      decoded = await _decodeOffThread(read.bytes);
      if (decoded.number != pageNumber) {
        throw QvpFormatException(
          'page file holds page ${decoded.number}, wanted $pageNumber',
        );
      }
    } catch (_) {
      await _deleteCached(pageNumber);
      rethrow;
    }
    // A download is cached only after it decoded: a bad file is never kept.
    if (read.toCache != null) await _writeCache(read.toCache!, read.bytes);
    final ink = InkPage(decoded);
    if (TajweedInk.prewarmEnabled) {
      await _loadLayer(pageNumber, decoded);
      unawaited(TajweedInk.prewarm(decoded));
    }
    _cache[pageNumber] = ink;
    _known.add(pageNumber);
    while (_cache.length > maxCachedPages) {
      _cache.remove(_cache.keys.first);
    }
    return ink;
  }

  /// Makes sure the letter layer of [pageNumber] is attached to its decoded
  /// page (once per session). Failures are ignored: the colouring then falls
  /// back to the estimate from the page outlines.
  Future<void> ensureLayer(int pageNumber) async {
    final ink = _cache[pageNumber];
    if (ink == null) return;
    await _loadLayer(pageNumber, ink.page);
  }

  Future<void> _loadLayer(int pageNumber, QvpPage page) async {
    if (TajweedInk.layerOf(page) != null || _layerTried.contains(pageNumber)) {
      return;
    }
    _layerTried.add(pageNumber);
    try {
      final Uint8List bytes;
      File? toCache;
      final custom = debugLayerBytesReader;
      if (custom != null) {
        bytes = await custom(pageNumber);
      } else if (debugBytesReader != null) {
        return;
      } else {
        final name = '${pageNumber.toString().padLeft(3, '0')}.qvl';
        final bundled = await _readBundled('assets/pages/$name');
        if (bundled != null) {
          bytes = bundled;
        } else {
          final dir = kIsWeb ? null : await _cacheDirectory();
          final file = dir == null
              ? null
              : File(
                  '${dir.path}/${pageNumber.toString().padLeft(3, '0')}-$dataVersion.qvl',
                );
          if (file != null && await file.exists()) {
            bytes = await file.readAsBytes();
          } else if (!allowNetwork) {
            return;
          } else {
            bytes = await _download(pageNumber, ext: 'qvl');
            toCache = file;
          }
        }
      }
      final layer = QvlLayer.decode(bytes, page);
      if (toCache != null) await _writeCache(toCache, bytes);
      TajweedInk.attachLayer(page, layer);
    } catch (_) {
      // Keep the estimate.
    }
  }

  /// Decodes a page file on a background isolate (on the web, where isolates
  /// are not available, in place).
  Future<QvpPage> _decodeOffThread(Uint8List bytes) {
    if (debugBytesReader != null) return Future.value(decodeQvpPage(bytes));
    return compute(_decodeQvp, bytes);
  }

  Future<void> _writeCache(File file, Uint8List bytes) async {
    try {
      final tmp = File('${file.path}.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    } catch (_) {}
  }

  Future<({Uint8List bytes, File? toCache})> _readBytes(int pageNumber) async {
    final custom = debugBytesReader;
    if (custom != null) return (bytes: await custom(pageNumber), toCache: null);

    final bundled = await _readBundled(bundledAsset(pageNumber));
    if (bundled != null) return (bytes: bundled, toCache: null);

    final file = kIsWeb ? null : await _cacheFile(pageNumber);
    if (file != null && await file.exists()) {
      return (bytes: await file.readAsBytes(), toCache: null);
    }

    if (!allowNetwork) {
      throw StateError(
        'Page $pageNumber is not bundled or cached and network access is '
        'disabled. Run `dart run qcf_quran_plus:fetch_pages` in your app to bundle all pages, or enable the network.',
      );
    }
    return (bytes: await _download(pageNumber), toCache: file);
  }

  // ---- download everything ------------------------------------------------

  /// Whether [downloadAll] keeps the pages on the device. On the web there is
  /// no file storage, so it only asks the browser to fetch them (its own HTTP
  /// cache decides what is kept).
  static bool get downloadAllKeepsFiles => !kIsWeb;

  bool _downloadingAll = false;
  bool _cancelDownload = false;

  /// Whether a [downloadAll] run is in progress.
  bool get isDownloadingAll => _downloadingAll;

  /// Asks the running [downloadAll] to stop after the pages in flight.
  void cancelDownloadAll() => _cancelDownload = true;

  /// How many of the 604 pages are available without the network (bundled
  /// pages count; on the web only bundled pages can be counted).
  Future<int> availableOfflineCount() async {
    var n = 0;
    for (var p = 1; p <= 604; p++) {
      if (await _isOffline(p)) n++;
    }
    return n;
  }

  Future<bool> _isOffline(int p) async {
    if (await _bundledExists(p)) return true;
    if (kIsWeb) return false;
    final f = await _cacheFile(p);
    return f != null && await f.exists();
  }

  final Map<int, bool> _bundledKnown = {};
  Future<bool> _bundledExists(int p) async {
    final known = _bundledKnown[p];
    if (known != null) return known;
    final b = await _readBundled(bundledAsset(p));
    return _bundledKnown[p] = b != null;
  }

  /// Downloads every page that is not bundled or cached yet, a few at a
  /// time, and keeps the files on disk. It does not fill the memory cache.
  ///
  /// [onProgress] gets `(done, total)` after each page, where `done` counts
  /// the pages that are available offline. Call [cancelDownloadAll] to stop;
  /// the pages already saved stay. Returns the number of pages that failed.
  Future<int> downloadAll({
    void Function(int done, int total)? onProgress,
    int concurrency = 4,
  }) async {
    if (_downloadingAll) return 0;
    _downloadingAll = true;
    _cancelDownload = false;
    var done = 0;
    var failed = 0;
    final todo = <int>[];
    try {
      for (var p = 1; p <= 604; p++) {
        if (await _isOffline(p)) {
          done++;
        } else {
          todo.add(p);
        }
      }
      onProgress?.call(done, 604);
      Future<void> worker() async {
        while (!_cancelDownload && todo.isNotEmpty) {
          final p = todo.removeAt(0);
          try {
            final bytes = await _download(p);
            await _decodeOffThread(bytes); // validate before keeping
            if (!kIsWeb) {
              final f = await _cacheFile(p);
              if (f != null) await _writeCache(f, bytes);
            }
            done++;
          } catch (_) {
            failed++;
          }
          onProgress?.call(done, 604);
        }
      }

      await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
    } finally {
      _downloadingAll = false;
    }
    return failed;
  }

  Future<Uint8List> _download(int pageNumber, {String ext = 'qvp'}) async {
    final name = '${pageNumber.toString().padLeft(3, '0')}.$ext';
    if (kIsWeb) {
      // dart:io sockets do not exist in the browser; use fetch via package:http.
      final response = await http
          .get(Uri.parse('$baseUrl$name'))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw StateError('HTTP ${response.statusCode} for $name');
      }
      return response.bodyBytes;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(Uri.parse('$baseUrl$name'));
      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException(
          'HTTP ${response.statusCode} for $name',
          uri: Uri.parse('$baseUrl$name'),
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  /// Reads a bundled asset of this package; `null` when it is not bundled.
  Future<Uint8List?> _readBundled(String path) async {
    for (final key in ['packages/qcf_quran_plus/$path', path]) {
      try {
        final data = await rootBundle.load(key);
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } catch (_) {}
    }
    return null;
  }

  /// Loads the bundled title ink of [surahNumber] (1-114).
  Future<InkPage> loadSurahName(int surahNumber) {
    RangeError.checkValueInInterval(surahNumber, 1, 114, 'surahNumber');
    final key = -surahNumber;
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);
    return _loads[key] ??= (() async {
      final custom = debugBytesReader;
      final bytes = custom != null
          ? await custom(-surahNumber)
          : await _readBundled(surahNameAsset(surahNumber));
      if (bytes == null) {
        throw StateError(
          'Missing bundled asset ${surahNameAsset(surahNumber)}',
        );
      }
      final ink = InkPage(decodeQvpPage(bytes));
      _surahNames[surahNumber] = ink;
      return ink;
    })()
        .whenComplete(() {
      _loads.remove(key);
    });
  }

  final Map<int, InkPage> _surahNames = {};

  /// The surah-name ink when already loaded, else `null`.
  InkPage? peekSurahName(int surahNumber) => _surahNames[surahNumber];

  Future<Directory?> _cacheDirectory() async {
    if (_dir != null) return _dir;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/qcf_quran_plus_pages');
      await dir.create(recursive: true);
      return _dir = dir;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _cacheFile(int pageNumber) async {
    final dir = await _cacheDirectory();
    if (dir == null) return null;
    return File(
      '${dir.path}/${pageNumber.toString().padLeft(3, '0')}-$dataVersion.qvp',
    );
  }

  Future<void> _deleteCached(int pageNumber) async {
    if (debugBytesReader != null) return;
    try {
      final file = await _cacheFile(pageNumber);
      if (file != null && await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Deletes every downloaded page file and empties the memory cache.
  Future<void> clearCache() async {
    _cache.clear();
    _known.clear();
    final dir = await _cacheDirectory();
    if (dir != null && await dir.exists()) {
      await for (final entity in dir.list()) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    }
  }

  /// Resets all state. Intended for tests.
  @visibleForTesting
  void debugReset() {
    _cache.clear();
    _loads.clear();
    _known.clear();
    _surahNames.clear();
    debugBytesReader = null;
    debugLayerBytesReader = null;
    _layerTried.clear();
    allowNetwork = true;
  }
}

QvpPage _decodeQvp(Uint8List bytes) => decodeQvpPage(bytes);
