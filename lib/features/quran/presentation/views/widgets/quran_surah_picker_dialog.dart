import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

/// Shows a searchable Surah / Page picker dialog and returns the chosen 1-based page.
Future<int?> showQuranSurahPagePicker(
  BuildContext context, {
  required int currentPage,
}) async {
  return showDialog<int>(
    context: context,
    builder: (ctx) => _SurahPagePickerDialog(currentPage: currentPage),
  );
}

class _SurahPagePickerDialog extends StatefulWidget {
  const _SurahPagePickerDialog({required this.currentPage});

  final int currentPage;

  @override
  State<_SurahPagePickerDialog> createState() => _SurahPagePickerDialogState();
}

class _SurahPagePickerDialogState extends State<_SurahPagePickerDialog> {
  final _searchController = TextEditingController();
  late final TextEditingController _pageController;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _pageController = TextEditingController(text: '${widget.currentPage}');
  }

  @override
  void dispose() {
    _searchController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surahs = List.generate(totalSurahCount, (i) => i + 1).where((surahNum) {
      if (_query.isEmpty) return true;
      final q = _query.trim().toLowerCase();
      final ar = getSurahNameArabic(surahNum);
      final en = getSurahName(surahNum).toLowerCase();
      return ar.contains(q) || en.contains(q) || '$surahNum' == q;
    }).toList();

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('الانتقال إلى سورة أو صفحة'),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _pageController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'رقم الصفحة (1 - $totalPagesCount)',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    final p = int.tryParse(_pageController.text.trim());
                    if (p != null && p >= 1 && p <= totalPagesCount) {
                      Navigator.pop(context, p);
                    }
                  },
                  child: const Text('انتقال'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'ابحث باسم السورة أو رقمها...',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: surahs.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, idx) {
                  final surahNum = surahs[idx];
                  final page = getPageNumber(surahNum, 1);
                  return ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor:
                          theme.colorScheme.primary.withValues(alpha: 0.12),
                      child: Text(
                        '$surahNum',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    title: Text(
                      'سورة ${getSurahNameArabic(surahNum)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${getSurahName(surahNum)} • ${getVerseCount(surahNum)} آية',
                    ),
                    trailing: Text(
                      'ص $page',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, page),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
      ],
    );
  }
}
