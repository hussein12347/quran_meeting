// qcf_quran_plus demo: a mushaf reader showing vector pages, tajweed colours
// with a legend and per-rule switches, light/dark mode, and surah / juz / page
// navigation.
import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

void main() => runApp(const DemoApp());

class DemoApp extends StatefulWidget {
  const DemoApp({super.key});

  @override
  State<DemoApp> createState() => _DemoAppState();
}

class _DemoAppState extends State<DemoApp> {
  ThemeMode _mode = ThemeMode.light;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF1E8E6E);
    return MaterialApp(
      title: 'Quran Pro',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: ThemeData(
          useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.light),
      darkTheme: ThemeData(
          useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.dark),
      home: Splash(
        isDark: _mode == ThemeMode.dark,
        onToggleTheme: () => setState(() =>
            _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark),
      ),
    );
  }
}

class Splash extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;
  const Splash({super.key, required this.isDark, required this.onToggleTheme});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  double _progress = 0;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await QcfQuranPlus.init(onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (QcfQuranPlus.isReady) {
      return ReaderScreen(
          isDark: widget.isDark, onToggleTheme: widget.onToggleTheme);
    }
    return Scaffold(
      body: Center(
        child: _error != null
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$_error'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _load, child: const Text('Retry')),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('القرآن الكريم',
                    style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
                const SizedBox(height: 24),
                SizedBox(
                    width: 160,
                    child: LinearProgressIndicator(
                        value: _progress == 0 ? null : _progress)),
              ]),
      ),
    );
  }
}

class ReaderScreen extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;
  const ReaderScreen(
      {super.key, required this.isDark, required this.onToggleTheme});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final PageController _controller = PageController();
  int _page = 1;
  bool _tajweed = true;
  bool _bars = true;
  List<HighlightVerse> _highlights = [];
  List<WordHighlight> _wordHighlights = [];
  List<LetterHighlight> _letterHighlights = [];

  int get _surah => (getPageData(_page).first['surah'] as num).toInt();

  void _goTo(int page) {
    _controller.jumpToPage((page - 1).clamp(0, 603));
  }

  void _showLegend() {
    final dark = widget.isDark;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const _OfflineTile(),
            const Divider(),
            Text('Tajweed colours',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: TajweedSettings.instance,
              builder: (_, __) => Column(children: [
                SwitchListTile(
                  title: const Text('Natural madd'),
                  value: TajweedSettings.instance.includeNaturalMadd,
                  onChanged: TajweedSettings.instance.setIncludeNaturalMadd,
                ),
                SwitchListTile(
                  title: const Text('Tafkhim'),
                  value: TajweedSettings.instance.includeTafkhim,
                  onChanged: TajweedSettings.instance.setIncludeTafkhim,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                      onPressed: TajweedSettings.instance.reset,
                      child: const Text('Reset colours')),
                ),
              ]),
            ),
            const Divider(),
            TajweedLegend(
              isDark: dark,
              onRuleTap: (rule) {
                final s = TajweedSettings.instance;
                s.setEnabled(rule, !s.disabledRules.contains(rule));
              },
            ),
            const SizedBox(height: 8),
            Text('Tap a rule to switch it off or on.',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  void _showNavigator() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DefaultTabController(
        length: 3,
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.8,
          child: Column(children: [
            const TabBar(tabs: [
              Tab(text: 'Surah'),
              Tab(text: 'Juz'),
              Tab(text: 'Page'),
            ]),
            Expanded(
              child: TabBarView(children: [
                ListView.builder(
                  itemCount: 114,
                  itemBuilder: (context, i) {
                    final n = i + 1;
                    return ListTile(
                      leading: CircleAvatar(child: Text('$n')),
                      title: Text(getSurahNameArabic(n),
                          style: const TextStyle(fontSize: 20)),
                      subtitle: Text(
                          '${getSurahNameEnglish(n)} · ${getVerseCount(n)} ayahs · '
                          'p. ${getPageNumber(n, 1)}'),
                      onTap: () {
                        Navigator.pop(context);
                        _goTo(getPageNumber(n, 1));
                      },
                    );
                  },
                ),
                ListView.builder(
                  itemCount: 30,
                  itemBuilder: (context, i) {
                    final j = juz[i];
                    final first = (j['surahs'] as List).first as int;
                    final ayah = ((j['verses'] as Map)[first] as List).first as int;
                    final page = getPageNumber(first, ayah);
                    return ListTile(
                      leading: CircleAvatar(child: Text('${i + 1}')),
                      title: Text('Juz ${i + 1}'),
                      subtitle: Text(
                          '${getSurahNameArabic(first)} $ayah · p. $page'),
                      onTap: () {
                        Navigator.pop(context);
                        _goTo(page);
                      },
                    );
                  },
                ),
                _PageJump(
                  current: _page,
                  onGo: (p) {
                    Navigator.pop(context);
                    _goTo(p);
                  },
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDark;
    final bg = dark ? const Color(0xFF15130F) : const Color(0xFFFAF6EB);
    return Scaffold(
      backgroundColor: bg,
      appBar: _bars
          ? AppBar(
              title: Text(getSurahNameArabic(_surah),
                  style: const TextStyle(fontSize: 22)),
              actions: [
                IconButton(
                  tooltip: 'Surah / Juz / Page',
                  icon: const Icon(Icons.menu_book_outlined),
                  onPressed: _showNavigator,
                ),
                IconButton(
                  tooltip: 'Tajweed',
                  icon: Icon(Icons.color_lens,
                      color: _tajweed ? Colors.teal : null),
                  onPressed: () => setState(() => _tajweed = !_tajweed),
                ),
                IconButton(
                  tooltip: 'Legend and settings',
                  icon: const Icon(Icons.info_outline),
                  onPressed: _showLegend,
                ),
                IconButton(
                  tooltip: 'Light / dark',
                  icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
                  onPressed: widget.onToggleTheme,
                ),
              ],
            )
          : null,
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onDoubleTap: () => setState(() => _bars = !_bars),
          child: QuranPageView(
            key: ValueKey(dark),
            pageController: _controller,
            highlights: _highlights,
            wordHighlights: _wordHighlights,
            onWordTap: (s, a, w, text) => setState(() => _wordHighlights = [
                  WordHighlight(
                    surah: s,
                    verseNumber: a,
                    wordIndex: w,
                    backgroundColor: dark
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF0D9488),
                  ),
                ]),
            // Tap a letter to highlight just that letter (engine-style).
            letterHighlights: _letterHighlights,
            onLetterTap: (s, a, w, l, letter) => setState(() => _letterHighlights = [
                  LetterHighlight(
                    surah: s,
                    ayah: a,
                    wordIndex: w,
                    letterIndex: l,
                    color: dark
                        ? const Color(0xFFFF8A80)
                        : const Color(0xFFD02020),
                    backgroundColor: const Color(0x33FFC107),
                  ),
                ]),
            isDarkMode: dark,
            isTajweed: _tajweed,
            enableTwoPageLayout: false,
            pageBackgroundColor: bg,
            onPageChanged: (p) => setState(() => _page = p),
            onVerseTap: (s, a) => setState(() => _highlights = [
                  HighlightVerse(
                    surah: s,
                    verseNumber: a,
                    page: getPageNumber(s, a),
                    color: dark
                        ? const Color(0xFFEAB308)
                        : const Color(0xFFB45309),
                  ),
                ]),
            pageHeaderBuilder: (context, p) => Text(
              'Juz ${getJuzNumber((getPageData(p).first['surah'] as num).toInt(), (getPageData(p).first['start'] as num).toInt())}  ·  Page $p',
              style: TextStyle(
                  fontSize: 12,
                  color: dark ? Colors.white54 : Colors.black54),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _bars
          ? SizedBox(
              height: 56,
              child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(children: [
                Text('$_page', style: const TextStyle(fontSize: 12)),
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Slider(
                      min: 1,
                      max: 604,
                      value: _page.toDouble(),
                      onChanged: (v) => _goTo(v.round()),
                    ),
                  ),
                ),
                const Text('604', style: TextStyle(fontSize: 12)),
              ]),
            ))
          : null,
    );
  }
}

class _PageJump extends StatefulWidget {
  final int current;
  final void Function(int page) onGo;
  const _PageJump({required this.current, required this.onGo});

  @override
  State<_PageJump> createState() => _PageJumpState();
}

class _PageJumpState extends State<_PageJump> {
  late final TextEditingController _c =
      TextEditingController(text: '${widget.current}');

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        TextField(
          controller: _c,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Page (1 to 604)', border: OutlineInputBorder()),
          onSubmitted: (v) => _go(),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _go, child: const Text('Go')),
      ]),
    );
  }

  void _go() {
    final p = int.tryParse(_c.text);
    if (p != null && p >= 1 && p <= 604) widget.onGo(p);
  }
}


