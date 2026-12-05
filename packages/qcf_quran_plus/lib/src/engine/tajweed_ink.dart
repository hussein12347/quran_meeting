/// Tajweed colouring of the vector ink.
///
/// The rules come from the ported qcf_quran_lite annotator (letter by letter,
/// on the Uthmani text of the ayah). The page file draws letters as outlines,
/// not as characters, so this file finds which outline belongs to which
/// letter:
///
/// * Every mark (harakah, shadda, sukun, madd sign, small waw/yeh...) is its
///   own path with a mark id. Marks of one kind are matched to the marks of
///   the same kind in the word's text in reading order, which names the
///   letter that owns each one.
/// * Those owners give a horizontal position for some letters; the others are
///   placed between them. Cutting the word at the midpoints gives each letter
///   a horizontal slice.
/// * A coloured letter paints its marks and dots in the rule colour, and the
///   letter body (clipped to the slice) over the ink.
library;

import '../data/quran_store.dart';
import 'qvl_layer.dart';
import 'qvp_page.dart';
import '../tajweed/tajweed_annotator.dart';
import '../tajweed/tajweed_rule.dart';
import '../tajweed/tajweed_settings.dart';
import '../tajweed/tajweed_words.dart';

/// The rule of every letter of every word of one ayah.
class AyahTajweed {
  /// The words, as [splitAyahWords] splits them.
  final List<String> words;

  /// Per word, per letter (marks are not letters): the rule, or `null`.
  final List<List<TajweedRule?>> letterRules;

  /// Creates an [AyahTajweed].
  const AyahTajweed(this.words, this.letterRules);
}

/// A horizontal slice of a body path that is drawn in a rule colour.
class TajweedClip {
  /// Left edge in page units.
  final double x0;

  /// Right edge in page units.
  final double x1;

  /// The rule.
  final TajweedRule rule;

  /// Top edge in page units (infinite when the slice has no top limit).
  final double y0;

  /// Bottom edge in page units (infinite when the slice has no bottom limit).
  final double y1;

  /// Creates a [TajweedClip].
  const TajweedClip(
    this.x0,
    this.x1,
    this.rule, [
    this.y0 = double.negativeInfinity,
    this.y1 = double.infinity,
  ]);
}

/// One cut piece of a body path, drawn in the colour of its letter.
class TajweedPiece {
  /// The piece outline in page units.
  final QvpOutline outline;

  /// The rule of the letter it draws, or `null` for the ink colour.
  final TajweedRule? rule;

  /// Cached platform path (filled by the painter).
  Object? built;

  /// Creates a [TajweedPiece].
  TajweedPiece(this.outline, this.rule);
}

/// How one word of a page is coloured.
class WordTajweedPlan {
  /// Per path of the word (index = path - firstPath): the rule a mark or dot
  /// is drawn in, or `null`.
  final List<TajweedRule?> markRule;

  /// Per path of the word: the coloured slices of a body path, or `null`.
  final List<List<TajweedClip>?> bodyClips;

  /// Per letter: the rule, or `null`.
  final List<TajweedRule?> letterRules;

  /// Per letter: the `[left, right]` slice in page units.
  final List<(double, double)> letterSlices;

  /// Per path of the word: the letter that owns a mark or dot, or -1.
  final List<int> markOwner;

  /// Per path of the word: the cut pieces that replace the path, or `null`.
  /// Set only when the letter layer divided the word; the painter then skips
  /// the whole path and draws the pieces.
  final List<List<TajweedPiece>?>? pieces;

  /// Creates a [WordTajweedPlan].
  const WordTajweedPlan(
    this.markRule,
    this.bodyClips,
    this.letterRules,
    this.letterSlices,
    this.markOwner, [
    this.pieces,
  ]);

  /// Whether anything in the word is coloured.
  bool get isEmpty => letterRules.every((r) => r == null);
}

/// Computes and caches tajweed colouring.
abstract final class TajweedInk {
  static final Map<String, AyahTajweed?> _ayahCache = {};
  static final Expando<Map<int, WordTajweedPlan?>> _plans = Expando();
  static int _cacheRevision = -1;

  /// Supplies the text of an ayah. By default it reads the loaded verse
  /// dataset; tests can replace it.
  static String? Function(int surah, int ayah)? verseText = _storeText;

