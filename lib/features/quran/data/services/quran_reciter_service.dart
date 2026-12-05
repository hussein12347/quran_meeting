import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

class QuranReciterOption {
  const QuranReciterOption({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.folder,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final String folder;

  String ayahUrl(int surah, int ayah) {
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/$folder/$s$a.mp3';
  }
}

/// Natlu-style gapless Ayah-by-Ayah Quran audio reciter player using `just_audio`,
/// with offline per-Surah audio downloading & local caching.
class QuranReciterService extends ChangeNotifier {
  static const List<QuranReciterOption> reciters = [
    QuranReciterOption(
      id: 'alafasy',
      nameAr: 'مشاري راشد العفاسي',
      nameEn: 'Mishary Alafasy',
      folder: 'Alafasy_128kbps',
    ),
    QuranReciterOption(
      id: 'husary',
      nameAr: 'محمود خليل الحصري',
      nameEn: 'Al-Husary',
      folder: 'Husary_128kbps',
    ),
    QuranReciterOption(
      id: 'minshawi',
      nameAr: 'محمد صديق المنشاوي',
      nameEn: 'Al-Minshawi',
      folder: 'Minshawy_Murattal_128kbps',
    ),
    QuranReciterOption(
      id: 'abdulbasit',
      nameAr: 'عبد الباسط عبد الصمد',
      nameEn: 'Abdulbasit Murattal',
      folder: 'Abdul_Basit_Murattal_192kbps',
    ),
    QuranReciterOption(
      id: 'sudais',
      nameAr: 'عبد الرحمن السديس',
      nameEn: 'As-Sudais',
      folder: 'Abdurrahmaan_As-Sudais_192kbps',
    ),
    QuranReciterOption(
      id: 'shuraym',
      nameAr: 'سعود الشريم',
      nameEn: 'As-Shuraym',
      folder: 'Saood_ash-Shuraym_128kbps',
    ),
    QuranReciterOption(
      id: 'maher',
      nameAr: 'ماهر المعيقلي',
      nameEn: 'Maher Al-Muaiqly',
      folder: 'MaherAlMuaiqly128kbps',
    ),
    QuranReciterOption(
      id: 'hudhaify',
      nameAr: 'علي الحذيفي',
      nameEn: 'Al-Hudhaify',
      folder: 'Hudhaify_128kbps',
    ),
    QuranReciterOption(
      id: 'dosari',
      nameAr: 'ياسر الدوسري',
      nameEn: 'Yasser Ad-Dosari',
      folder: 'Yasser_Ad-Dussary_128kbps',
    ),
  ];

  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<int?>? _indexSub;

  QuranReciterOption _selectedReciter = reciters.first;
  int _currentSurah = 1;
  int _currentAyah = 1;
  int? _loadedSurah;
  String? _loadedReciterId;
  bool _loadedAsSingleAyah = false;
  bool _isPlaying = false;
  bool _isLoading = false;
  double _playbackSpeed = 1.0;
  int _repeatCount = 1; // 1 = continuous (no ayah repeat), 0 = infinite
  int _currentRepeatIndex = 0;
  String? _error;

  Directory? _audioRootDir;
  final Map<String, Set<int>> _downloadedSurahsByReciter = {};
  final Map<String, double> _activeDownloads = {};
  final Set<String> _cancelledDownloads = {};

  QuranReciterService() {
    _stateSub = _player.playerStateStream.listen((state) {
      final playing =
          state.playing && state.processingState != ProcessingState.completed;
      if (_isPlaying != playing) {
        _isPlaying = playing;
        notifyListeners();
      }
      if (state.processingState == ProcessingState.completed) {
        unawaited(_handlePlaybackCompleted());
      }
    });

    _indexSub = _player.currentIndexStream.listen((index) {
      if (index == null || _loadedAsSingleAyah) return;
      final ayahNum = index + 1;
      if (_loadedSurah == _currentSurah && ayahNum != _currentAyah) {
        _currentAyah = ayahNum;
        notifyListeners();
      }
    });

    unawaited(_initDownloadIndex());
  }

  QuranReciterOption get selectedReciter => _selectedReciter;
  int get currentSurah => _currentSurah;
  int get currentAyah => _currentAyah;
  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  double get playbackSpeed => _playbackSpeed;
  int get repeatCount => _repeatCount;
  String? get error => _error;

  String _downloadKey(String reciterId, int surah) => '$reciterId:$surah';

  bool isSurahDownloaded(int surah, {QuranReciterOption? reciter}) {
    final r = reciter ?? _selectedReciter;
    return _downloadedSurahsByReciter[r.id]?.contains(surah) ?? false;
  }

  bool isDownloadingSurah(int surah, {QuranReciterOption? reciter}) {
    final r = reciter ?? _selectedReciter;
    return _activeDownloads.containsKey(_downloadKey(r.id, surah));
  }

  double? downloadProgressFor(int surah, {QuranReciterOption? reciter}) {
    final r = reciter ?? _selectedReciter;
    return _activeDownloads[_downloadKey(r.id, surah)];
  }

  int downloadedCountForCurrentReciter() =>
      _downloadedSurahsByReciter[_selectedReciter.id]?.length ?? 0;

  Future<Directory> _ensureRootDir() async {
    if (_audioRootDir != null) return _audioRootDir!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'recitations'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _audioRootDir = dir;
    return dir;
  }

  Future<void> _initDownloadIndex() async {
    if (kIsWeb) return;
    try {
      final root = await _ensureRootDir();
      if (!await root.exists()) return;
      for (final reciter in reciters) {
        final recDir = Directory(p.join(root.path, reciter.id));
        if (!await recDir.exists()) continue;
        final downloaded = <int>{};
        await for (final entity in recDir.list()) {
          if (entity is Directory) {
            final surahNum = int.tryParse(p.basename(entity.path));
            if (surahNum != null &&
                await File(p.join(entity.path, '.complete')).exists()) {
              downloaded.add(surahNum);
            }
          }
        }
        _downloadedSurahsByReciter[reciter.id] = downloaded;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<File?> _localAyahFile(
    QuranReciterOption reciter,
    int surah,
    int ayah,
  ) async {
    if (kIsWeb) return null;
    final root = await _ensureRootDir();
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return File(p.join(root.path, reciter.id, s, '$a.mp3'));
  }

  Future<AudioSource> _sourceForAyah(
    QuranReciterOption reciter,
    int surah,
    int ayah,
  ) async {
    final local = await _localAyahFile(reciter, surah, ayah);
    if (local != null && await local.exists() && await local.length() > 0) {
      return AudioSource.file(local.path);
    }
    return AudioSource.uri(Uri.parse(reciter.ayahUrl(surah, ayah)));
  }

  /// Downloads all ayahs of [surah] for the currently selected reciter (or [reciter])
  /// so playback works 100% offline.
  Future<void> downloadSurah(
    int surah, {
    QuranReciterOption? reciter,
  }) async {
    if (kIsWeb) return;
    final targetReciter = reciter ?? _selectedReciter;
    final key = _downloadKey(targetReciter.id, surah);
    if (_activeDownloads.containsKey(key)) return;

    _cancelledDownloads.remove(key);
    _activeDownloads[key] = 0.0;
    _error = null;
    notifyListeners();

    final client = http.Client();
    try {
      final root = await _ensureRootDir();
      final surahDir = Directory(
        p.join(root.path, targetReciter.id, surah.toString().padLeft(3, '0')),
      );
      if (!await surahDir.exists()) {
        await surahDir.create(recursive: true);
      }

      final total = getVerseCount(surah);
      for (var ayah = 1; ayah <= total; ayah++) {
        if (_cancelledDownloads.contains(key)) {
          _activeDownloads.remove(key);
          _cancelledDownloads.remove(key);
          notifyListeners();
          return;
        }

        final aStr = ayah.toString().padLeft(3, '0');
        final file = File(p.join(surahDir.path, '$aStr.mp3'));
        if (!await file.exists() || await file.length() == 0) {
          final uri = Uri.parse(targetReciter.ayahUrl(surah, ayah));
          final res = await client.get(uri).timeout(const Duration(seconds: 20));
          if (res.statusCode != 200) {
            throw HttpException('HTTP ${res.statusCode}');
          }
          await file.writeAsBytes(res.bodyBytes, flush: true);
        }

        _activeDownloads[key] = ayah / total;
        notifyListeners();
      }

      await File(p.join(surahDir.path, '.complete')).writeAsString('ok');
      _downloadedSurahsByReciter
          .putIfAbsent(targetReciter.id, () => <int>{})
          .add(surah);
    } catch (e) {
      _error = 'تعذر تحميل سورة ${getSurahNameArabic(surah)}: $e';
    } finally {
      client.close();
      _activeDownloads.remove(key);
      notifyListeners();
    }
  }

  void cancelDownload(int surah, {QuranReciterOption? reciter}) {
    final targetReciter = reciter ?? _selectedReciter;
    _cancelledDownloads.add(_downloadKey(targetReciter.id, surah));
  }

  Future<void> deleteSurahAudio(
    int surah, {
    QuranReciterOption? reciter,
  }) async {
    if (kIsWeb) return;
    final targetReciter = reciter ?? _selectedReciter;
    try {
      final root = await _ensureRootDir();
      final surahDir = Directory(
        p.join(root.path, targetReciter.id, surah.toString().padLeft(3, '0')),
      );
      if (await surahDir.exists()) {
        await surahDir.delete(recursive: true);
      }
      _downloadedSurahsByReciter[targetReciter.id]?.remove(surah);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed;
    await _player.setSpeed(speed);
    notifyListeners();
  }

  void cycleRepeatCount() {
    _repeatCount = switch (_repeatCount) {
      1 => 3,
      3 => 5,
      5 => 0,
      _ => 1,
    };
    _currentRepeatIndex = 0;
    notifyListeners();
    if (_isPlaying) {
      unawaited(playAyah(_currentSurah, _currentAyah));
    }
  }

  Future<void> _handlePlaybackCompleted() async {
    if (_repeatCount == 0 || _currentRepeatIndex + 1 < _repeatCount) {
      _currentRepeatIndex++;
      await _player.seek(Duration.zero);
      await _player.play();
      return;
    }
    _currentRepeatIndex = 0;
    if (_loadedAsSingleAyah) {
      await nextAyah();
      return;
    }
    if (_currentSurah < totalSurahCount) {
      await playAyah(_currentSurah + 1, 1);
    } else {
      await stop();
    }
  }

  void selectReciter(QuranReciterOption reciter) {
    if (_selectedReciter.id == reciter.id) return;
    _selectedReciter = reciter;
    _loadedReciterId = null;
    notifyListeners();
    if (_isPlaying) {
      unawaited(playAyah(_currentSurah, _currentAyah));
    }
  }

  Future<void> playAyah(int surah, int ayah) async {
    _currentSurah = surah;
    _currentAyah = ayah;
    _currentRepeatIndex = 0;
    _error = null;

    final useSingleMode = _repeatCount != 1;
    // Fast gapless seek if the same Surah playlist is already loaded!
    if (!useSingleMode &&
        !_loadedAsSingleAyah &&
        _loadedSurah == surah &&
        _loadedReciterId == _selectedReciter.id &&
        _player.audioSource != null) {
      try {
        await _player.seek(Duration.zero, index: ayah - 1);
        await _player.setSpeed(_playbackSpeed);
        await _player.play();
        notifyListeners();
        return;
      } catch (_) {}
    }

    _isLoading = true;
    notifyListeners();

    try {
      if (useSingleMode) {
        final src = await _sourceForAyah(_selectedReciter, surah, ayah);
        await _player.setAudioSource(src);
        _loadedAsSingleAyah = true;
      } else {
        try {
          final total = getVerseCount(surah);
          final sources = await Future.wait(
            List.generate(
              total,
              (i) => _sourceForAyah(_selectedReciter, surah, i + 1),
            ),
          );
          await _player.setAudioSources(
            sources,
            initialIndex: (ayah - 1).clamp(0, total - 1),
          );
          _loadedAsSingleAyah = false;
        } catch (_) {
          final src = await _sourceForAyah(_selectedReciter, surah, ayah);
          await _player.setAudioSource(src);
          _loadedAsSingleAyah = true;
        }
      }
      _loadedSurah = surah;
      _loadedReciterId = _selectedReciter.id;
      await _player.setSpeed(_playbackSpeed);
      await _player.play();
    } catch (e) {
      _error = e.toString();
      _isPlaying = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> togglePlayPause({int? fallbackSurah, int? fallbackAyah}) async {
    if (_isPlaying) {
      await _player.pause();
      return;
    }
    if (_player.audioSource != null &&
        _player.processingState != ProcessingState.idle &&
        _player.processingState != ProcessingState.completed) {
      await _player.play();
      return;
    }
    await playAyah(
      fallbackSurah ?? _currentSurah,
      fallbackAyah ?? _currentAyah,
    );
  }

  Future<void> stop() async {
    await _player.stop();
    _isPlaying = false;
    notifyListeners();
  }

  Future<void> nextAyah() async {
    final total = getVerseCount(_currentSurah);
    if (_currentAyah < total) {
      await playAyah(_currentSurah, _currentAyah + 1);
    } else if (_currentSurah < totalSurahCount) {
      await playAyah(_currentSurah + 1, 1);
    } else {
      await stop();
    }
  }

  Future<void> previousAyah() async {
    if (_currentAyah > 1) {
      await playAyah(_currentSurah, _currentAyah - 1);
    } else if (_currentSurah > 1) {
      final prevSurah = _currentSurah - 1;
      await playAyah(prevSurah, getVerseCount(prevSurah));
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _indexSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
