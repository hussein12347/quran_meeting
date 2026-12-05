import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/core/widgets/app_surface_card.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';
import 'package:quran_meeting/features/quran/data/services/quran_notes_store.dart';
import 'package:quran_meeting/features/quran/presentation/views/full_screen_mushaf_view.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/natlu_mushaf_frame.dart';

enum _QuranIndexTab { surahs, juzs, notes, bookmarks }

/// Home Quran tab: Surah/Juz index, Ayah search, Saved Notes & Bookmarks.
/// Tapping any item opens [FullScreenMushafView] in full screen.
class QuranHomeView extends StatefulWidget {
  const QuranHomeView({super.key});

  @override
  State<QuranHomeView> createState() => _QuranHomeViewState();
}

class _QuranHomeViewState extends State<QuranHomeView> {
  final QuranNotesStore _store = QuranNotesStore.instance;
  final TextEditingController _searchController = TextEditingController();

  _QuranIndexTab _activeTab = _QuranIndexTab.surahs;
  String _query = '';
  double _initProgress = 0;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    unawaited(
      _store.ensureQcfReady(
        onProgress: (p) {
          if (mounted) setState(() => _initProgress = p);
        },
      ),
    );
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _openFullScreenMushaf({required int page}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FullScreenMushafView(initialPage: page),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (!_store.isQcfReady) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                value: _initProgress > 0 && _initProgress < 1
                    ? _initProgress
                    : null,
              ),
              const SizedBox(height: 14),
              Text(
                'جاري تجهيز فهرس المصحف الشريف...',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
    }

    final lastPage = _store.lastReadPage;
    final lastSections = getPageData(lastPage);
    var lastSurah = 1;
    var lastAyah = 1;
    if (lastSections.isNotEmpty) {
      final first = lastSections.first as Map;
      lastSurah =
          (first['sora'] as num? ?? first['surah'] as num? ?? 1).toInt();
      lastAyah = (first['start'] as num? ?? 1).toInt();
    }
    final lastJuz = getJuzNumber(lastSurah, lastAyah);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: CustomScrollView(
            slivers: [
            // Search Bar
            SliverToBoxAdapter(
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _query = v.trim()),
                decoration: InputDecoration(
                  hintText: 'ابحث عن سورة أو آية في القرآن الكريم...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: theme.cardColor,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 14)),

            // If searching, show unified Surah + Ayah search results
            if (_query.isNotEmpty)
              ..._buildSearchResults(context)
            else ...[
              // Continue Reading Hero Card
              SliverToBoxAdapter(
                child: AppSurfaceCard(
                  onTap: () => _openFullScreenMushaf(page: lastPage),
                  backgroundColor: colorScheme.primary.withValues(alpha: 0.09),
                  borderColor: colorScheme.primary.withValues(alpha: 0.3),
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const AppSvgIcon(
                          AppIcons.quranLogo,
                          size: 28,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'متابعة القراءة',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'سورة ${getSurahNameArabic(lastSurah)}',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'صفحة ${NatluMushafTheme.toArabicDigits(lastPage)} • الجزء ${NatluMushafTheme.toArabicDigits(lastJuz > 0 ? lastJuz : 1)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurface.withValues(
                                  alpha: 0.68,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _openFullScreenMushaf(page: lastPage),
                        icon: const Icon(Icons.menu_book_rounded, size: 18),
                        label: const Text('فتح المصحف'),
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),

              // Segmented Index Tabs
              SliverToBoxAdapter(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _IndexTabChip(
                        label: 'السور (114)',
                        icon: Icons.format_list_numbered_rtl_rounded,
                        selected: _activeTab == _QuranIndexTab.surahs,
                        onTap: () =>
                            setState(() => _activeTab = _QuranIndexTab.surahs),
                      ),
                      const SizedBox(width: 8),
                      _IndexTabChip(
                        label: 'الأجزاء (30)',
                        icon: Icons.grid_view_rounded,
                        selected: _activeTab == _QuranIndexTab.juzs,
                        onTap: () =>
                            setState(() => _activeTab = _QuranIndexTab.juzs),
                      ),
                      const SizedBox(width: 8),
                      _IndexTabChip(
                        label: 'الملاحظات (${_store.notes.length})',
                        icon: Icons.sticky_note_2_outlined,
                        selected: _activeTab == _QuranIndexTab.notes,
                        onTap: () =>
                            setState(() => _activeTab = _QuranIndexTab.notes),
                      ),
                      const SizedBox(width: 8),
                      _IndexTabChip(
                        label: 'العلامات (${_store.bookmarkedPages.length})',
                        icon: Icons.bookmark_outline_rounded,
                        selected: _activeTab == _QuranIndexTab.bookmarks,
                        onTap: () => setState(
                          () => _activeTab = _QuranIndexTab.bookmarks,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 14)),

              // Active Tab Content
              switch (_activeTab) {
                _QuranIndexTab.surahs => _buildSurahsSliver(context),
                _QuranIndexTab.juzs => _buildJuzsSliver(context),
                _QuranIndexTab.notes => _buildNotesSliver(context),
                _QuranIndexTab.bookmarks => _buildBookmarksSliver(context),
              },
            ],
          ],
        ),
        ),
      ),
    );
  }