  static Map<int, String>? _texts;
  static int _textsLen = -1;

  static String? _storeText(int surah, int ayah) {
    final quran = QuranStore.instance.quran;
    if (quran.isEmpty) return null;
    if (_texts == null || _textsLen != quran.length) {
      _texts = {
        for (final e in quran)
          ((e as Map)['sora'] as num).toInt() * 1000 +
              (e['aya_no'] as num).toInt(): e['aya_text'].toString(),
      };
      _textsLen = quran.length;
    }
    return _texts![surah * 1000 + ayah];
  }

  static Map<String, List<int>>? _pre;
  static List<TajweedRule>? _preRules;

  /// Whether pages should have their colouring prepared in the background as
  /// they load (set by the page widgets while tajweed is shown).
  static bool prewarmEnabled = false;

  /// Installs the precomputed spans of `assets/data/tajweed.json.gz` (decoded
  /// JSON). With them an ayah is looked up instead of annotated.
  static void loadPrecomputed(Map<String, dynamic> json) {
    final a = json['a'] as Map<String, dynamic>;
    installPrecomputed((json['rules'] as List).cast<String>(), {
      for (final e in a.entries)
        e.key: [for (final n in e.value as List) (n as num).toInt()],
    });
  }

  /// Installs already parsed spans (rule names, and per ayah
  /// `[textLength, start, end, ruleIndex, ...]`).
  static void installPrecomputed(
    List<String> names,
    Map<String, List<int>> spans,
  ) {
    final byName = {for (final r in TajweedRule.values) r.name: r};
    _preRules = [for (final n in names) byName[n] ?? TajweedRule.values.first];
    _pre = spans;
    _ayahCache.clear();
  }

  /// Builds the colouring of every word of [page] a few words at a time, so
  /// a page that is about to be shown is already prepared.
  static Future<void> prewarm(QvpPage page) async {
    // About 2 ms of work per 16 ms, so a frame is never lengthened by it.
    final clock = Stopwatch()..start();
    for (var i = 0; i < page.words.length; i++) {
      planFor(page, i);
      if (clock.elapsedMilliseconds >= 2) {
        await Future<void>.delayed(const Duration(milliseconds: 14));
        clock
          ..reset()
          ..start();
      }
    }
  }

  static void _sync() {
    final rev = TajweedSettings.instance.revision;
    if (rev != _cacheRevision) {
      _cacheRevision = rev;
      _ayahCache.clear();
    }
  }

  static bool _isMark(int c) =>
      (c >= 0x064B && c <= 0x065F) ||
      c == 0x0670 ||
      (c >= 0x06D6 && c <= 0x06ED) ||
      c == 0x0640;

  /// The letter rules of an ayah, analysed in connected context.
  static AyahTajweed? ayah(int surah, int ayah) {
    _sync();
    final key = '$surah:$ayah';
    if (_ayahCache.containsKey(key)) return _ayahCache[key];
    final raw = verseText?.call(surah, ayah);
    AyahTajweed? result;
    if (raw != null) result = analyse(raw, surah: surah, ayah: ayah);
    _ayahCache[key] = result;
    return result;
  }

  /// Analyses the text of one ayah. Public for tests.
  ///
  /// When [surah] and [ayah] are given and the precomputed spans match the
  /// text, they are used instead of running the annotator.
  static AyahTajweed analyse(String rawVerse, {int? surah, int? ayah}) {
    final settings = TajweedSettings.instance;
    final words = splitAyahWords(rawVerse);
    final text = words.join(' ');
    List<TajweedSpan>? spans;
    List<int>? pre;
    if (surah != null && ayah != null) {
      final table = _pre;
      if (table != null) pre = table['$surah:$ayah'];
    }
    if (pre != null && pre.isNotEmpty && pre[0] == text.length) {
      spans = [
        for (var i = 1; i + 2 < pre.length; i += 3)
          TajweedSpan(pre[i], pre[i + 1], _preRules![pre[i + 2]]),
      ];
    }
    spans ??= TajweedAnnotator.annotate(
      text,
      includeNaturalMadd: settings.includeNaturalMadd,
    );
    final unit = List<TajweedRule?>.filled(text.length, null);
    for (final s in spans) {
      if (!settings.isEnabled(s.rule)) continue;
      for (var i = s.start; i < s.end && i < unit.length; i++) {
        unit[i] = s.rule;
      }
    }
    final perWord = <List<TajweedRule?>>[];
    var offset = 0;
    for (final w in words) {
      final rules = <TajweedRule?>[];
      var i = 0;
      while (i < w.length) {
        if (_isMark(w.codeUnitAt(i))) {
          i++;
          continue;
        }
        var j = i + 1;
        while (j < w.length && _isMark(w.codeUnitAt(j))) {
          j++;
        }
        TajweedRule? r;
        for (var k = i; k < j && r == null; k++) {
          r = unit[offset + k];
        }
        rules.add(r);
        i = j;
      }
      perWord.add(rules);
      offset += w.length + 1;
    }
    return AyahTajweed(words, perWord);
  }

