import 'ayah.dart';

/// A single mushaf page: its ayahs plus the visual lines they were split
/// into.
class QuranPage {
  /// The 1-based page number (1-604).
  final int pageNumber;

  /// How many surahs begin on this page.
  int numberOfNewSurahs;

  /// Every ayah (or ayah segment) that appears on this page.
  List<Ayah> ayahs;

  /// The visual lines of the page, top to bottom.
  List<Line> lines;

  /// The Hizb that begins on this page, when one does.
  int? hizb;

  /// Whether any ayah on this page carries a Sajda mark.
  bool hasSajda;

  /// Whether this page ends a surah.
  bool lastLine;

  /// Creates a [QuranPage].
  QuranPage({
    required this.pageNumber,
    required this.ayahs,
    required this.lines,
    this.hizb,
    this.hasSajda = false,
    this.lastLine = false,
    this.numberOfNewSurahs = 0,
  });
}

/// One horizontal line of a mushaf page.
///
/// An ayah can span several lines, and one line can hold several short
/// ayahs, so a line owns a list of [Ayah] segments.
class Line {
  /// The ayah segments on this line, in reading order.
  List<Ayah> ayahs;

  /// Whether this line should be centered instead of stretched.
  bool centered;

  /// Creates a [Line].
  Line(this.ayahs, {this.centered = false});
}
