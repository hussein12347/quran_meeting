/// Layout of ink for the widgets: whole printed lines and flowed passages.
///
/// Quran Engine answers layout questions from the page tables: where a line
/// sits, how wide the text block is, and (for a *passage*, a range of ayahs
/// shown away from its page) how the words reflow onto rows of the width an
/// app asks for. This file holds those answers for the Flutter widgets. All
/// coordinates are page units, shifted so a layout starts at (0, 0).
library;

import 'qvp_page.dart';
import 'qvp_paint.dart';

/// The measured geometry of the Madani mushaf page (345 x 550 page units).
abstract final class InkMetrics {
  /// Left edge of the text block.
  static const double blockLeft = 5;

  /// Right edge of the text block.
  static const double blockRight = 335;

  /// Width of the text block.
  static const double blockWidth = blockRight - blockLeft;

  /// Distance between two printed lines on a standard 15-line page.
  static const double standardPitch = 35.82;

  /// The gap kept between two words when a passage is reflowed.
  static const double wordGap = 4.2;

  static const double _firstCenter = 27.25;

  /// The line pitch of [page]. Pages 1 and 2 are set tighter.
  static double pitchOf(QvpPage page) {
    if (page.number > 2) return standardPitch;
    final centers = _measuredCenters(page);
    if (centers.length < 2) return standardPitch * 0.8;
    final keys = centers.keys.toList()..sort();
    final span = centers[keys.last]! - centers[keys.first]!;
    return span / (keys.last - keys.first);
  }

  /// The vertical centre of the printed line at [lineIndex].
  static double lineCenter(QvpPage page, int lineIndex) {
    final number = page.lines[lineIndex].number;
    if (page.number > 2) return _firstCenter + standardPitch * (number - 1);
    final centers = _measuredCenters(page);
    return centers[number] ??
        (centers.values.isEmpty ? 275.0 : centers.values.first);
  }

  static Map<int, double> _measuredCenters(QvpPage page) {
    final result = <int, double>{};
    for (var li = 0; li < page.lines.length; li++) {
      final line = page.lines[li];
      final ys = <double>[];
      for (var w = line.firstWord; w < line.firstWord + line.wordCount; w++) {
        final word = page.words[w];
        for (var p = word.firstPath; p < word.firstPath + word.pathCount; p++) {
          if (page.paths[p].kind != QvpPathKind.body) continue;
          final b = page.pathBounds(p);
          if (b != null) ys.add((b.top + b.bottom) / 2);
        }
      }
      if (ys.isEmpty) continue;
      ys.sort();
      result[line.number] = ys[ys.length ~/ 2];
    }
    return result;
  }
}

/// One word placed in a layout.
class InkWord {
  /// The page the word's ink comes from.
  final InkPage ink;

  /// Index into the page's word table.
  final int wordIndex;

  /// Horizontal shift applied to the ink.
  final double dx;

  /// Vertical shift applied to the ink.
  final double dy;

  /// The word's ink box after the shift.
  final QvpBox box;

  /// Creates an [InkWord].
  const InkWord(this.ink, this.wordIndex, this.dx, this.dy, this.box);

  /// The word record.
  QvpWord get word => ink.page.words[wordIndex];
}

/// An ayah marker placed in a layout.
class InkMarker {
  /// The page the marker's ink comes from.
  final InkPage ink;

  /// Index into the page's decoration table.
  final int decorationIndex;

  /// The surah of the ayah the marker closes.
  final int surah;

  /// The ayah the marker closes.
  final int ayah;

  /// Horizontal shift applied to the ink.
  final double dx;

  /// Vertical shift applied to the ink.
  final double dy;

  /// The marker's ink box after the shift.
  final QvpBox box;

  /// Creates an [InkMarker].
  const InkMarker(
    this.ink,
    this.decorationIndex,
    this.surah,
    this.ayah,
    this.dx,
    this.dy,
    this.box,
  );
}

/// Words and markers placed in a box of [width] x [height] page units.
class InkLayout {
  /// Layout width.
  final double width;

  /// Layout height.
  final double height;

  /// The placed words, in reading order.
  final List<InkWord> words;

  /// The placed ayah markers.
  final List<InkMarker> markers;

  /// The juz / hizb / rub' division ornaments of the line (printed pages).
  final List<InkMarker> divisions;

  /// The sajdah signs of the line (printed pages): the overline drawn above
  /// the words of a prostration verse and its ۩, kept at their printed
  /// offsets so a sign whose verse wraps onto the next row still lands
  /// where the page has it.
  final List<InkMarker> sajdahs;