  /// The colouring of word [wordIndex] of [page], or `null` when it has no
  /// text to analyse or nothing in it is coloured.
  static WordTajweedPlan? planFor(QvpPage page, int wordIndex) {
    _sync();
    if (_pageRev[page] != _cacheRevision) {
      _plans[page] = {};
      _pageRev[page] = _cacheRevision;
    }
    final cache = _plans[page]!;
    if (cache.containsKey(wordIndex)) return cache[wordIndex];
    return cache[wordIndex] = _build(page, wordIndex);
  }

  static final Expando<int> _pageRev = Expando();

  /// Drops every cached plan (tests).
  static void clearCaches() {
    _ayahCache.clear();
  }

  // Mark key of a text code point: the mark id of the path that draws it.
  static String _skeleton(String s) => String.fromCharCodes(
        s.runes.where(
          (c) => !_isMark(c) && c != 0x20 && !(c >= 0x08D0 && c <= 0x08FF),
        ),
      )
          .replaceAll('ٱ', 'ا')
          .replaceAll('أ', 'ا')
          .replaceAll('إ', 'ا')
          .replaceAll('ي', 'ى')
          .replaceAll('ئ', 'ى')
          .replaceAll('ؤ', 'و');

  static int? _keyOfCp(int c) {
    switch (c) {
      case 0x064E:
        return 1;
      case 0x0650:
        return 2;
      case 0x064F:
        return 3;
      case 0x064B:
      case 0x064C:
      case 0x064D:
      case 0x0656:
      case 0x0657:
      case 0x065E:
        return 100; // tanwin: ids 4, 5, 6
      case 0x0651:
        return 7;
      case 0x0652:
      case 0x06E1:
        return 8;
      case 0x0653:
        return 9;
      case 0x0654:
      case 0x0655:
        return 10;
      case 0x0670:
        return 12;
      case 0x06E5:
        return 13;
      case 0x06E6:
        return 14;
      case 0x06DF:
        return 19;
      case 0x06E0:
        return 20;
      case 0x06E2:
      case 0x06ED:
        return 27;
    }
    return null;
  }

  static int _keyOfPath(QvpPath p) {
    if (p.family == QvpFamily.tanwin) return 100;
    return p.mark;
  }

  /// Marks that take the colour of their letter: harakat, tanwin, shadda,
  /// sukun, madd and hamza signs, dagger alef, small waw/yeh/meem, sifr and
  /// the dots. Pause, sajdah and reading signs stay in ink.
  static bool _colourable(QvpPath p) {
    if (p.kind != QvpPathKind.mark) return false;
    if (p.family == QvpFamily.waqf ||
        p.family == QvpFamily.readingSign ||
        p.family == QvpFamily.sajdah) {
      return false;
    }
    return true;
  }

