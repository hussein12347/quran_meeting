/// The QVP1 page decoder: a pure-Dart port of the quran-engine page reader.
///
/// [Quran Engine](https://github.com/quran-ws/quran-engine) draws the Madani
/// mushaf from vector outlines instead of a font. Each page is one small
/// binary file (`NNN.qvp`, format `QVP1`, specified byte by byte in the
/// engine's `docs/FORMAT.md`). This file decodes that format with no native
/// code: header, delta-coded tables (lines, ayah fragments, words, paths,
/// decorations, shared glyph outlines and their instances) and the four
/// drawing-operation streams.
///
/// The decoder keeps geometry as flat typed lists. It has no dependency on
/// `dart:ui`, so it can run in a test, an isolate or a tool; the Flutter
/// layer turns the lists into `Path` objects when it paints.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Thrown when page bytes are not valid QVP1.
class QvpFormatException implements Exception {
  /// What was wrong.
  final String message;

  /// Creates a [QvpFormatException].
  const QvpFormatException(this.message);

  @override
  String toString() => 'QvpFormatException: $message';
}

/// The role of a path on the page (`kind` column of the paths table).
abstract final class QvpPathKind {
  /// Word ink (letters).
  static const int body = 0;

  /// A mark: vowel, dot, pause sign.
  static const int mark = 1;

  /// The number inside an ayah marker.
  static const int ayahNumber = 2;

  /// The ayah marker ornament.
  static const int ayahMark = 3;

  /// Surah header ink.
  static const int headerInk = 4;

  /// A page ornament.
  static const int ornament = 5;

  /// The printed page number.
  static const int pageNumber = 6;

  /// The running head.
  static const int runningHead = 7;
}

/// The mark family of a path (`family` column).
abstract final class QvpFamily {
  /// Not a mark.
  static const int none = 0;

  /// A vowel mark.
  static const int diacritic = 1;

  /// A tanwin.
  static const int tanwin = 2;

  /// Dots.
  static const int dots = 3;

  /// A pause (waqf) sign.
  static const int waqf = 4;

  /// A sifr (small circle).
  static const int sifr = 5;

  /// A sajdah sign.
  static const int sajdah = 6;

  /// A reading sign.
  static const int readingSign = 7;
}

/// The kind of a decoration (`kind` column of the decorations table).
abstract final class QvpDecorationKind {
  /// An ayah marker.
  static const int ayahMark = 0;

  /// A surah name.
  static const int surahName = 1;

  /// The basmalah.
  static const int basmalah = 2;

  /// A hizb / juz division mark.
  static const int division = 3;

  /// A sajdah mark.
  static const int sajdah = 4;

  /// The page number.
  static const int pageNumber = 5;

  /// A running head.
  static const int runningHead = 6;
}

/// One printed line: a run of words.
class QvpLine {
  /// The printed line number (1-15 on a Madani page).
  final int number;

  /// Index of the first word of the line in [QvpPage.words].
  final int firstWord;

  /// How many words the line holds.
  final int wordCount;

  /// Creates a [QvpLine].
  const QvpLine(this.number, this.firstWord, this.wordCount);
}

/// One piece of an ayah on this page (an ayah spans lines, one fragment per
/// line).
class QvpFragment {
  /// The surah number.
  final int surah;

  /// The ayah number.
  final int ayah;

  /// Which fragment of the ayah this is.
  final int index;

  /// How many fragments the ayah has on this page.
  final int count;

  /// Bit 0 juz starts here, bit 1 hizb, bit 2 rub' al-hizb, bit 3 nisf.
  final int flags;

  /// Number of words in the fragment.
  final int wordCount;

  /// The index of the ayah-marker decoration, or -1.
  final int markDecoration;

  /// The rub' al-hizb number (1-240) that starts here, or 0.
  final int rubu;

  /// Creates a [QvpFragment].
  const QvpFragment({
    required this.surah,
    required this.ayah,
    required this.index,
    required this.count,
    required this.flags,
    required this.wordCount,
    required this.markDecoration,
    required this.rubu,
  });
}

