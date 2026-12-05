import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';
import 'package:quran_meeting/features/quran/data/models/quran_note_model.dart';

class QuranNoteEditorResult {
  const QuranNoteEditorResult({
    this.savedNote,
    this.deletedNoteId,
  });

  final QuranNoteModel? savedNote;
  final String? deletedNoteId;
}

/// Dialog allowing a teacher (or student) to color & annotate either a single
/// word or an entire ayah, with AI-detected error hints & quick suggestion chips.
class QuranNoteEditorDialog extends StatefulWidget {
  const QuranNoteEditorDialog({
    super.key,
    required this.surah,
    required this.ayah,
    required this.page,
    this.wordIndex,
    this.wordText,
    this.existingNote,
    this.detectedErrorTag,
    this.authorName,
    this.isFromTeacher = false,
    this.meetingId,
  });

  final int surah;
  final int ayah;
  final int page;
  final int? wordIndex;
  final String? wordText;
  final QuranNoteModel? existingNote;
  final String? detectedErrorTag;
  final String? authorName;
  final bool isFromTeacher;
  final String? meetingId;

  @override
  State<QuranNoteEditorDialog> createState() => _QuranNoteEditorDialogState();
}

class _QuranNoteEditorDialogState extends State<QuranNoteEditorDialog> {
  late QuranNoteTarget _target;
  late Color _selectedColor;
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingNote;
    _target = existing?.target ??
        (widget.wordIndex != null
            ? QuranNoteTarget.word
            : QuranNoteTarget.ayah);
    _selectedColor =
        existing?.color ?? QuranNoteSuggestions.highlightColors.first;
    _controller = TextEditingController(
      text: existing?.noteText ?? widget.detectedErrorTag ?? '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _applySuggestion(String text) {
    final current = _controller.text.trim();
    if (current.isEmpty) {
      _controller.text = text;
    } else if (!current.contains(text)) {
      _controller.text = '$current • $text';
    }
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _controller.text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final surahName = getSurahNameArabic(widget.surah);
    final suggestions = QuranNoteSuggestions.suggestionsFor(
      detectedErrorTag: widget.detectedErrorTag,
      target: _target,
    );

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.edit_note_rounded, color: colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'ملاحظة على سورة $surahName • آية ${widget.ayah}',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.detectedErrorTag != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        color: Colors.amber.shade700,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.detectedErrorTag!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (widget.wordIndex != null) ...[
                SegmentedButton<QuranNoteTarget>(
                  segments: [
                    ButtonSegment(
                      value: QuranNoteTarget.word,
                      icon: const Icon(Icons.text_fields_rounded, size: 17),
                      label: Text(
                        widget.wordText?.trim().isNotEmpty == true
                            ? 'الكلمة (${widget.wordText})'
                            : 'الكلمة المحددة',
                      ),
                    ),
                    const ButtonSegment(
                      value: QuranNoteTarget.ayah,
                      icon: Icon(Icons.menu_book_rounded, size: 17),
                      label: Text('الآية كاملة'),
                    ),
                  ],
                  selected: {_target},
                  onSelectionChanged: (s) {
                    setState(() => _target = s.first);
                  },
                ),
                const SizedBox(height: 14),
              ],
              Text(
                'لون التمييز',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final color in QuranNoteSuggestions.highlightColors) ...[
                    GestureDetector(
                      onTap: () => setState(() => _selectedColor = color),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _selectedColor.toARGB32() == color.toARGB32()
                                ? colorScheme.onSurface
                                : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: _selectedColor.toARGB32() == color.toARGB32()
                            ? const Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                maxLines: 3,
                minLines: 2,
                decoration: InputDecoration(
                  labelText: 'نص الملاحظة',
                  hintText: 'اكتب ملاحظة للطالب أو اختر من الاقتراحات...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'اقتراحات سريعة',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.7),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final suggestion in suggestions)
                    ActionChip(
                      label: Text(
                        suggestion,
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () => _applySuggestion(suggestion),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.existingNote != null)
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              QuranNoteEditorResult(deletedNoteId: widget.existingNote!.id),
            ),
            child: Text(
              'حذف',
              style: TextStyle(color: colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () {
            final noteText = _controller.text.trim();
            final id = widget.existingNote?.id ??
                '${widget.surah}_${widget.ayah}_${_target == QuranNoteTarget.word ? widget.wordIndex : "ayah"}_${DateTime.now().microsecondsSinceEpoch}';
            final saved = QuranNoteModel(
              id: id,
              surah: widget.surah,
              ayah: widget.ayah,
              page: widget.page,
              target: _target,
              colorValue: _selectedColor.toARGB32(),
              noteText: noteText.isEmpty ? 'ملاحظة مميزة' : noteText,
              createdAt: DateTime.now(),
              wordIndex:
                  _target == QuranNoteTarget.word ? widget.wordIndex : null,
              wordText:
                  _target == QuranNoteTarget.word ? widget.wordText : null,
              authorName: widget.authorName,
              isFromTeacher: widget.isFromTeacher,
              meetingId: widget.meetingId,
              errorTag: widget.detectedErrorTag,
            );
            Navigator.pop(context, QuranNoteEditorResult(savedNote: saved));
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