  /// Appends the straight edges (x0, y0, x1, y1) of [o] to [out].
  static void _flatten(QvpOutline o, List<double> out) {
    final pts = o.points;
    var pi = 0;
    double sx = 0, sy = 0, cx = 0, cy = 0;
    void seg(double x, double y) {
      out
        ..add(cx)
        ..add(cy)
        ..add(x)
        ..add(y);
      cx = x;
      cy = y;
    }

    void close() {
      if (cx != sx || cy != sy) seg(sx, sy);
    }

    for (var k = 0; k < o.ops.length; k++) {
      switch (o.ops[k]) {
        case QvpOp.move:
          if (k > 0) close();
          sx = cx = pts[pi];
          sy = cy = pts[pi + 1];
          pi += 2;
        case QvpOp.line:
          seg(pts[pi], pts[pi + 1]);
          pi += 2;
        case QvpOp.quad:
          final x0 = cx, y0 = cy;
          final qx = pts[pi],
              qy = pts[pi + 1],
              ex = pts[pi + 2],
              ey = pts[pi + 3];
          for (var t = 1; t <= 4; t++) {
            final u = t / 4, v = 1 - u;
            seg(
              v * v * x0 + 2 * v * u * qx + u * u * ex,
              v * v * y0 + 2 * v * u * qy + u * u * ey,
            );
          }
          pi += 4;
        case QvpOp.cubic:
          final x0 = cx, y0 = cy;
          final ax = pts[pi], ay = pts[pi + 1];
          final bx = pts[pi + 2], by = pts[pi + 3];
          final ex = pts[pi + 4], ey = pts[pi + 5];
          for (var t = 1; t <= 6; t++) {
            final u = t / 6, v = 1 - u;
            seg(
              v * v * v * x0 +
                  3 * v * v * u * ax +
                  3 * v * u * u * bx +
                  u * u * u * ex,
              v * v * v * y0 +
                  3 * v * v * u * ay +
                  3 * v * u * u * by +
                  u * u * u * ey,
            );
          }
          pi += 6;
      }
    }
    close();
  }

  static double _inkRow(List<double> edges, double y, double x0, double x1) {
    final xs = <double>[];
    for (var i = 0; i < edges.length; i += 4) {
      final y0 = edges[i + 1], y1 = edges[i + 3];
      if ((y0 <= y) == (y1 <= y)) continue;
      final t = (y - y0) / (y1 - y0);
      xs.add(edges[i] + (edges[i + 2] - edges[i]) * t);
    }
    if (xs.length < 2) return 0;
    xs.sort();
    var sum = 0.0;
    for (var i = 0; i + 1 < xs.length; i += 2) {
      final a = xs[i] < x0 ? x0 : xs[i];
      final b = xs[i + 1] > x1 ? x1 : xs[i + 1];
      if (b > a) sum += b - a;
    }
    return sum;
  }

  /// Height of ink on the vertical line at [x] (even-odd over [edges]).
  static double _ink(List<double> edges, double x) {
    final ys = <double>[];
    for (var i = 0; i < edges.length; i += 4) {
      final x0 = edges[i], x1 = edges[i + 2];
      if ((x0 <= x) == (x1 <= x)) continue;
      final t = (x - x0) / (x1 - x0);
      ys.add(edges[i + 1] + (edges[i + 3] - edges[i + 1]) * t);
    }
    if (ys.length < 2) return 0;
    ys.sort();
    var sum = 0.0;
    for (var i = 0; i + 1 < ys.length; i += 2) {
      sum += ys[i + 1] - ys[i];
    }
    return sum;
  }

  static final Expando<QvlLayer> _layers = Expando();

  /// The letter layer attached to [page], or `null`.
  static QvlLayer? layerOf(QvpPage page) => _layers[page];

  /// Attaches the letter layer of [page]. Words it divides are coloured from
  /// it; plans already built for the page are dropped.
  static void attachLayer(QvpPage page, QvlLayer layer) {
    _layers[page] = layer;
    _plans[page] = {};
  }

  /// Words of the last sweep that the layer could not divide (diagnostics).
  static int layerMisses = 0;

  /// Test hook.
  static void Function(QvpPage, int, int, int)? debugMiss;