/// One word of the page, keyed `surah:ayah:word`.
class QvpWord {
  /// The surah number.
  final int surah;

  /// The ayah number.
  final int ayah;

  /// The word number within the ayah, 1-based.
  final int word;

  /// Index into [QvpPage.lines].
  final int line;

  /// Index into [QvpPage.fragments].
  final int fragment;

  /// Index of the word's first path.
  final int firstPath;

  /// Number of paths of the word.
  final int pathCount;

  /// The Uthmani text of the word, when the page carries it.
  final String? text;

  /// Creates a [QvpWord].
  const QvpWord({
    required this.surah,
    required this.ayah,
    required this.word,
    required this.line,
    required this.fragment,
    required this.firstPath,
    required this.pathCount,
    required this.text,
  });

  /// The word key, `surah:ayah:word`.
  String get key => '$surah:$ayah:$word';
}

/// A non-word element: ayah marker, surah name, basmalah, page number...
class QvpDecoration {
  /// A [QvpDecorationKind] value.
  final int kind;

  /// The surah it belongs to.
  final int surah;

  /// The ayah it belongs to (0 when none).
  final int ayah;

  /// Index of its first path.
  final int firstPath;

  /// Number of paths.
  final int pathCount;

  /// Index into [QvpPage.lines], or -1.
  final int line;

  /// Its text, when present.
  final String? text;

  /// Creates a [QvpDecoration].
  const QvpDecoration({
    required this.kind,
    required this.surah,
    required this.ayah,
    required this.firstPath,
    required this.pathCount,
    required this.line,
    required this.text,
  });
}

/// An axis-aligned box in page units.
class QvpBox {
  /// Left edge.
  final double left;

  /// Top edge.
  final double top;

  /// Right edge.
  final double right;

  /// Bottom edge.
  final double bottom;

  /// Creates a [QvpBox].
  const QvpBox(this.left, this.top, this.right, this.bottom);

  /// Width.
  double get width => right - left;

  /// Height.
  double get height => bottom - top;

  /// The smallest box holding both boxes.
  QvpBox union(QvpBox o) => QvpBox(
        left < o.left ? left : o.left,
        top < o.top ? top : o.top,
        right > o.right ? right : o.right,
        bottom > o.bottom ? bottom : o.bottom,
      );

  @override
  String toString() => 'QvpBox($left, $top, $right, $bottom)';
}

/// Drawing operation codes (two bits each in the opcode stream).
abstract final class QvpOp {
  /// Move to a point.
  static const int move = 0;

  /// Line to a point.
  static const int line = 1;

  /// Quadratic curve (control, end).
  static const int quad = 2;

  /// Cubic curve (control, control, end).
  static const int cubic = 3;
}

/// A decoded outline: operations plus points (in page units or glyph space).
class QvpOutline {
  /// One [QvpOp] code per operation.
  final Uint8List ops;

  /// Interleaved x, y of every point, in operation order.
  final Float64List points;

  /// Per operation: true when a close follows it.
  final Uint8List closeAfter;

  /// Creates a [QvpOutline].
  const QvpOutline(this.ops, this.points, this.closeAfter);

  /// The bounding box of all points, or null when empty.
  QvpBox? get bounds {
    if (points.isEmpty) return null;
    var l = points[0], r = points[0], t = points[1], b = points[1];
    for (var i = 0; i < points.length; i += 2) {
      final x = points[i], y = points[i + 1];
      if (x < l) l = x;
      if (x > r) r = x;
      if (y < t) t = y;
      if (y > b) b = y;
    }
    return QvpBox(l, t, r, b);
  }
}

/// One drawn path of the page.
class QvpPath {
  /// A [QvpPathKind] value.
  final int kind;

  /// The mark id (0 for none).
  final int mark;

  /// A [QvpFamily] value.
  final int family;

  /// Bit 0 even-odd fill, bit 1 stacked, bit 2 staggered, bit 3 standalone
  /// mark, bit 4 glyph instance, bit 5 drawn twice in the artwork.
  final int flags;

