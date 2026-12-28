import '../engine/recitation_engine.dart' show WordJudged;

/// Producer driving active highlighting and cursor progress.
enum HighlightSource { none, asr, maglis }

/// Unified highlight packet ingested from Maglis.
class HighlightPacket {
  final HighlightSource source;
  final int? surah;
  final int? ayah;
  final int? leadWord;
  final bool clearLeadWord;
  final List<WordJudged> words;

  /// Highlights to remove before applying [words].
  final List<WordJudged> clearedWords;
  final bool? isActive;
  final bool updateCoordinate;

  const HighlightPacket({
    required this.source,
    this.surah,
    this.ayah,
    this.leadWord,
    this.clearLeadWord = false,
    this.words = const [],
    this.clearedWords = const [],
    this.isActive,
    this.updateCoordinate = true,
  });
}