  static WordTajweedPlan? _fromLayer(
    QvpPage page,
    int wordIndex,
    QvlLayer layer,
    List<TajweedRule?> letterRules,
  ) {
    final raw = layer.wordLetters[wordIndex];
    if (raw == null) return null;
    // The layer spells a dagger alef (and other marks that are letters of the
    // glyph run) as letters of their own; the rules count only base letters.
    // Such a letter goes with the base letter it sits on.
    final idx = <int>[];
    final extra = <int, List<int>>{}; // base position -> mark letters
    for (final k in raw) {
      if (_isMark(layer.letters[k].text) && idx.isNotEmpty) {
        (extra[idx.length - 1] ??= []).add(k);
      } else {
        idx.add(k);
      }
    }
    if (idx.length != letterRules.length) {
      if (debugMiss != null) {
        debugMiss!(page, wordIndex, idx.length, letterRules.length);
      }
      return null;
    }
    final w = page.words[wordIndex];
    final first = w.firstPath, count = w.pathCount;
    final n = idx.length;
    final markRule = List<TajweedRule?>.filled(count, null);
    final bodyClips = List<List<TajweedClip>?>.filled(count, null);
    final owner = List<int>.filled(count, -1);
    final pieces = List<List<TajweedPiece>?>.filled(count, null);
    final slices = <(double, double)>[];
    for (var l = 0; l < n; l++) {
      final r = letterRules[l];
      double lo = double.infinity, hi = -double.infinity;
      final members = [
        for (final k in [idx[l], ...?extra[l]]) ...layer.letters[k].members,
      ];
      for (final m in members) {
        if (m.isPiece) {
          final piece = layer.pieces[m.index];
          final local = piece.source - first;
          if (local < 0 || local >= count) return null;
          (pieces[local] ??= []).add(TajweedPiece(piece.outline, r));
        } else {
          final local = m.index - first;
          if (local < 0 || local >= count) return null;
          final b = page.pathBounds(m.index);
          if (b != null) {
            if (b.left < lo) lo = b.left;
            if (b.right > hi) hi = b.right;
          }
          if (m.isBody) {
            if (r != null) {
              bodyClips[local] = [
                TajweedClip(double.negativeInfinity, double.infinity, r),
              ];
            }
          } else {
            markRule[local] = r;
            owner[local] = l;
          }
        }
      }
      slices.add((lo, hi));
    }
    return WordTajweedPlan(
      markRule,
      bodyClips,
      letterRules,
      slices,
      owner,
      pieces.any((p) => p != null) ? pieces : null,
    );
  }