  /// The outline in page units (glyph instances are already transformed).
  final QvpOutline outline;

  /// Creates a [QvpPath].
  const QvpPath(this.kind, this.mark, this.family, this.flags, this.outline);

  /// Whether the path fills with the even-odd rule.
  bool get evenOdd => flags & 1 != 0;
}

/// One decoded mushaf page.
class QvpPage {
  /// The page number (1-604).
  final int number;

  /// Page width in page units (345 for the Madani mushaf).
  final double width;

  /// Page height in page units (550 for the Madani mushaf).
  final double height;

  /// The printed lines.
  final List<QvpLine> lines;

  /// The ayah fragments.
  final List<QvpFragment> fragments;

  /// Every word, in reading order.
  final List<QvpWord> words;

  /// Every path (word ink and decorations).
  final List<QvpPath> paths;

  /// The non-word elements.
  final List<QvpDecoration> decorations;

  final Map<String, int> _wordIndex;
  List<QvpBox?>? _pathBounds;

  /// Creates a [QvpPage].
  QvpPage({
    required this.number,
    required this.width,
    required this.height,
    required this.lines,
    required this.fragments,
    required this.words,
    required this.paths,
    required this.decorations,
  }) : _wordIndex = {for (var i = 0; i < words.length; i++) words[i].key: i};

  /// The index of the word `surah:ayah:word`, or -1.
  int indexOfWord(int surah, int ayah, int word) =>
      _wordIndex['$surah:$ayah:$word'] ?? -1;

  /// The bounding box of [pathIndex] in page units.
  QvpBox? pathBounds(int pathIndex) {
    final cache = _pathBounds ??= List<QvpBox?>.filled(paths.length, null);
    return cache[pathIndex] ??= paths[pathIndex].outline.bounds;
  }

  /// The bounding box of the ink of word [wordIndex].
  QvpBox? wordBounds(int wordIndex) {
    final w = words[wordIndex];
    QvpBox? box;
    for (var p = w.firstPath; p < w.firstPath + w.pathCount; p++) {
      final b = pathBounds(p);
      if (b == null) continue;
      box = box == null ? b : box.union(b);
    }
    return box;
  }

  /// The bounding box of the word ink of line [lineIndex].
  QvpBox? lineBounds(int lineIndex) {
    final line = lines[lineIndex];
    QvpBox? box;
    for (var w = line.firstWord; w < line.firstWord + line.wordCount; w++) {
      final b = wordBounds(w);
      if (b == null) continue;
      box = box == null ? b : box.union(b);
    }
    return box;
  }
}

class _Reader {
  final Uint8List bytes;
  int pos;
  final int end;
  _Reader(this.bytes, this.pos, this.end);

  int u8() {
    if (pos >= end) throw const QvpFormatException('section ended early');
    return bytes[pos++];
  }

  int varint() {
    // Plain arithmetic instead of shifts: identical on the VM and safe on the
    // web, where bit operations are 32-bit.
    var result = 0;
    var scale = 1;
    var count = 0;
    while (true) {
      final b = u8();
      result += (b & 0x7f) * scale;
      if (b & 0x80 == 0) return result;
      scale *= 128;
      if (++count > 5) throw const QvpFormatException('varint too long');
    }
  }

  int zigzag() {
    final n = varint();
    return n.isEven ? n ~/ 2 : -((n + 1) ~/ 2);
  }

  /// An optional index stored as index + 1 (0 = absent); returns -1 for none.
  int opt() => varint() - 1;
}