  /// Sajdah ink placed by a passage reflow: the ۩ closing a prostration
  /// verse and its overline strokes, each stroke repeated on every row its
  /// words span and stretched to cover them (the engine's passage rule).
  final List<InkStroke> reflowSigns;

  /// Creates an [InkLayout].
  const InkLayout({
    required this.width,
    required this.height,
    required this.words,
    required this.markers,
    this.divisions = const [],
    this.sajdahs = const [],
    this.reflowSigns = const [],
  });
}

/// A single ink path placed in a reflowed layout: a shift, plus a
/// horizontal stretch for the sajdah overline so it covers its words'
/// reflowed span.
class InkStroke {
  /// The page the ink comes from.
  final InkPage ink;

  /// Index into the page's path table.
  final int pathIndex;

  /// Horizontal shift applied after the stretch.
  final double dx;

  /// Vertical shift applied to the ink.
  final double dy;

  /// Horizontal stretch (1 keeps the printed width).
  final double kx;

  /// Creates an [InkStroke].
  const InkStroke(this.ink, this.pathIndex, this.dx, this.dy, this.kx);
}

/// A sajdah sign part collected from a page: the ۩ ([words] is empty) or
/// one overline stroke together with the page word indices printed
/// underneath it.
class InkSajdahPart {
  /// The page the ink comes from.
  final InkPage ink;

  /// Index into the page's path table.
  final int pathIndex;

  /// The part's ink box in page coordinates.
  final QvpBox box;

  /// Page word indices the overline covers (empty for the ۩).
  final List<int> words;

  /// Creates an [InkSajdahPart].
  const InkSajdahPart(this.ink, this.pathIndex, this.box, this.words);
}

QvpBox? _decorationBox(QvpPage page, QvpDecoration d) {
  QvpBox? box;
  for (var p = d.firstPath; p < d.firstPath + d.pathCount; p++) {
    final b = page.pathBounds(p);
    if (b == null) continue;
    box = box == null ? b : box.union(b);
  }
  return box;
}

QvpBox _shift(QvpBox b, double dx, double dy) =>
    QvpBox(b.left + dx, b.top + dy, b.right + dx, b.bottom + dy);

/// The decoration (ayah marker) that closes each fragment of [lineIndex].
Iterable<MapEntry<int, QvpFragment>> _markersOnLine(
  QvpPage page,
  int lineIndex,
) sync* {
  for (var fi = 0; fi < page.fragments.length; fi++) {
    final fragment = page.fragments[fi];
    if (fragment.markDecoration < 0) continue;
    // A verse that wraps has one fragment per line and they share the
    // marker; only the last fragment closes the verse.
    final next = fi + 1 < page.fragments.length ? page.fragments[fi + 1] : null;
    if (next != null && next.markDecoration == fragment.markDecoration) {
      continue;
    }
    // The fragment sits on the line of its last word.
    for (var i = page.words.length - 1; i >= 0; i--) {
      if (page.words[i].fragment == fi) {
        if (page.words[i].line == lineIndex) {
          yield MapEntry(fragment.markDecoration, fragment);
        }
        break;
      }
    }
  }
}

