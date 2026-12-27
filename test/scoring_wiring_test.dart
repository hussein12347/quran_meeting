import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quran_tarteel/quran_tarteel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:the_great_quran/engine/recitation_engine.dart';

/// Primary engine with its real reference data and real scorer. Only the
/// speech model is faked: it "hears" the reference phonemes of real ayahs.
void main() {
  late QuranRepository primaryRepo;

  setUpAll(() {
    primaryRepo = QuranRepository()
      ..loadJsonString(
        _asset('quran_tarteel', 'assets/words_phonemes.json'),
      );
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('screen and Primary number the words of every ayah alike', () {
    final screen = jsonDecode(
      File('assets/quran_words.json').readAsStringSync(),
    ) as Map<String, dynamic>;

    var ayahs = 0;
    for (var surah = 1; surah <= 114; surah++) {
      final verses = primaryRepo.getSurah(surah);
      for (var i = 0; i < verses.length; i++) {
        final key = '$surah:${i + 1}';
        final count = verses[i].wordCount;
        expect((screen[key] as List).length, count, reason: key);
        ayahs++;
      }
    }
    expect(ayahs, 6236);
  });

  group('Primary', () {
    Future<_PrimaryTake> begin(
      int surah,
      int ayah, {
      TajweedConfig tajweed = _tashkeelOnly,
    }) async {
      final session = _Session();
      final engine = TarteelRecitationEngine(
        repository: primaryRepo,
        apiKey: 'qlk_v1_test',
        initialConfig: TrackerConfig(tajweed: tajweed),
        initialTajweed: true,
        ignoreSearchPrefixes: const ['ءaعuuذuبiلaaهiمiنaشaيطaaنiرaجiiم'],
        sdk: AppSdkRunner(
          apiKey: 'qlk_v1_test',
          clientFactory: (_, _) async => _Client(_Model(session)),
        ),
      );
      addTearDown(engine.destroyAsync);
      final take = _PrimaryTake(engine, session);
      await engine.initialize();
      await engine.prepareTracker(
        surah: surah,
        ayah: ayah,
        config: TrackerConfig(
          matchingStrictness: MatchingStrictness.strict,
          enableAutoReanchor: true,
          reanchor: const ReanchorPolicy(allowBackward: false),
          tajweed: tajweed,
        ),
        isTajweed: true,
      );
      engine.setTarget(surah: surah, ayah: ayah);
      engine.transcribe(Int16List(1600));
      await _until(() => session.isHeard);
      return take;
    }

    test('scores the last word when the user stops right after it', () async {
      for (final (surah, ayah) in [(1, 7), (2, 2), (55, 1), (112, 1), (114, 1)]) {
        final words = primaryRepo.getVerse(surah, ayah).phonemeWords;
        final tokens = _tokens(words);
        final take = await begin(surah, ayah);
        for (var n = 2; n < tokens.length; n += 2) {
          take.session.hear(tokens.take(n).toList());
        }
        await _settle();
        expect(take.words.length, lessThan(words.length));

        take.session.whole = tokens;
        await take.engine.finishTake();
        await _until(() => take.words.length == words.length);
        expect(take.words, [
          for (var w = 0; w < words.length; w++) (surah, ayah, w),
        ]);
        expect(take.verdicts.toSet(), {WordEvaluationVerdict.correct});
        expect(take.errors, isEmpty);
        if (words.length > 1) {
          expect(take.session.log, ['report $surah:$ayah-$ayah', 'finish']);
        }
      }
    });

    test('hands-free finds the ayah and scores it from its first word', () async {
      final talk = _tokens(primaryRepo.getVerse(36, 40).phonemeWords);
      final opening = [
        ..._tokens(['ءaعuuذuبiلaaهiمiنaشaيطaaنiرaجiiم']),
        ..._tokens(primaryRepo.getVerse(1, 1).phonemeWords),
      ];
      for (final before in [<String>[], opening, talk]) {
        final take = await begin(2, 1);
        final anchors = <PageAnchorEvent>[];
        take.engine.onPageAnchored.listen(anchors.add);
        take.engine.armPageAnchor(
          const PageAnchorScope(
            pageNumber: 604,
            ayahs: {
              (112, 1), (112, 2), (112, 3), (112, 4), //
              (113, 1), (113, 2), (113, 3), (113, 4), (113, 5),
            },
          ),
        );
        final said = [
          ...before,
          ..._tokens(primaryRepo.getVerse(113, 1).phonemeWords),
          ..._tokens(primaryRepo.getVerse(113, 2).phonemeWords),
          ..._tokens(primaryRepo.getVerse(113, 3).phonemeWords),
        ];
        for (var n = 2; n < said.length; n += 2) {
          take.session.hear(said.take(n).toList());
        }
        take.session.hear(said);
        await _until(() => take.words.contains((113, 2, 0)));
        await _settle();
        expect(
          anchors.single,
          (surah: 113, ayah: 1, wordInAyah: 0),
          reason: 'after $before',
        );
        expect(take.words.first, (113, 1, 0));
        expect(
          take.verdicts.toSet(),
          {WordEvaluationVerdict.correct},
          reason: 'after $before: ${take.verdicts}',
        );
        expect(take.engine.isPageAnchorArmed, isFalse);
      }
    });

    test('a new take hears nothing of the finished one', () async {
      final tokens = _tokens(primaryRepo.getVerse(2, 2).phonemeWords);
      final take = await begin(2, 2);
      take.session.hear(tokens.take(tokens.length - 2).toList());
      await _settle();
      final before = take.words.length;

      take.session
        ..whole = tokens
        ..finishGate = Completer<void>();
      final finished = take.engine.finishTake();
      await _until(() => take.session.log.contains('finish'));
      take.engine.setTarget(surah: 3, ayah: 1);
      take.session.finishGate!.complete();
      await finished;
      await _settle();
      expect(take.words.length, before);
    });

    test('Qalqalah without a threshold is left out, not a failure', () async {
      final words = primaryRepo.getVerse(112, 1).phonemeWords;
      final take = await begin(112, 1, tajweed: const TajweedConfig());
      take.session.whole = _tokens(words);
      take.session.hear(_tokens(words));
      await take.engine.finishTake();
      await _until(() => take.words.length == words.length);
      await _settle();
      expect(take.errors, isEmpty);
      expect(take.rules, isNot(contains(TajweedRuleType.qalqalah)));
    });

    test('Qalqalah uses the threshold of the model once it is known', () {
      const wanted = TajweedConfig(checkQalqalah: true);
      final known = TarteelRecitationEngine.resolveTajweedConfig(wanted, 0.4);
      expect((known.checkQalqalah, known.qalqalahTau), (true, 0.4));
      expect(
        TarteelRecitationEngine.resolveTajweedConfig(wanted, null).checkQalqalah,
        isFalse,
      );
    });
  });
}

const _tashkeelOnly = TajweedConfig(
  checkMadd: false,
  checkGhunnah: false,
  checkShaddah: false,
  checkQalqalah: false,
  checkLetterSwap: false,
  checkPlainLetters: false,
);

String _asset(String package, String path) {
  final config = jsonDecode(
    File('.dart_tool/package_config.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final entry = (config['packages'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((p) => p['name'] == package);
  final root = File('.dart_tool/package_config.json')
      .absolute
      .uri
      .resolve('${entry['rootUri']}/');
  return File.fromUri(root.resolve(path)).readAsStringSync();
}

/// The Primary model writes a long vowel as one token.
List<String> _tokens(List<String> words) => [
      for (final m in RegExp('aa|ii|uu|.').allMatches(words.join())) m[0]!,
    ];

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 800));

Future<void> _until(bool Function() done) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsedMilliseconds > 5000) fail('Condition not reached.');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

abstract class _Take {
  final RecitationEngine engine;
  final words = <(int, int, int)>[];
  final verdicts = <WordEvaluationVerdict>[];
  final rules = <TajweedRuleType>{};
  final errors = <Object>[];

  _Take(this.engine) {
    engine.onEngineError.listen(errors.add);
    engine.onRecitationEvent.listen((e) {
      if (e is! WordJudged) return;
      words.add((e.surah, e.ayah, e.wordInAyah));
      verdicts.add(e.verdict);
      for (final error in e.tajweedErrors ?? const <ReciterError>[]) {
        final rule = error.expectedRule?.ruleType;
        if (rule != null) rules.add(rule);
      }
    });
  }
}

class _PrimaryTake extends _Take {
  final _Session session;
  _PrimaryTake(super.engine, this.session);
}

const _names = [
  '<blk>', '|', 'a', 'i', 'u', 'aa', 'ii', 'uu', //
  'ء', 'ب', 'ت', 'ث', 'ج', 'ح', 'خ', 'د', 'ذ', 'ر', 'ز', 'س', 'ش', 'ص', 'ض',
  'ط', 'ظ', 'ع', 'غ', 'ف', 'ق', 'ك', 'ل', 'م', 'ن', 'ه', 'و', 'ي', 'ں',
];

class _Vocab implements TajweedTokens {
  @override
  final List<String> names = _names;
  @override
  int get blank => 0;
  @override
  int? get wordBar => 1;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements TajweedSession {
  final _chunks = StreamController<TajweedChunk>.broadcast();
  final _events = StreamController<TajweedEvent>.broadcast();
  final log = <String>[];
  bool isHeard = false;
  List<String> whole = const [];
  Completer<void>? finishGate;
  int _index = 0;

  static TajweedDecoded _decoded(List<String> tokens, {required bool isFinal}) =>
      TajweedDecoded(
        tokens: [
          for (var i = 0; i < tokens.length; i++)
            TajweedToken(
              id: _names.indexOf(tokens[i]),
              name: tokens[i],
              firstMs: i * 120,
              peakMs: i * 120 + 40,
              lastMs: i * 120 + 80,
              confidence: 1,
            ),
        ],
        frames: const [],
        settled: tokens.length,
        isFinal: isFinal,
        wordBar: 1,
      );

  static TajweedHeads _heads(TajweedDecoded? decoded, int firstFrame) =>
      TajweedHeads(
        [
          for (final name in ['log_probs', 'attr_qalqalah'])
            TajweedHead(
              name: name,
              kind: TajweedHeadKind.values.first,
              frameMs: 40,
              frames: 8,
              classes: 3,
              values: Float32List(24),
            ),
        ],
        decoded,
        _names,
        0,
        firstFrame,
      );

  void hear(List<String> tokens) {
    final index = _index++;
    _chunks.add(
      TajweedChunk(
        index: index,
        startMs: index * 320,
        endMs: (index + 1) * 320,
        firstFrame: index * 8,
        backend: TajweedBackend(
          kind: TajweedBackendKind.values.first,
          name: 'cpu',
          stage: TajweedBackendStage.values.first,
        ),
        speech: true,
        heads: _heads(null, index * 8),
        decoded: _decoded(tokens, isFinal: false),
      ),
    );
  }

  @override
  Stream<TajweedChunk> get chunks => _chunks.stream;
  @override
  Stream<TajweedEvent> get events => _events.stream;
  @override
  Future<void> pushInt16(Int16List samples) async => isHeard = true;
  @override
  Future<void> reportRecited({
    required int surah,
    required int ayahFrom,
    required int ayahTo,
    TajweedRecitedOutcome? outcome,
    Map<int, TajweedRecitedOutcome> perAyah = const {},
  }) async =>
      log.add('report $surah:$ayahFrom-$ayahTo');
  @override
  Future<TajweedHeads> finish() async {
    log.add('finish');
    await finishGate?.future;
    return _heads(_decoded(whole, isFinal: true), 0);
  }

  @override
  Future<void> cancel() async {
    await _chunks.close();
    await _events.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Model implements TajweedModel {
  final TajweedSession _session;
  _Model(this._session);
  @override
  final TajweedTokens tokens = _Vocab();
  @override
  TajweedCalibration? get calibration => null;
  @override
  Future<TajweedSession> session({
    TajweedSessionOptions options = const TajweedSessionOptions(),
  }) async =>
      _session;
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements TajweedClient {
  final TajweedModel _model;
  _Client(this._model);
  @override
  Future<TajweedStorage> storage() async => _Storage();
  @override
  Future<TajweedModel> model({
    String? version,
    void Function(int done, int total)? onProgress,
  }) async =>
      _model;
  @override
  Future<void> prefetch({
    void Function(int done, int total)? onProgress,
  }) async {}
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage implements TajweedStorage {
  @override
  List<TajweedStoredModel> get models => [_Stored()];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Stored implements TajweedStoredModel {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
