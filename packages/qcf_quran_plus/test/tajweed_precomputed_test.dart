import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

Map<String, dynamic> _table() => jsonDecode(utf8.decode(
        gzip.decode(File('assets/data/tajweed.json.gz').readAsBytesSync())))
    as Map<String, dynamic>;

List _verses() => jsonDecode(utf8.decode(
    gzip.decode(File('assets/data/verses.json.gz').readAsBytesSync()))) as List;

void main() {
  test('precomputed spans cover every ayah and fit its text', () {
    final tj = _table();
    final a = tj['a'] as Map<String, dynamic>;
    final names = (tj['rules'] as List).cast<String>();
    expect(a.length, 6236);
    for (final e in _verses()) {
      final m = e as Map;
      final key = '${m['sora']}:${m['aya_no']}';
      final text = splitAyahWords(m['aya_text'].toString()).join(' ');
      final flat = (a[key] as List).cast<int>();
      expect(flat[0], text.length, reason: key);
      expect((flat.length - 1) % 3, 0, reason: key);
      var last = 0;
      for (var k = 1; k < flat.length; k += 3) {
        expect(flat[k] >= last && flat[k + 1] > flat[k], isTrue, reason: key);
        expect(flat[k + 1] <= text.length, isTrue, reason: key);
        expect(flat[k + 2] < names.length, isTrue, reason: key);
        last = flat[k + 1];
      }
    }
  });

  test('rulings of quran-tajweed land on the right letters', () {
    TajweedInk.loadPrecomputed(_table());
    TajweedSettings.instance.reset();
    addTearDown(TajweedSettings.instance.reset);
    final byKey = {
      for (final e in _verses())
        '${(e as Map)['sora']}:${e['aya_no']}': e['aya_text'].toString()
    };
    List<String> coloured(int s, int a) {
      final t = TajweedInk.analyse(byKey['$s:$a']!, surah: s, ayah: a);
      return [
        for (var w = 0; w < t.words.length; w++)
          for (final r in t.letterRules[w]) r?.name ?? '-'
      ];
    }

    // «قَالُوٓاْ إِنَّ»: the waw is madd munfasil, not lazim
    expect(coloured(2, 11), contains('maddMunfasil'));
    expect(coloured(2, 11), isNot(contains('maddLazim')));
    // «عَذَابِ» at the end of 2:165: qalqalah at the stop
    expect(coloured(2, 165).where((r) => r == 'qalqala'), isNotEmpty);
    // «مِن رَّبِّهِمْ» (2:5): idgham without ghunnah
    expect(coloured(2, 5), contains('idghamNoGhunna'));
  });
}
