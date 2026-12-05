import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:share_plus/share_plus.dart';

/// Natlu-style Ayah Action & Tafsir Bottom Sheet (Play, Recite, Note, Copy, Share, Tafsir Muyassar).
Future<void> showAyahActionsSheet(
  BuildContext context, {
  required int surah,
  required int ayah,
  required VoidCallback onPlayFromHere,
  VoidCallback? onReciteFromHere,
  required VoidCallback onAddNote,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _AyahActionsSheet(
      surah: surah,
      ayah: ayah,
      onPlayFromHere: () {
        Navigator.pop(ctx);
        onPlayFromHere();
      },
      onReciteFromHere: onReciteFromHere == null
          ? null
          : () {
              Navigator.pop(ctx);
              onReciteFromHere();
            },
      onAddNote: () {
        Navigator.pop(ctx);
        onAddNote();
      },
    ),
  );
}

class _AyahActionsSheet extends StatefulWidget {
  const _AyahActionsSheet({
    required this.surah,
    required this.ayah,
    required this.onPlayFromHere,
    this.onReciteFromHere,
    required this.onAddNote,
  });

  final int surah;
  final int ayah;
  final VoidCallback onPlayFromHere;
  final VoidCallback? onReciteFromHere;
  final VoidCallback onAddNote;

  @override
  State<_AyahActionsSheet> createState() => _AyahActionsSheetState();
}

class _AyahActionsSheetState extends State<_AyahActionsSheet> {
  static final Map<String, String> _tafsirCache = {};
  String? _tafsir;
  bool _loadingTafsir = true;

  @override
  void initState() {
    super.initState();
    final key = '${widget.surah}:${widget.ayah}';
    final cached = _tafsirCache[key];
    if (cached != null) {
      _tafsir = cached;
      _loadingTafsir = false;
    } else {
      _fetchTafsir(key);
    }
  }

  Future<void> _fetchTafsir(String key) async {
    try {
      final res = await http
          .get(
            Uri.parse(
              'https://api.alquran.cloud/v1/ayah/${widget.surah}:${widget.ayah}/ar.muyassar',
            ),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final text = decoded['data']?['text']?.toString();
        if (text != null && text.isNotEmpty) {
          _tafsirCache[key] = text;
          if (mounted) {
            setState(() {
              _tafsir = text;
              _loadingTafsir = false;
            });
          }
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _loadingTafsir = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final surahName = getSurahNameArabic(widget.surah);
    final verseText = getVerse(widget.surah, widget.ayah);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'سورة $surahName • الآية ${widget.ayah}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.4,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    verseText,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 19,
                      height: 1.7,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: widget.onPlayFromHere,
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('تشغيل التلاوة'),
                    ),
                    if (widget.onReciteFromHere != null)
                      FilledButton.tonalIcon(
                        onPressed: widget.onReciteFromHere,
                        icon: const Icon(Icons.mic_rounded, size: 18),
                        label: const Text('تسميع من هنا'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: widget.onAddNote,
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text('إضافة ملاحظة'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: '$verseText\n[سورة $surahName: ${widget.ayah}]',
                          ),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تم نسخ الآية')),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('نسخ'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        SharePlus.instance.share(
                          ShareParams(
                            text: '$verseText\n[سورة $surahName: ${widget.ayah}]',
                          ),
                        );
                      },
                      icon: const Icon(Icons.share_rounded, size: 17),
                      label: const Text('مشاركة'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'التفسير الميسر',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                if (_loadingTafsir)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  Text(
                    _tafsir ??
                        'التفسير غير متاح حاليًا بدون اتصال بالإنترنت.',
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

