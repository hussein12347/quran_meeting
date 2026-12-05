import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

/// Reads a bundled data asset straight from disk (the asset bundle is
/// unavailable in unit tests).
Future<Uint8List> diskAssetReader(String path) {
  return File(path).readAsBytes();
}

Map<String, dynamic> decodeGzJson(String path) => jsonDecode(
      utf8.decode(
          const GZipDecoder().decodeBytes(File(path).readAsBytesSync())),
    ) as Map<String, dynamic>;

void main() {
  setUpAll(() async {
    QuranRepository.instance.debugAssetReader = diskAssetReader;
    await QuranRepository.instance.ensureLoaded();
  });

  group('dataset', () {
    test('has the full Quran', () {
      expect(quran.length, totalVerseCount);
      expect(pageData.length, totalPagesCount);
      expect(surah.length, totalSurahCount);
      expect(juz.length, totalJuzCount);
      expect(quarters.length, 240);
    });
  });

  group('atlas (quran-engine index)', () {
    test('answers cross-page lookups from the index', () {
      final atlas = QuranRepository.instance.atlas;
      expect(atlas.pageOf(2, 255), 42);
      expect(atlas.pageOf(1, 1), 1);
      expect(atlas.pageOf(114, 6), 604);
      expect(atlas.pageRangeOfSurah(2), (2, 49));
      expect(atlas.surahByName('الفاتحة'), 1);
      expect(atlas.surahByName('al fatiha'), 1);
      expect(atlas.surahByName('The Opening'), 1);
      expect(atlas.surahByName('نارنمكو'), isNull);
      expect(atlas.juzOf(2, 255), 3);
      expect(atlas.quarterOf(2, 26), 2);
    });

    test('pageOf rejects unknown verses', () {
      final atlas = QuranRepository.instance.atlas;
      expect(() => atlas.pageOf(2, 999), throwsArgumentError);
    });
  });

  group('metadata helpers', () {
    test('surah names', () {
      expect(getSurahNameArabic(1), 'الفاتحة');
      expect(getSurahName(1), 'Al Fatiha');
      expect(getSurahNameEnglish(1), 'The Opening');
      expect(getPlaceOfRevelation(2), 'Madinah');
      expect(getVerseCount(2), 286);
    });

    test('page lookups', () {
      expect(getPageNumber(2, 255), 42);
      expect(getPageNumber(1, 1), 1);
      expect(getPageNumber(114, 6), 604);
      expect(getVerseCountByPage(1), 7);
      expect(getSurahCountByPage(2), 1);
      expect(getPageData(42), isNotEmpty);
    });

    test('juz and quarters', () {
      expect(getJuzNumber(2, 255), 3);
      expect(getJuzNumber(1, 1), 1);
      expect(getQuarterNumber(2, 26), 2);
      expect(getHizbTextByPage(1), 'الحزب ١');
      expect(getCurrentHizbTextForPage(42), isNotEmpty);
    });

    test('bounds checking', () {
      expect(() => getSurahName(0), throwsArgumentError);
      expect(() => getSurahName(115), throwsArgumentError);
      expect(() => getPageData(0), throwsArgumentError);
      expect(() => getPageData(605), throwsArgumentError);
    });
  });

  group('verse helpers', () {
    test('getVerse', () {
      expect(normalizeArabicText(getVerse(1, 2)), contains('الحمد'));
      expect(
        normalizeArabicText(getVerse(2, 255)),
        contains('الحي القيوم'),
      );
      expect(
        getVerse(2, 255, verseEndSymbol: true),
        contains('۝٢٥٥'),
      );
    });

    test('end symbol', () {
      expect(getVerseEndSymbol(255), '۝٢٥٥');
      expect(getVerseEndSymbol(255, arabicNumeral: false), '۝255');
    });

    test('qcf glyphs', () {
      final glyph = getAyaNoQCF(2, 255);
      expect(glyph.length, 1);
      // The cached lookup returns the same value.
      expect(getAyaNoQCF(2, 255), glyph);
      expect(getAyaNoQCFLite(2, 255), isNotEmpty);
    });
  });

  group('page files (loaded on demand)', () {
    test('page 1 builds its tables', () async {
      final data = await QuranRepository.instance.pageAt(1);
      expect(data.page.pageNumber, 1);
      expect(data.page.numberOfNewSurahs, 1);
      expect(data.page.ayahs.length, 7);
      expect(data.page.lines, isNotEmpty);
      expect(data.wordOffsets, isNotEmpty);
      expect(data.parsedLines, isNotEmpty);
      expect(data.parsedLines[0]!.first.words, isNotEmpty);
    });

    test('page 42 carries ayat al-kursi and continuous word indices', () async {
      final data = await QuranRepository.instance.pageAt(42);
      final offsets = data.wordOffsets;
      // Ayah 2:255 spans several lines of page 42; the running word offset
      // of its later segments is above zero.
      var sawContinuation = false;
      for (final line in offsets.values) {
        final offset = line['2-255'];
        if (offset != null && offset > 0) sawContinuation = true;
      }
      expect(sawContinuation, isTrue);
    });

    test('page tables are cached and bounded', () async {
      final repository = QuranRepository.instance;
      final first = await repository.pageAt(100);
      expect(identical(await repository.pageAt(100), first), isTrue);

      for (var p = 200; p < 200 + QuranRepository.maxCachedPages + 10; p++) {
        await repository.pageAt(p);
      }
      expect(repository.cachedPageCount,
          lessThanOrEqualTo(QuranRepository.maxCachedPages + 5));
    });

    test('every page file decodes and builds non-empty lines', () {
      final repository = QuranRepository.instance;
      for (var p = 1; p <= totalPagesCount; p++) {
        final layout = decodeGzJson(QuranRepository.pageAsset(p));
        final data = buildQuranPageData(
          pageNumber: p,
          layout: layout,
          verseLookup: repository.verseAt,
          glyphLookup: (s, a) => getAyaNoQCF(s, a),
        );
        expect(data.page.lines, isNotEmpty, reason: 'page $p');
      }
    });

    test('surah headers are found where surahs start', () async {
      final page2 = await QuranRepository.instance.pageAt(2);
      expect(page2.headerLineIndices, isNotEmpty);
      final page604 = await QuranRepository.instance.pageAt(604);
      // Surahs 112, 113 and 114 all start on the last page.
      expect(page604.page.numberOfNewSurahs, 3);
      expect(page604.headerLineIndices.length, 3);
    });
  });

  group('search fold (quran-engine conformance)', () {
    test('matches every shared conformance vector', () {
      final fixture = jsonDecode(
        File('test/fixtures/search_fold.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      for (final vector in fixture['vectors'] as List<dynamic>) {
        final v = vector as Map<String, dynamic>;
        final input = v['input'] as String;
        expect(SearchFold.searchKey(input), v['search_key'],
            reason: 'searchKey: ${v['note']}');
        expect(SearchFold.matchFold(input), v['match_fold'],
            reason: 'matchFold: ${v['note']}');
        expect(SearchFold.looseKey(input), v['loose_key'],
            reason: 'looseKey: ${v['note']}');
      }
    });

    test('both spellings of الرحمن reach the same ayahs', () {
      final strict = searchWords('الرحمن', limit: 1000);
      final viaAlif = searchWords('الرحمان', limit: 1000);
      expect(strict['occurences'], greaterThan(0));
      expect(strict['loose'], isFalse);
      // The typed الرحمان only matches through the flagged loose fallback.
      expect(viaAlif['loose'], isTrue);
      // The loose fold also folds bare alifs, so it reaches every strict hit
      // (and may reach more, e.g. الرحمان with a bare alif).
      expect(viaAlif['occurences'],
          greaterThanOrEqualTo(strict['occurences'] as int));
      String key(Map<String, dynamic> h) => '${h['sora']}:${h['aya_no']}';
      final looseKeys = (viaAlif['result'] as List<dynamic>)
          .map((h) => key(h as Map<String, dynamic>))
          .toSet();
      for (final h in strict['result'] as List<dynamic>) {
        expect(looseKeys, contains(key(h as Map<String, dynamic>)));
      }
    });
  });

  group('normalization & search', () {
    test('normalizers', () {
      expect(normalizeArabicText('الرَّحْمَٰنِ'), 'الرحمن');
      expect(removeDiacritics('بِسْمِ'), 'بسم');
      expect(normalise('ٱلرَّحْمَٰنِ'), contains('رحمن'));
    });

    test('searchWords finds ayat al-kursi', () {
      final results = searchWords('الحي القيوم');
      expect(results['occurences'], greaterThan(0));
      final first = (results['result'] as List).first as Map;
      expect(first['sora'], 2);
      expect(first['aya_no'], 255);
    });

    test('searchWords handles spaces and limit', () {
      final results = searchWords('وتلك حدود', limit: 3);
      expect((results['result'] as List).length, lessThanOrEqualTo(3));
      expect(results['occurences'], greaterThan(0));
    });

    test('empty query', () {
      expect(searchWords('')['occurences'], 0);
    });
  });

  group('gap-aware hit testing (quran-engine)', () {
    // One band, three RTL words in reading order: A right, B middle, C left.
    final band = LineBand(top: 0, bottom: 10, words: const [
      WordBox(left: 80, right: 100, key: '1:1:0'), // A (first in reading order)
      WordBox(left: 50, right: 70, key: '1:1:1'), // B
      WordBox(left: 20, right: 40, key: '1:1:2'), // C
    ]);

    test('exact ink wins', () {
      expect(QuranHitTest.gapAwareHit([band], 90, 5), '1:1:0');
      expect(QuranHitTest.gapAwareHit([band], 55, 5), '1:1:1');
    });

    test('the gap splits 60/40 towards the preceding word', () {
      // Gap between A (left edge 80) and B (right edge 70): width 10.
      // The 60% share of A reaches down to x = 80 - 6 = 74.
      expect(QuranHitTest.gapAwareHit([band], 76, 5), '1:1:0');
      expect(QuranHitTest.gapAwareHit([band], 72, 5), '1:1:1');
    });

    test('margins belong to the outermost words', () {
      expect(QuranHitTest.gapAwareHit([band], 120, 5), '1:1:0');
      expect(QuranHitTest.gapAwareHit([band], 0, 5), '1:1:2');
    });

    test('off the band, the nearest line answers', () {
      final other = LineBand(top: 20, bottom: 30, words: const [
        WordBox(left: 80, right: 100, key: '1:2:0'),
      ]);
      expect(QuranHitTest.gapAwareHit([band, other], 90, 15), '1:1:0');
      expect(QuranHitTest.gapAwareHit([band, other], 90, 25), '1:2:0');
    });
  });

  group('layered style stack (quran-engine)', () {
    test('higher layers win; handles undo exactly their rule', () {
      final engine = StyleEngine();
      engine.addRule(const StyleRule(
        target: StyleTarget(surah: 2),
        layer: StyleLayer.theme,
        textColor: Color(0xFF111111),
      ));
      final highlight = engine.addRule(const StyleRule(
        target: StyleTarget.ayah(2, 255),
        layer: StyleLayer.highlight,
        textColor: Color(0xFF222222),
        backgroundColor: Color(0xFF333333),
      ));

      var resolved = engine.resolve(surah: 2, ayah: 255, wordIndex: 0);
      expect(resolved.textColor, const Color(0xFF222222));

      // Removing the handle falls back to the theme layer.
      expect(engine.remove(highlight), isTrue);
      resolved = engine.resolve(surah: 2, ayah: 255, wordIndex: 0);
      expect(resolved.textColor, const Color(0xFF111111));
      expect(resolved.backgroundColor, isNull);
    });

    test('specific selectors beat generic ones inside a layer', () {
      final engine = StyleEngine();
      engine.addRule(const StyleRule(
        target: StyleTarget(surah: 2),
        layer: StyleLayer.highlight,
        textColor: Color(0xFF111111),
      ));
      engine.addRule(const StyleRule(
        target: StyleTarget.word(2, 255, 3),
        layer: StyleLayer.highlight,
        textColor: Color(0xFF444444),
      ));

      expect(engine.resolve(surah: 2, ayah: 255, wordIndex: 3).textColor,
          const Color(0xFF444444));
      expect(engine.resolve(surah: 2, ayah: 255, wordIndex: 0).textColor,
          const Color(0xFF111111));
    });

    test('an ayah background is a band, not a per-word background', () {
      final engine = StyleEngine();
      engine.addRule(const StyleRule(
        target: StyleTarget.ayah(2, 255),
        layer: StyleLayer.highlight,
        backgroundColor: Color(0xFF333333),
      ));

      expect(engine.resolve(surah: 2, ayah: 255).backgroundColor,
          const Color(0xFF333333));
      expect(engine.resolve(surah: 2, ayah: 255, wordIndex: 0).backgroundColor,
          isNull);
    });

    test('revision changes on add and remove', () {
      final engine = StyleEngine();
      final before = engine.revision;
      final handle = engine.addRule(const StyleRule(
        target: StyleTarget.ayah(1, 1),
        layer: StyleLayer.selection,
        backgroundColor: Color(0xFF000000),
      ));
      expect(engine.revision, greaterThan(before));
      engine.remove(handle);
      expect(engine.revision, greaterThan(before + 1));
    });
  });
}
