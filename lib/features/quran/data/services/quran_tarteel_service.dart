import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart' show WordHighlight;
import 'package:recite_quran/recite_quran.dart' as rq;

class DetectedRecitationError {
  const DetectedRecitationError({
    required this.surah,
    required this.ayah,
    required this.wordIndex,
    required this.summary,
    required this.timestamp,
  });

  final int surah;
  final int ayah;
  final int wordIndex;
  final String summary;
  final DateTime timestamp;
}

/// Manages `recite_quran` (Zipformer-v3 + Sherpa-ONNX) offline recitation tracking
/// using the bundled on-device model (no internet download required), word
/// highlighting, and pre-detected Tajweed/omission error suggestions.
class QuranTarteelService extends ChangeNotifier {
  rq.QuranRepository? _repo;
  rq.SherpaEngine? _engine;
  rq.ReciteQuran? _tracker;
  rq.AudioProcessor? _audio;

  StreamSubscription<rq.WordMatchedEvent>? _wordSub;
  StreamSubscription<String>? _transcriptSub;

  bool _isInitializing = false;
  bool _isListening = false;
  final double _downloadProgress = 0;
  String? _statusMessage;
  String? _errorMessage;
  String _lastTranscript = '';
  int _activeSurah = 1;
  int _activeAyah = 1;
  rq.RecitationSpeed _speed = rq.RecitationSpeed.normal;
  rq.MatchingStrictness _strictness = rq.MatchingStrictness.normal;

  List<rq.ContinuousQuranWord> _surahWords = const [];
  final Map<String, WordHighlight> _wordHighlights = {};
  final Map<String, DetectedRecitationError> _detectedErrors = {};

  bool get isInitializing => _isInitializing;
  bool get isListening => _isListening;
  bool get isModelReady => _tracker?.isInitialized == true;
  double get downloadProgress => _downloadProgress;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  String get lastTranscript => _lastTranscript;
  int get activeSurah => _activeSurah;
  int get activeAyah => _activeAyah;
  rq.RecitationSpeed get speed => _speed;
  rq.MatchingStrictness get strictness => _strictness;

  void updateTrackerSettings({
    rq.RecitationSpeed? speed,
    rq.MatchingStrictness? strictness,
  }) {
    if (speed != null) _speed = speed;
    if (strictness != null) _strictness = strictness;
    _tracker?.updateConfig(
      rq.TrackerConfig(
        recitationSpeed: _speed,
        matchingStrictness: _strictness,
        enableEarlyMatching: true,
        enableAutoReanchor: true,
      ),
    );
    notifyListeners();
  }

  List<WordHighlight> get liveWordHighlights =>
      _wordHighlights.values.toList(growable: false);

  List<DetectedRecitationError> get detectedErrors =>
      _detectedErrors.values.toList(growable: false)
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  static String _wordKey(int surah, int ayah, int wordIndex) =>
      '$surah:$ayah:$wordIndex';

  DetectedRecitationError? errorForWord(int surah, int ayah, int wordIndex) {
    return _detectedErrors[_wordKey(surah, ayah, wordIndex)];
  }

  DetectedRecitationError? latestErrorForAyah(int surah, int ayah) {
    for (final err in detectedErrors) {
      if (err.surah == surah && err.ayah == ayah) return err;
    }
    return null;
  }

  /// Pre-initializes the bundled `recite_quran` model offline.
  Future<void> prefetchModel() async {
    if (_tracker?.isInitialized == true || _isInitializing) return;
    await ensureReady();
  }

  Future<bool> ensureReady({int initialSurah = 1}) async {
    if (_tracker?.isInitialized == true) return true;
    if (_isInitializing) return false;

    _isInitializing = true;
    _errorMessage = null;
    _statusMessage = 'جاري تجهيز نموذج التسميع المدمج...';
    notifyListeners();

    try {
      _repo ??= rq.QuranRepository(rq.QuranMetadataService());
      await _repo!.loadSurahAsync(initialSurah);

      _engine ??= rq.SherpaEngine();
      _tracker ??= rq.ReciteQuran(
        repository: _repo!,
        engine: _engine,
        isTajweed: true,
        config: rq.TrackerConfig(
          recitationSpeed: _speed,
          matchingStrictness: _strictness,
          enableEarlyMatching: true,
          enableAutoReanchor: true,
        ),
      );

      await _tracker!.initialize();

      _wordSub?.cancel();
      _wordSub = _tracker!.onWordMatched.listen(_handleWordMatched);

      _transcriptSub?.cancel();
      _transcriptSub = _tracker!.onTranscript.listen((text) {
        if (text.trim().isNotEmpty) {
          _lastTranscript = text.trim();
          notifyListeners();
        }
      });

      await _loadAndTargetSurah(initialSurah);
      _statusMessage = 'نموذج التسميع جاهز أوفلاين';
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _statusMessage = null;
      return false;
    } finally {
      _isInitializing = false;
      notifyListeners();
    }
  }