/// Downloads every page in the background, with progress and cancel.
class _OfflineTile extends StatefulWidget {
  const _OfflineTile();

  @override
  State<_OfflineTile> createState() => _OfflineTileState();
}

class _OfflineTileState extends State<_OfflineTile> {
  final store = PageInkStore.instance;
  int _done = 0;
  bool _busy = false;
  int _failed = 0;

  @override
  void initState() {
    super.initState();
    _busy = store.isDownloadingAll;
    store.availableOfflineCount().then((n) {
      if (mounted && !_busy) setState(() => _done = n);
    });
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _failed = 0;
    });
    final failed = await store.downloadAll(onProgress: (d, t) {
      if (mounted) setState(() => _done = d);
    });
    if (mounted) {
      setState(() {
        _busy = false;
        _failed = failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final complete = _done >= 604;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Offline', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(complete
          ? 'All 604 pages are available without internet.'
          : 'Download the whole mushaf (about 79 MB) so every page opens '
              'instantly and works offline.'),
      if (!PageInkStore.downloadAllKeepsFiles)
        Text('In the browser the files are kept by the browser cache.',
            style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      if (_busy || _done > 0 && !complete)
        LinearProgressIndicator(value: _done / 604),
      const SizedBox(height: 4),
      Text('$_done / 604 pages'
          '${_failed > 0 ? '  ($_failed failed, tap again to retry)' : ''}'),
      const SizedBox(height: 8),
      if (_busy)
        OutlinedButton.icon(
          onPressed: store.cancelDownloadAll,
          icon: const Icon(Icons.close),
          label: const Text('Cancel'),
        )
      else if (!complete)
        FilledButton.icon(
          onPressed: _start,
          icon: const Icon(Icons.download),
          label: const Text('Download all pages'),
        ),
    ]);
  }
}
