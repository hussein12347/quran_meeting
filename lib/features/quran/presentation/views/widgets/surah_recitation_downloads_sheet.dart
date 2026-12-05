import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/features/quran/data/services/quran_reciter_service.dart';
import 'package:quran_meeting/features/quran/presentation/views/widgets/natlu_mushaf_frame.dart';

/// Opens a clean bottom sheet where the user can download or manage
/// offline Surah recitations for the active [QuranReciterService] reciter.
Future<void> showSurahRecitationDownloadsSheet(
  BuildContext context, {
  required QuranReciterService reciterService,
  required int currentSurah,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _SurahRecitationDownloadsSheet(
      reciter: reciterService,
      currentSurah: currentSurah,
    ),
  );
}

class _SurahRecitationDownloadsSheet extends StatefulWidget {
  const _SurahRecitationDownloadsSheet({
    required this.reciter,
    required this.currentSurah,
  });

  final QuranReciterService reciter;
  final int currentSurah;

  @override
  State<_SurahRecitationDownloadsSheet> createState() =>
      _SurahRecitationDownloadsSheetState();
}

class _SurahRecitationDownloadsSheetState
    extends State<_SurahRecitationDownloadsSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.reciter,
      builder: (context, _) {
        final filtered = List<int>.generate(totalSurahCount, (i) => i + 1)
            .where((s) {
              if (_query.trim().isEmpty) return true;
              final name = getSurahNameArabic(s);
              return name.contains(_query.trim()) ||
                  s.toString() == _query.trim();
            })
            .toList();

        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.download_for_offline_rounded,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'تنزيل تلاوة السور',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'القارئ: ${widget.reciter.selectedReciter.nameAr} • ${widget.reciter.downloadedCountForCurrentReciter()} سورة محملة',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'ابحث عن سورة لتحميلها...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final surah = filtered[idx];
                      final isDownloaded =
                          widget.reciter.isSurahDownloaded(surah);
                      final isDownloading =
                          widget.reciter.isDownloadingSurah(surah);
                      final progress =
                          widget.reciter.downloadProgressFor(surah) ?? 0.0;
                      final isCurrent = surah == widget.currentSurah;

                      return Container(
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? colorScheme.primary.withValues(alpha: 0.08)
                              : colorScheme.surfaceContainerHighest.withValues(
                                  alpha: 0.35,
                                ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isCurrent
                                ? colorScheme.primary.withValues(alpha: 0.45)
                                : colorScheme.outlineVariant.withValues(
                                    alpha: 0.3,
                                  ),
                          ),
                        ),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          leading: CircleAvatar(
                            radius: 17,
                            backgroundColor:
                                colorScheme.primary.withValues(alpha: 0.14),
                            child: Text(
                              NatluMushafTheme.toArabicDigits(surah),
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          title: Row(
                            children: [
                              Text(
                                'سورة ${getSurahNameArabic(surah)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (isCurrent) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'الحالية',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: isDownloading
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: LinearProgressIndicator(
                                    value: progress > 0 ? progress : null,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                )
                              : Text(
                                  '${NatluMushafTheme.toArabicDigits(getVerseCount(surah))} آية'
                                  '${isDownloaded ? ' • متوفرة بدون إنترنت' : ''}',
                                  style: theme.textTheme.bodySmall,
                                ),
                          trailing: isDownloading
                              ? IconButton(
                                  tooltip: 'إلغاء التحميل',
                                  onPressed: () =>
                                      widget.reciter.cancelDownload(surah),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    color: Colors.redAccent,
                                  ),
                                )
                              : isDownloaded
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.check_circle_rounded,
                                      color: Colors.green.shade600,
                                      size: 20,
                                    ),
                                    IconButton(
                                      tooltip: 'حذف التلاوة المحملة',
                                      onPressed: () => unawaited(
                                        widget.reciter.deleteSurahAudio(surah),
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 20,
                                      ),
                                    ),
                                  ],
                                )
                              : FilledButton.tonalIcon(
                                  onPressed: () => unawaited(
                                    widget.reciter.downloadSurah(surah),
                                  ),
                                  icon: const Icon(
                                    Icons.download_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('تنزيل'),
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