/// Decodes the bytes of one `NNN.qvp` page file.
QvpPage decodeQvpPage(Uint8List bytes) {
  if (bytes.length < 64) throw const QvpFormatException('file too short');
  final data = ByteData.sublistView(bytes);
  if (bytes[0] != 0x51 ||
      bytes[1] != 0x56 ||
      bytes[2] != 0x50 ||
      bytes[3] != 0x31) {
    throw const QvpFormatException('bad magic (not QVP1)');
  }
  final version = data.getUint16(4, Endian.little);
  if (version != 1) {
    throw QvpFormatException('unknown format version $version');
  }
  final quant = data.getUint16(6, Endian.little);
  if (quant < 1) throw const QvpFormatException('quant < 1');
  final pageNumber = data.getUint16(8, Endian.little);
  final width = data.getFloat32(12, Endian.little);
  final height = data.getFloat32(16, Endian.little);
  final nLines = data.getUint16(20, Endian.little);
  final nFragments = data.getUint16(22, Endian.little);
  final nWords = data.getUint16(24, Endian.little);
  final nDecorations = data.getUint16(26, Endian.little);
  final nPaths = data.getUint32(28, Endian.little);
  final nStrings = data.getUint16(32, Endian.little);
  final nGlyphs = data.getUint16(34, Endian.little);
  final nInstances = data.getUint16(36, Endian.little);

  final sectionLen = [
    for (var i = 0; i < 6; i++) data.getUint32(40 + i * 4, Endian.little),
  ];
  final starts = <int>[];
  var cursor = 64;
  for (final len in sectionLen) {
    starts.add(cursor);
    cursor += len;
  }
  if (cursor > bytes.length) {
    throw const QvpFormatException('sections exceed file length');
  }

  // Strings (section 6) first, so tables can resolve indices.
  final strings = <String>[];
  final sr = _Reader(bytes, starts[5], starts[5] + sectionLen[5]);
  for (var i = 0; i < nStrings; i++) {
    final len = sr.varint();
    if (sr.pos + len > sr.end) {
      throw const QvpFormatException('string exceeds section');
    }
    strings.add(utf8.decode(bytes.sublist(sr.pos, sr.pos + len)));
    sr.pos += len;
  }
  String? str(int index) {
    if (index < 0) return null;
    if (index >= strings.length) {
      throw const QvpFormatException('string index out of range');
    }
    return strings[index];
  }

  // Section 1: tables.
  final t = _Reader(bytes, starts[0], starts[0] + sectionLen[0]);

  final lineNumbers = <int>[];
  final lineWordCounts = <int>[];
  for (var i = 0; i < nLines; i++) {
    lineNumbers.add(t.u8());
    lineWordCounts.add(t.varint());
  }

  final fragRaw = <List<int>>[];
  var pSurah = 0, pAyah = 0;
  for (var i = 0; i < nFragments; i++) {
    pSurah += t.zigzag();
    pAyah += t.zigzag();
    final idx = t.u8();
    final cnt = t.u8();
    final flags = t.u8();
    final wc = t.varint();
    final mark = t.opt();
    final rubu = t.varint();
    fragRaw.add([pSurah, pAyah, idx, cnt, flags, wc, mark, rubu]);
  }

  final wordRaw = <List<int>>[];
  var prevEnd = 0, wSurah = 0, wAyah = 0, wWord = 0, wLine = 0, wFrag = 0;
  for (var i = 0; i < nWords; i++) {
    final first = prevEnd + t.zigzag();
    wSurah += t.zigzag();
    wAyah += t.zigzag();
    wWord += t.zigzag();
    wLine += t.zigzag();
    wFrag += t.zigzag();
    final text = t.opt();
    t.opt();
    t.opt();
    t.opt();
    t.opt();
    final count = t.varint();
    wordRaw.add([first, wSurah, wAyah, wWord, wLine, wFrag, text, count]);
    prevEnd = first + count;
  }

  final kinds = Uint8List(nPaths);
  final marks = Uint8List(nPaths);
  final families = Uint8List(nPaths);
  final flagsCol = Uint8List(nPaths);
  for (var i = 0; i < nPaths; i++) {
    kinds[i] = t.u8();
  }
  for (var i = 0; i < nPaths; i++) {
    marks[i] = t.u8();
  }
  for (var i = 0; i < nPaths; i++) {
    families[i] = t.u8();
  }
  for (var i = 0; i < nPaths; i++) {
    flagsCol[i] = t.u8();
  }
  final runOrInstance = List<int>.filled(nPaths, 0);
  for (var i = 0; i < nPaths; i++) {
    runOrInstance[i] = t.varint();
  }
  // Glyph-instance boxes are measured values the renderer does not need.
  for (var i = 0; i < nPaths; i++) {
    if (flagsCol[i] & 16 != 0) {
      t.zigzag();
      t.zigzag();
      t.zigzag();
      t.zigzag();
    }
  }

  final decoRaw = <List<int>>[];
  var dEnd = 0, dSurah = 0;
  for (var i = 0; i < nDecorations; i++) {
    final first = dEnd + t.zigzag();
    final kind = t.u8();
    dSurah += t.zigzag();
    final ayah = t.varint();
    final text = t.opt();
    final count = t.varint();
    final line = t.opt();
    decoRaw.add([first, kind, dSurah, ayah, text, count, line]);
    dEnd = first + count;
  }

  final glyphRuns = <int>[];
  for (var i = 0; i < nGlyphs; i++) {
    glyphRuns.add(t.varint());
    t.zigzag();
    t.zigzag();
    t.zigzag();
    t.zigzag();
  }

  final instGlyph = <int>[];
  final instMatrix = <List<double>>[];
  for (var i = 0; i < nInstances; i++) {
    if (t.pos + 26 > t.end) {
      throw const QvpFormatException('instance table truncated');
    }
    instGlyph.add(data.getUint16(t.pos, Endian.little));
    t.pos += 2;
    final m = <double>[];
    for (var k = 0; k < 6; k++) {
      m.add(data.getFloat32(t.pos, Endian.little));
      t.pos += 4;
    }
    instMatrix.add(m);
  }

  // Runs in stream order: every non-instance path, then every glyph outline.
  final runLengths = <int>[];
  final runOwner = <int>[]; // path index, or -(glyph+1)
  for (var i = 0; i < nPaths; i++) {
    if (flagsCol[i] & 16 == 0) {
      runLengths.add(runOrInstance[i]);
      runOwner.add(i);
    }
  }
  for (var g = 0; g < nGlyphs; g++) {
    runLengths.add(glyphRuns[g]);
    runOwner.add(-(g + 1));
  }
  var totalOps = 0;
  for (final r in runLengths) {
    totalOps += r;
  }
  if (totalOps > (sectionLen[1]) * 4) {
    throw const QvpFormatException('too many operations for opcode section');
  }

  // Opcodes.
  final ops = Uint8List(totalOps);
  for (var i = 0; i < totalOps; i++) {
    ops[i] = (bytes[starts[1] + (i >> 2)] >> ((i & 3) * 2)) & 3;
  }
  // Close indices.
  final closeFlags = Uint8List(totalOps + 1);
  final cr = _Reader(bytes, starts[2], starts[2] + sectionLen[2]);
  final closeCount = cr.varint();
  var closeAt = 0;
  for (var i = 0; i < closeCount; i++) {
    closeAt += cr.varint();
    if (closeAt < 1 || closeAt > totalOps) {
      throw const QvpFormatException('close index out of range');
    }
    closeFlags[closeAt] = 1;
  }

  final xr = _Reader(bytes, starts[3], starts[3] + sectionLen[3]);
  final yr = _Reader(bytes, starts[4], starts[4] + sectionLen[4]);

  final pathOutlines = List<QvpOutline?>.filled(nPaths, null);
  final glyphOutlines = List<QvpOutline?>.filled(nGlyphs, null);

  var opCursor = 0;
  var firstX = 0, firstY = 0;
  for (var r = 0; r < runLengths.length; r++) {
    final n = runLengths[r];
    final owner = runOwner[r];
    final isGlyph = owner < 0;
    final runOps = Uint8List.sublistView(ops, opCursor, opCursor + n);
    final close = Uint8List(n);
    var pointCount = 0;
    for (var k = 0; k < n; k++) {
      final op = runOps[k];
      pointCount +=
          op == QvpOp.move || op == QvpOp.line ? 1 : (op == QvpOp.quad ? 2 : 3);
      if (closeFlags[opCursor + k + 1] == 1) close[k] = 1;
    }
    final pts = Float64List(pointCount * 2);
    var px = isGlyph ? 0 : firstX;
    var py = isGlyph ? 0 : firstY;
    var pi = 0;
    var first = true;
    for (var k = 0; k < n; k++) {
      final op = runOps[k];
      final c =
          op == QvpOp.move || op == QvpOp.line ? 1 : (op == QvpOp.quad ? 2 : 3);
      for (var j = 0; j < c; j++) {
        px += xr.zigzag();
        py += yr.zigzag();
        if (first) {
          first = false;
          if (!isGlyph) {
            firstX = px;
            firstY = py;
          }
        }
        pts[pi++] = px / quant;
        pts[pi++] = py / quant;
      }
    }
    if (n == 0 && !isGlyph) {
      // An empty run keeps the first-point chain unchanged.
    }
    final outline = QvpOutline(Uint8List.fromList(runOps), pts, close);
    if (isGlyph) {
      glyphOutlines[-owner - 1] = outline;
    } else {
      pathOutlines[owner] = outline;
    }
    opCursor += n;
  }

  // Instances: transform glyph outlines onto the page.
  for (var i = 0; i < nPaths; i++) {
    if (flagsCol[i] & 16 == 0) continue;
    final inst = runOrInstance[i];
    if (inst >= nInstances) {
      throw const QvpFormatException('instance index out of range');
    }
    final g = instGlyph[inst];
    if (g >= nGlyphs) {
      throw const QvpFormatException('glyph index out of range');
    }
    final src = glyphOutlines[g]!;
    final m = instMatrix[inst];
    final pts = Float64List(src.points.length);
    for (var k = 0; k < pts.length; k += 2) {
      final x = src.points[k], y = src.points[k + 1];
      pts[k] = m[0] * x + m[2] * y + m[4];
      pts[k + 1] = m[1] * x + m[3] * y + m[5];
    }
    pathOutlines[i] = QvpOutline(src.ops, pts, src.closeAfter);
  }

  final paths = <QvpPath>[
    for (var i = 0; i < nPaths; i++)
      QvpPath(kinds[i], marks[i], families[i], flagsCol[i], pathOutlines[i]!),
  ];

  final lines = <QvpLine>[];
  var wordCursor = 0;
  for (var i = 0; i < nLines; i++) {
    lines.add(QvpLine(lineNumbers[i], wordCursor, lineWordCounts[i]));
    wordCursor += lineWordCounts[i];
  }
  if (wordCursor > nWords) {
    throw const QvpFormatException('line word runs exceed the words table');
  }

  final fragments = <QvpFragment>[
    for (final f in fragRaw)
      QvpFragment(
        surah: f[0],
        ayah: f[1],
        index: f[2],
        count: f[3],
        flags: f[4],
        wordCount: f[5],
        markDecoration: f[6],
        rubu: f[7],
      ),
  ];

  final words = <QvpWord>[];
  for (final w in wordRaw) {
    if (w[0] < 0 || w[0] + w[7] > nPaths) {
      throw const QvpFormatException('word path run exceeds paths table');
    }
    words.add(
      QvpWord(
        surah: w[1],
        ayah: w[2],
        word: w[3],
        line: w[4],
        fragment: w[5],
        firstPath: w[0],
        pathCount: w[7],
        text: str(w[6]),
      ),
    );
  }

  final decorations = <QvpDecoration>[];
  for (final d in decoRaw) {
    if (d[0] < 0 || d[0] + d[5] > nPaths) {
      throw const QvpFormatException('decoration run exceeds paths table');
    }
    decorations.add(
      QvpDecoration(
        kind: d[1],
        surah: d[2],
        ayah: d[3],
        firstPath: d[0],
        pathCount: d[5],
        line: d[6],
        text: str(d[4]),
      ),
    );
  }

  return QvpPage(
    number: pageNumber,
    width: width,
    height: height,
    lines: lines,
    fragments: fragments,
    words: words,
    paths: paths,
    decorations: decorations,
  );
}