  static WordTajweedPlan? _build(QvpPage page, int wordIndex) {
    final w = page.words[wordIndex];
    final taj = ayah(w.surah, w.ayah);
    if (taj == null || w.word < 1 || w.word > taj.words.length) return null;
    final text = taj.words[w.word - 1];
    final letterRules = taj.letterRules[w.word - 1];
    // The page file and the text must be the same word; if the two sources
    // split the ayah differently, colour nothing rather than the wrong word.
    if (w.text != null && _skeleton(w.text!) != _skeleton(text)) return null;
    if (letterRules.every((r) => r == null)) return null;

    // Letters of the text with the marks they carry.
    final letterMarks = <List<int>>[];
    final letterBase = <int>[];
    for (final c in text.runes) {
      if (_isMark(c)) {
        if (letterMarks.isNotEmpty) letterMarks.last.add(c);
      } else {
        letterMarks.add(<int>[]);
        letterBase.add(c);
      }
    }
    final n = letterBase.length;
    if (n != letterRules.length || n == 0) return null;

    final layer = _layers[page];
    if (layer != null) {
      final plan = _fromLayer(page, wordIndex, layer, letterRules);
      if (plan != null) return plan;
      layerMisses++;
    }

    final count = w.pathCount;
    final first = w.firstPath;
    final bodyIdx = <int>[];
    final markIdx = <int>[];
    for (var i = 0; i < count; i++) {
      final p = page.paths[first + i];
      if (p.kind == QvpPathKind.body) bodyIdx.add(i);
      if (_colourable(p)) markIdx.add(i);
    }
    if (bodyIdx.isEmpty) return null;

    double cx(int i) {
      final b = page.pathBounds(first + i)!;
      return (b.left + b.right) / 2;
    }

    double left = double.infinity, right = -double.infinity;
    for (final i in bodyIdx) {
      final b = page.pathBounds(first + i);
      if (b == null) continue;
      if (b.left < left) left = b.left;
      if (b.right > right) right = b.right;
    }

    // Which letter owns which mark path.
    final owner = List<int>.filled(count, -1);
    final byKey = <int, List<int>>{};
    for (final i in markIdx) {
      byKey.putIfAbsent(_keyOfPath(page.paths[first + i]), () => []).add(i);
    }
    final occ = <int, List<int>>{};
    for (var l = 0; l < n; l++) {
      for (final c in letterMarks[l]) {
        final k = _keyOfCp(c);
        if (k != null) occ.putIfAbsent(k, () => []).add(l);
      }
      if (letterBase[l] == 0x0671) occ.putIfAbsent(11, () => []).add(l);
    }
    for (final e in byKey.entries) {
      final o = occ[e.key];
      if (o == null || o.length != e.value.length) continue;
      final paths = [...e.value]..sort((a, b) => cx(b).compareTo(cx(a)));
      for (var k = 0; k < paths.length; k++) {
        owner[paths[k]] = o[k];
      }
    }

    // Letter centres: from owned marks, the rest in between.
    final sum = List<double>.filled(n, 0);
    final cnt = List<int>.filled(n, 0);
    for (final i in markIdx) {
      final l = owner[i];
      if (l >= 0) {
        sum[l] += cx(i);
        cnt[l]++;
      }
    }
    final anchors = <(double, double)>[(-0.5, right), (n - 0.5, left)];
    for (var l = 0; l < n; l++) {
      if (cnt[l] > 0) anchors.add((l.toDouble(), sum[l] / cnt[l]));
    }
    anchors.sort((a, b) => a.$1.compareTo(b.$1));
    // Keep the centres monotone (reading right to left).
    for (var k = 1; k < anchors.length; k++) {
      if (anchors[k].$2 > anchors[k - 1].$2) {
        anchors[k] = (anchors[k].$1, anchors[k - 1].$2);
      }
    }
    final centre = List<double>.filled(n, 0);
    for (var l = 0; l < n; l++) {
      var k = 0;
      while (k < anchors.length - 2 && anchors[k + 1].$1 <= l) {
        k++;
      }
      final a = anchors[k], b = anchors[k + 1];
      final t = b.$1 == a.$1 ? 0.0 : (l - a.$1) / (b.$1 - a.$1);
      centre[l] = a.$2 + (b.$2 - a.$2) * t;
    }
    // Cut between two letters where the outline is thinnest between their
    // centres (the join of connected letters, or the gap of a detached one),
    // not at the midpoint, which cuts through the body of wide letters.
    final edges = <double>[];
    for (final i in bodyIdx) {
      _flatten(page.paths[first + i].outline, edges);
    }
    final cut = List<double>.filled(n + 1, 0); // cut[l]: right edge of l
    cut[0] = double.infinity;
    cut[n] = double.negativeInfinity;
    for (var l = 1; l < n; l++) {
      final a = centre[l - 1], b = centre[l]; // a is to the right of b
      final mid = (a + b) / 2;
      final d = a - b;
      if (d <= 0.5) {
        cut[l] = mid;
        continue;
      }
      var bestX = mid, bestScore = double.infinity;
      final lo = b + d * 0.1, hi = a - d * 0.1;
      for (var x = lo; x <= hi; x += 0.2) {
        final score = _ink(edges, x) + 0.02 * (x - mid).abs();
        if (score < bestScore) {
          bestScore = score;
          bestX = x;
        }
      }
      cut[l] = bestX;
    }
    final slices = <(double, double)>[
      for (var l = 0; l < n; l++) (cut[l + 1], cut[l]),
    ];
    // Two letters whose marks sit on the same vertical line, one above the
    // other (a raa under a kaf), overlap in x: they share one x range and are
    // told apart by a horizontal cut instead.
    final stackY = List<double?>.filled(n, null); // y split, per upper letter
    final stackLower = List<bool>.filled(n, false);
    final meanY = List<double>.filled(n, 0);
    final nY = List<int>.filled(n, 0);
    for (final i in markIdx) {
      final l = owner[i];
      if (l < 0) continue;
      final b = page.pathBounds(first + i)!;
      meanY[l] += (b.top + b.bottom) / 2;
      nY[l]++;
    }
    double bodyTop = double.infinity, bodyBot = -double.infinity;
    for (final i in bodyIdx) {
      final b = page.pathBounds(first + i);
      if (b == null) continue;
      if (b.top < bodyTop) bodyTop = b.top;
      if (b.bottom > bodyBot) bodyBot = b.bottom;
    }
    for (var l = 0; l + 1 < n; l++) {
      if (stackLower[l] || stackY[l] != null) continue;
      if (cnt[l] == 0 || cnt[l + 1] == 0 || nY[l] == 0 || nY[l + 1] == 0) {
        continue;
      }
      if ((centre[l] - centre[l + 1]).abs() > 2.0) continue;
      final ya = meanY[l] / nY[l], yb = meanY[l + 1] / nY[l + 1];
      if ((ya - yb).abs() < 8) continue;
      final upper = ya < yb ? l : l + 1;
      final lower = ya < yb ? l + 1 : l;
      final yLo = (ya < yb ? ya : yb).clamp(bodyTop, bodyBot);
      final yHi = (ya < yb ? yb : ya).clamp(bodyTop, bodyBot);
      if (yHi - yLo < 4) continue;
      final x0 = cut[l + 2], x1 = cut[l];
      // The lower letter is usually a descender (raa, zay, waw): it takes
      // about the bottom third of the body. Cut near there, where the ink of
      // the row is thinnest.
      final target = yHi - 0.35 * (yHi - bodyTop);
      var bestY = target, bestV = double.infinity;
      for (var k = 0; k <= 24; k++) {
        final y = yLo + (yHi - yLo) * (0.1 + 0.8 * k / 24);
        final v = _inkRow(edges, y, x0, x1) + 0.3 * (y - target).abs();
        if (v < bestV) {
          bestV = v;
          bestY = y;
        }
      }
      stackY[upper] = bestY;
      stackLower[lower] = true;
      final union = (x0, x1);
      slices[l] = union;
      slices[l + 1] = union;
    }

    int letterAt(double x) {
      for (var l = 0; l < n; l++) {
        if (x >= slices[l].$1 && x < slices[l].$2) return l;
      }
      return x >= slices[0].$2 ? 0 : n - 1;
    }

    final markRule = List<TajweedRule?>.filled(count, null);
    for (final i in markIdx) {
      if (owner[i] < 0) owner[i] = letterAt(cx(i));
      markRule[i] = letterRules[owner[i]];
    }

    // Merge neighbouring letters of the same rule into one slice.
    final bodyClips = List<List<TajweedClip>?>.filled(count, null);
    final merged = <TajweedClip>[];
    for (var l = 0; l < n; l++) {
      final r = letterRules[l];
      if (r == null) continue;
      final lo = slices[l].$1, hi = slices[l].$2;
      if (stackY[l] != null) {
        merged.add(TajweedClip(lo, hi, r, double.negativeInfinity, stackY[l]!));
      } else if (stackLower[l]) {
        // The lower letter of a stacked pair: below the horizontal cut.
        final up = l > 0 && stackY[l - 1] != null ? l - 1 : l + 1;
        merged.add(TajweedClip(lo, hi, r, stackY[up]!, double.infinity));
      } else if (merged.isNotEmpty &&
          merged.last.rule == r &&
          merged.last.y0 == double.negativeInfinity &&
          merged.last.y1 == double.infinity &&
          (merged.last.x0 - hi).abs() < 1e-6) {
        merged[merged.length - 1] = TajweedClip(lo, merged.last.x1, r);
      } else {
        merged.add(TajweedClip(lo, hi, r));
      }
    }
    for (final i in bodyIdx) {
      final b = page.pathBounds(first + i);
      if (b == null) continue;
      // A path that sits (almost) entirely inside one letter's slice is that
      // letter's own outline: colour it whole instead of cutting it, so a hook
      // or tail that overlaps the neighbour's slice is not split off.
      final width = b.right - b.left;
      if (width > 0) {
        var whole = -1;
        for (var l = 0; l < n && whole < 0; l++) {
          final lo = slices[l].$1 > b.left ? slices[l].$1 : b.left;
          final hi = slices[l].$2 < b.right ? slices[l].$2 : b.right;
          if (hi - lo >= 0.7 * width) whole = l;
        }
        if (whole >= 0) {
          final r = letterRules[whole];
          if (r != null) {
            bodyClips[i] = [
              TajweedClip(double.negativeInfinity, double.infinity, r),
            ];
          }
          continue;
        }
      }
      final clips = [
        for (final c in merged)
          if (c.x1 > b.left && c.x0 < b.right) c,
      ];
      if (clips.isNotEmpty) bodyClips[i] = clips;
    }
    return WordTajweedPlan(markRule, bodyClips, letterRules, slices, owner);
  }
}
