// Builds assets/data/tajweed.json.gz: the tajweed spans of all 6236 ayahs,
// computed once so the reader does not run the annotator while paging.
//
//   flutter test tool/gen_tajweed.dart
//
// Format: {"v":1,"rules":[rule names],"a":{"s:a":[len,start,end,rule,...]}},
// positions on the ayah's words joined by one space (splitAyahWords), with
// natural madd off (the default; the reader falls back to the annotator when it is on).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcf_quran_plus/src/tajweed/tajweed_annotator.dart';
import 'package:qcf_quran_plus/src/tajweed/tajweed_rule.dart';
import 'package:qcf_quran_plus/src/tajweed/tajweed_words.dart';

void main() {
  test('generate tajweed asset', () {
    final verses = jsonDecode(utf8.decode(
            gzip.decode(File('assets/data/verses.json.gz').readAsBytesSync())))
        as List;
    final ruleIndex = {
      for (final r in TajweedRule.values) r: TajweedRule.values.indexOf(r)
    };
    final out = <String, List<int>>{};
    for (final e in verses) {
      final m = e as Map;
      final s = (m['sora'] as num).toInt();
      final a = (m['aya_no'] as num).toInt();
      final text = splitAyahWords(m['aya_text'].toString()).join(' ');
      final spans = TajweedAnnotator.annotate(text, includeNaturalMadd: false);
      final flat = <int>[text.length];
      for (final sp in spans) {
        flat..add(sp.start)..add(sp.end)..add(ruleIndex[sp.rule]!);
      }
      out['$s:$a'] = flat;
    }
    final json = jsonEncode({
      'v': 1,
      'rules': [for (final r in TajweedRule.values) r.name],
      'a': out,
    });
    File('assets/data/tajweed.json.gz')
        .writeAsBytesSync(gzip.encode(utf8.encode(json)));
    // ignore: avoid_print
    print('ayahs=${out.length} json=${json.length} bytes');
  });
}