/// Lays out the printed line [lineIndex] of [ink] at its place in the page:
/// x measured from the text block's left edge, y from the top of the line's
/// band (one line pitch high).
InkLayout layoutPrintedLine(InkPage ink, int lineIndex) {
  final page = ink.page;
  final pitch = InkMetrics.pitchOf(page);
  final dx = -InkMetrics.blockLeft;
  final dy = pitch / 2 - InkMetrics.lineCenter(page, lineIndex);
  final line = page.lines[lineIndex];
  final words = <InkWord>[];
  for (var w = line.firstWord; w < line.firstWord + line.wordCount; w++) {
    final b = page.wordBounds(w);
    if (b == null) continue;
    words.add(InkWord(ink, w, dx, dy, _shift(b, dx, dy)));
  }
  final markers = <InkMarker>[];
  for (final entry in _markersOnLine(page, lineIndex)) {
    final d = page.decorations[entry.key];
    final b = _decorationBox(page, d);
    if (b == null) continue;
    // The ornament hangs about 7 units below its line's centre in the page
    // data; centre it on the line instead.
    final mdy = pitch / 2 - (b.top + b.bottom) / 2;
    markers.add(
      InkMarker(
        ink,
        entry.key,
        entry.value.surah,
        entry.value.ayah,
        dx,
        mdy,
        _shift(b, dx, mdy),
      ),
    );
  }
  // The division ornament (juz, hizb, rub') is anchored to its line; it sits
  // in the text block next to the first word of the verse that starts it.
  final divisions = <InkMarker>[];
  for (var di = 0; di < page.decorations.length; di++) {
    final d = page.decorations[di];
    if (d.kind != QvpDecorationKind.division || d.line != lineIndex) continue;
    final b = _decorationBox(page, d);
    if (b == null) continue;
    final mdy = pitch / 2 - (b.top + b.bottom) / 2;
    divisions.add(
      InkMarker(ink, di, d.surah, d.ayah, dx, mdy, _shift(b, dx, mdy)),
    );
  }
  // The sajdah sign is anchored to its line like the words, so its overline
  // sits above them exactly as printed; a sign whose verse wraps onto the
  // next row keeps its printed offsets (the line pitch is uniform, so the
  // shift is the same from any anchor line).
  final sajdahs = <InkMarker>[];
  for (var di = 0; di < page.decorations.length; di++) {
    final d = page.decorations[di];
    if (d.kind != QvpDecorationKind.sajdah || d.line != lineIndex) continue;
    final b = _decorationBox(page, d);
    if (b == null) continue;
    sajdahs.add(
      InkMarker(ink, di, d.surah, d.ayah, dx, dy, _shift(b, dx, dy)),
    );
  }
  return InkLayout(
    width: InkMetrics.blockWidth,
    height: pitch,
    words: words,
    markers: markers,
    divisions: divisions,
    sajdahs: sajdahs,
  );
}

/// The words (and closing marker) of one ayah, as found on its page.
class InkAyahItems {
  /// The surah number.
  final int surah;

  /// The ayah number.
  final int ayah;

  /// Words in reading order, possibly from two pages.
  final List<InkWord> words;

  /// The closing marker, when its page was loaded.
  final InkMarker? marker;

  /// The sajdah sign parts of the verse, when it is a prostration verse:
  /// the ۩ and its overline strokes.
  final List<InkSajdahPart> sajdahs;

  /// Creates [InkAyahItems].
  const InkAyahItems(this.surah, this.ayah, this.words, this.marker,
      {this.sajdahs = const []});
}

/// Collects the words and marker of (`surah`, `ayah`) from [ink]. Positions
/// are left as in the page; [layoutPassage] moves them.
InkAyahItems collectAyah(InkPage ink, int surah, int ayah) {
  final page = ink.page;
  final words = <InkWord>[];
  for (var i = 0; i < page.words.length; i++) {
    final w = page.words[i];
    if (w.surah != surah || w.ayah != ayah) continue;
    final b = page.wordBounds(i);
    if (b == null) continue;
    words.add(InkWord(ink, i, 0, 0, b));
  }
  InkMarker? marker;
  for (final f in page.fragments) {
    if (f.surah == surah && f.ayah == ayah && f.markDecoration >= 0) {
      final d = page.decorations[f.markDecoration];
      final b = _decorationBox(page, d);
      if (b != null) {
        marker = InkMarker(ink, f.markDecoration, surah, ayah, 0, 0, b);
      }
    }
  }
  // The sajdah sign, when the verse is a prostration verse: the ۩ closes
  // the verse after its last word; each overline stroke belongs to the
  // words printed underneath it and follows them through a reflow (the
  // engine's passage rule: the topmost word overlapping the stroke names
  // the line, and every word of that line in the stroke's span is covered).
  final sajdahs = <InkSajdahPart>[];
  for (var di = 0; di < page.decorations.length; di++) {
    final d = page.decorations[di];
    if (d.kind != QvpDecorationKind.sajdah ||
        d.surah != surah ||
        d.ayah != ayah) {
      continue;
    }
    for (var p = d.firstPath; p < d.firstPath + d.pathCount; p++) {
      final b = page.pathBounds(p);
      if (b == null) continue;
      if (page.paths[p].mark != 31) {
        sajdahs.add(InkSajdahPart(ink, p, b, const []));
        continue;
      }
      var underIndex = -1;
      for (var i = 0; i < page.words.length; i++) {
        final wb = page.wordBounds(i);
        if (wb == null) continue;
        if (wb.left < b.right && wb.right > b.left && wb.top >= b.top - 2) {
          if (underIndex < 0 || wb.top < page.wordBounds(underIndex)!.top) {
            underIndex = i;
          }
        }
      }
      if (underIndex < 0) continue;
      final strokeWords = <int>[];
      final line = page.lines[page.words[underIndex].line];
      for (var i = line.firstWord; i < line.firstWord + line.wordCount; i++) {
        final wb = page.wordBounds(i);
        if (wb == null) continue;
        if (wb.left < b.right && wb.right > b.left) strokeWords.add(i);
      }
      sajdahs.add(InkSajdahPart(ink, p, b, strokeWords));
    }
  }
  return InkAyahItems(surah, ayah, words, marker, sajdahs: sajdahs);
}