  List<Widget> _buildSearchResults(BuildContext context) {
    final theme = Theme.of(context);
    final qLower = _query.toLowerCase();
    final matchingSurahs = List.generate(totalSurahCount, (i) => i + 1).where((
      sNum,
    ) {
      final ar = getSurahNameArabic(sNum);
      final en = getSurahName(sNum).toLowerCase();
      return ar.contains(_query) || en.contains(qLower) || '$sNum' == _query;
    }).toList();

    final searchRes = searchWords(_query);
    final ayahHits = (searchRes['result'] as List?) ?? const [];

    if (matchingSurahs.isEmpty && ayahHits.isEmpty) {
      return [
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: Text('لا توجد نتائج مطابقة للبحث')),
        ),
      ];
    }

    return [
      if (matchingSurahs.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'السور المطابقة',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        SliverList.separated(
          itemCount: matchingSurahs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, idx) =>
              _SurahTile(surahNum: matchingSurahs[idx], onOpen: _openFullScreenMushaf),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
      if (ayahHits.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'الآيات (${ayahHits.length})',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        SliverList.separated(
          itemCount: ayahHits.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, idx) {
            final hit = ayahHits[idx] as Map;
            final sora = (hit['sora'] as num).toInt();
            final aya = (hit['aya_no'] as num).toInt();
            final text = hit['text']?.toString() ?? '';
            final page = getPageNumber(sora, aya);
            return AppSurfaceCard(
              onTap: () => _openFullScreenMushaf(page: page),
              padding: const EdgeInsets.all(14),
              borderRadius: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'سورة ${getSurahNameArabic(sora)} • آية $aya',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'صفحة $page',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            );
          },
        ),
      ],
    ];
  }

  Widget _buildSurahsSliver(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 900 ? 3 : (width >= 600 ? 2 : 1);

    if (crossAxisCount == 1) {
      return SliverList.separated(
        itemCount: totalSurahCount,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, idx) =>
            _SurahTile(surahNum: idx + 1, onOpen: _openFullScreenMushaf),
      );
    }

    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 82,
      ),
      itemCount: totalSurahCount,
      itemBuilder: (context, idx) =>
          _SurahTile(surahNum: idx + 1, onOpen: _openFullScreenMushaf),
    );
  }

  Widget _buildJuzsSliver(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 900 ? 4 : (width >= 600 ? 3 : 2);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 88,
      ),
      itemCount: totalJuzCount,
      itemBuilder: (context, idx) {
        final juzNum = idx + 1;
        final juzMap = juz[idx];
        final sora =
            (juzMap['sora'] as num? ?? juzMap['surah'] as num? ?? 1).toInt();
        final aya = (juzMap['aya'] as num? ?? juzMap['ayah'] as num? ?? 1)
            .toInt();
        final page = getPageNumber(sora, aya);

        return AppSurfaceCard(
          onTap: () => _openFullScreenMushaf(page: page),
          padding: const EdgeInsets.all(14),
          borderRadius: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'الجزء ${NatluMushafTheme.toArabicDigits(juzNum)}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'سورة ${getSurahNameArabic(sora)} • ص $page',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNotesSliver(BuildContext context) {
    final notes = _store.notes;
    if (notes.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Text('لا توجد ملاحظات محفوظة بعد — اضغط على أي آية أو كلمة لإضافة ملاحظة'),
        ),
      );
    }

    return SliverList.separated(
      itemCount: notes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, idx) {
        final n = notes[idx];
        return _NoteTile(
          note: n,
          onTap: () => _openFullScreenMushaf(page: n.page),
          onDelete: () => _store.deleteNote(n.id),
        );
      },
    );
  }

  Widget _buildBookmarksSliver(BuildContext context) {
    final pages = _store.bookmarkedPages.toList()..sort();
    if (pages.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: Text('لا توجد علامات مرجعية محفوظة')),
      );
    }

    return SliverList.separated(
      itemCount: pages.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final page = pages[idx];
        final sections = getPageData(page);
        var sora = 1;
        if (sections.isNotEmpty) {
          final first = sections.first as Map;
          sora = (first['sora'] as num? ?? first['surah'] as num? ?? 1).toInt();
        }
        return AppSurfaceCard(
          onTap: () => _openFullScreenMushaf(page: page),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          borderRadius: 16,
          child: Row(
            children: [
              Icon(
                Icons.bookmark_rounded,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'صفحة ${NatluMushafTheme.toArabicDigits(page)} • سورة ${getSurahNameArabic(sora)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => _store.toggleBookmark(page),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _IndexTabChip extends StatelessWidget {
  const _IndexTabChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 17,
        color: selected ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: selected ? colorScheme.onPrimary : colorScheme.onSurface,
        ),
      ),
      selected: selected,
      selectedColor: colorScheme.primary,
      onSelected: (_) => onTap(),
    );
  }
}

class _SurahTile extends StatelessWidget {
  const _SurahTile({required this.surahNum, required this.onOpen});

  final int surahNum;
  final void Function({required int page}) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final page = getPageNumber(surahNum, 1);
    final place = getPlaceOfRevelation(surahNum) == 'Makkah' ? 'مكية' : 'مدنية';

    return AppSurfaceCard(
      onTap: () => onOpen(page: page),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 16,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Center(
              child: Text(
                NatluMushafTheme.toArabicDigits(surahNum),
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'سورة ${getSurahNameArabic(surahNum)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$place • ${getVerseCount(surahNum)} آية',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          ),
          Text(
            'ص $page',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({
    required this.note,
    required this.onTap,
    required this.onDelete,
  });

  final QuranNoteModel note;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurfaceCard(
      onTap: onTap,
      borderColor: note.color.withValues(alpha: 0.45),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 16,
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: note.color,
            radius: 15,
            child: Icon(
              note.isFromTeacher
                  ? Icons.school_rounded
                  : Icons.edit_note_rounded,
              size: 16,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'سورة ${getSurahNameArabic(note.surah)} • آية ${note.ayah}'
                  '${note.isWord && note.wordText != null ? " (${note.wordText})" : ""}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  note.noteText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