  Future<void> _loadAndTargetSurah(int surah, {int? startAyah}) async {
    if (_repo == null || _tracker == null) return;
    await _repo!.loadSurahAsync(surah);
    _surahWords = _repo!.getSurahWords(surah);
    _activeSurah = surah;
    _activeAyah = startAyah ?? 1;

    var startWord = 0;
    if (startAyah != null && startAyah > 1) {
      final idx = _surahWords.indexWhere((w) => w.ayah >= startAyah);
      if (idx >= 0) startWord = idx;
    }
    _tracker!.setTargetSurah(surah, startGlobalWord: startWord);
  }

  Future<bool> startListening({
    required int surah,
    required int ayah,
  }) async {
    if (_isListening) return true;
    final ok = await ensureReady(initialSurah: surah);
    if (!ok || _tracker == null) return false;

    try {
      await _loadAndTargetSurah(surah, startAyah: ayah);
      _errorMessage = null;

      _audio ??= rq.AudioProcessor();
      final hasPerm = await _audio!.hasPermission();
      if (!hasPerm) {
        _errorMessage = 'يرجى السماح بالوصول إلى الميكروفون للتسميع';
        notifyListeners();
        return false;
      }

      await _audio!.start(
        onChunk: (Float32List chunk, bool isFinal) {
          if (_isListening) {
            _tracker?.feedAudioChunk(chunk, isFinal: isFinal);
          }
        },
      );

      _isListening = true;
      _statusMessage = 'جاري الاستماع للتلاوة...';
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      await stopListening();
      return false;
    }
  }

  Future<void> stopListening() async {
    _isListening = false;
    try {
      await _audio?.stop();
    } catch (_) {}
    _tracker?.resetBuffer();
    _statusMessage = isModelReady ? 'تم إيقاف التسميع' : null;
    notifyListeners();
  }

  void clearSessionHighlights() {
    _wordHighlights.clear();
    _detectedErrors.clear();
    _lastTranscript = '';
    notifyListeners();
  }

  void setTargetAyah(int surah, int ayah) {
    _activeSurah = surah;
    _activeAyah = ayah;
    if (_tracker?.isInitialized == true) {
      unawaited(_loadAndTargetSurah(surah, startAyah: ayah));
    }
    notifyListeners();
  }

  void _handleWordMatched(rq.WordMatchedEvent event) {
    if (event.wordId < 0 || event.wordId >= _surahWords.length) return;
    final word = _surahWords[event.wordId];
    final surah = _activeSurah;
    final ayah = word.ayah;
    final wordInAyah = word.wordInAyah;
    _activeAyah = ayah;

    final key = _wordKey(surah, ayah, wordInAyah);
    final hasTajweedErrors =
        event.tajweedErrors != null && event.tajweedErrors!.isNotEmpty;

    final Color bg;
    final Color fg;
    if (event.isRed) {
      bg = const Color(0x38EF4444);
      fg = const Color(0xFFB91C1C);
    } else if (hasTajweedErrors) {
      bg = const Color(0x38F59E0B);
      fg = const Color(0xFFB45309);
    } else {
      bg = const Color(0x3310B981);
      fg = const Color(0xFF047857);
    }

    _wordHighlights[key] = WordHighlight(
      surah: surah,
      verseNumber: ayah,
      wordIndex: wordInAyah,
      backgroundColor: bg,
      textColor: fg,
    );

    if (event.isRed || hasTajweedErrors) {
      _detectedErrors[key] = DetectedRecitationError(
        surah: surah,
        ayah: ayah,
        wordIndex: wordInAyah,
        summary: _describeError(event),
        timestamp: DateTime.now(),
      );
    }

    notifyListeners();
  }

  String _describeError(rq.WordMatchedEvent event) {
    if (event.isRed) {
      return 'تنبيه تلاوة: احتمال نسيان أو تجاوز هذه الكلمة';
    }
    final errors = event.tajweedErrors;
    if (errors != null && errors.isNotEmpty) {
      final first = rq.ReciterError.fromMap(
        Map<String, dynamic>.from(errors.first),
      );
      if (first.errorType == rq.ErrorCategory.tashkeel) {
        return 'ملاحظة تلاوة: خطأ في التشكيل أو حركة الحرف';
      }
      if (first.expectedRule != null && first.expectedRule!.name.ar.isNotEmpty) {
        return 'ملاحظة تجويد: ${first.expectedRule!.name.ar}';
      }
      return 'ملاحظة تجويد: راجع النطق والمدود';
    }
    return 'ملاحظة تلاوة: راجع نطق الكلمة';
  }

  @override
  void dispose() {
    unawaited(stopListening());
    _wordSub?.cancel();
    _transcriptSub?.cancel();
    _tracker?.dispose();
    super.dispose();
  }
}