/// Reflows [ayahs] onto rows no wider than [rowWidth] page units, right to
/// left, the way the engine reflows a passage: each word keeps its own ink
/// and the signs that go with it, and only the position changes.
InkLayout layoutPassage(List<InkAyahItems> ayahs, double rowWidth) {
  final words = <InkWord>[];
  final markers = <InkMarker>[];
  final signs = <InkStroke>[];
  var row = 0;
  var cursor = rowWidth; // the right edge of the next item
  var rowHeight = InkMetrics.standardPitch;

  double refCenter(InkPage ink, int wordIndex) =>
      InkMetrics.lineCenter(ink.page, ink.page.words[wordIndex].line);

  // Where each placed word landed, for the sajdah overline strokes.
  final placed = <InkPage, Map<int, (int, InkWord)>>{};

  // Places a box of [width] and returns the x of its right edge.
  double place(double width) {
    if (cursor < rowWidth && cursor - width < 0) {
      row++;
      cursor = rowWidth;
    }
    final right = cursor;
    cursor = cursor - width - InkMetrics.wordGap;
    return right;
  }

  for (final ayah in ayahs) {
    for (final w in ayah.words) {
      final right = place(w.box.width);
      final pitch = InkMetrics.pitchOf(w.ink.page);
      rowHeight = pitch;
      final dx = right - w.box.right;
      final dy =
          row * rowHeight + rowHeight / 2 - refCenter(w.ink, w.wordIndex);
      final placedWord =
          InkWord(w.ink, w.wordIndex, dx, dy, _shift(w.box, dx, dy));
      words.add(placedWord);
      placed.putIfAbsent(w.ink, () => {})[w.wordIndex] = (row, placedWord);
    }
    // The ۩ of a prostration verse closes the verse: it flows right after
    // the last word, before the medallion, as it does on the printed page.
    for (final part in ayah.sajdahs) {
      if (part.words.isNotEmpty) continue;
      final right = place(part.box.width);
      final lastWord = ayah.words.isEmpty ? null : ayah.words.last;
      final dy = row * rowHeight +
          rowHeight / 2 -
          (lastWord != null && identical(lastWord.ink, part.ink)
              ? refCenter(part.ink, lastWord.wordIndex)
              : (part.box.top + part.box.bottom) / 2);
      signs.add(
          InkStroke(part.ink, part.pathIndex, right - part.box.right, dy, 1));
    }
    final m = ayah.marker;
    if (m != null) {
      final right = place(m.box.width);
      // Centre the ornament on the row (it hangs low in the page data).
      final ref = (m.box.top + m.box.bottom) / 2;
      final dx = right - m.box.right;
      final dy = row * rowHeight + rowHeight / 2 - ref;
      markers.add(
        InkMarker(
          m.ink,
          m.decorationIndex,
          m.surah,
          m.ayah,
          dx,
          dy,
          _shift(m.box, dx, dy),
        ),
      );
    }
    // A sajdah overline belongs to the words underneath it, not to the
    // ayah: repeat it on every row those words span, stretched to cover
    // exactly their placed span (the engine's passage rule).
    for (final part in ayah.sajdahs) {
      if (part.words.isEmpty || part.box.width <= 0) continue;
      final byRow = <int, List<InkWord>>{};
      for (final wi in part.words) {
        final pl = placed[part.ink]?[wi];
        if (pl == null) continue;
        byRow.putIfAbsent(pl.$1, () => []).add(pl.$2);
      }
      for (final spanWords in byRow.values) {
        var span = spanWords.first.box;
        for (final w in spanWords.skip(1)) {
          span = span.union(w.box);
        }
        final kx = span.width / part.box.width;
        signs.add(InkStroke(part.ink, part.pathIndex,
            span.left - kx * part.box.left, spanWords.first.dy, kx));
      }
    }
  }
  return InkLayout(
    width: rowWidth,
    height: (row + 1) * rowHeight,
    words: words,
    markers: markers,
    reflowSigns: signs,
  );
}
