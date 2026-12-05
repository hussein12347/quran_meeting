import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

enum QuranNoteTarget { word, ayah }

class QuranNoteModel {
  const QuranNoteModel({
    required this.id,
    required this.surah,
    required this.ayah,
    required this.page,
    required this.target,
    required this.colorValue,
    required this.noteText,
    required this.createdAt,
    this.wordIndex,
    this.wordText,
    this.authorName,
    this.isFromTeacher = false,
    this.meetingId,
    this.errorTag,
  });

  final String id;
  final int surah;
  final int ayah;
  final int page;
  final QuranNoteTarget target;
  final int colorValue;
  final String noteText;
  final DateTime createdAt;
  final int? wordIndex;
  final String? wordText;
  final String? authorName;
  final bool isFromTeacher;
  final String? meetingId;
  final String? errorTag;

  Color get color => Color(colorValue);

  bool get isWord => target == QuranNoteTarget.word && wordIndex != null;

  WordHighlight? toWordHighlight() {
    if (!isWord) return null;
    return WordHighlight(
      surah: surah,
      verseNumber: ayah,
      wordIndex: wordIndex!,
      backgroundColor: color.withValues(alpha: 0.34),
      textColor: color,
    );
  }

  HighlightVerse? toVerseHighlight() {
    if (isWord) return null;
    return HighlightVerse(
      surah: surah,
      verseNumber: ayah,
      page: page,
      color: color.withValues(alpha: 0.28),
    );
  }

  QuranNoteModel copyWith({
    String? id,
    int? surah,
    int? ayah,
    int? page,
    QuranNoteTarget? target,
    int? colorValue,
    String? noteText,
    DateTime? createdAt,
    int? wordIndex,
    String? wordText,
    String? authorName,
    bool? isFromTeacher,
    String? meetingId,
    String? errorTag,
  }) {
    return QuranNoteModel(
      id: id ?? this.id,
      surah: surah ?? this.surah,
      ayah: ayah ?? this.ayah,
      page: page ?? this.page,
      target: target ?? this.target,
      colorValue: colorValue ?? this.colorValue,
      noteText: noteText ?? this.noteText,
      createdAt: createdAt ?? this.createdAt,
      wordIndex: wordIndex ?? this.wordIndex,
      wordText: wordText ?? this.wordText,
      authorName: authorName ?? this.authorName,
      isFromTeacher: isFromTeacher ?? this.isFromTeacher,
      meetingId: meetingId ?? this.meetingId,
      errorTag: errorTag ?? this.errorTag,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'surah': surah,
    'ayah': ayah,
    'page': page,
    'target': target.name,
    'colorValue': colorValue,
    'noteText': noteText,
    'createdAt': createdAt.toIso8601String(),
    if (wordIndex != null) 'wordIndex': wordIndex,
    if (wordText != null) 'wordText': wordText,
    if (authorName != null) 'authorName': authorName,
    'isFromTeacher': isFromTeacher,
    if (meetingId != null) 'meetingId': meetingId,
    if (errorTag != null) 'errorTag': errorTag,
  };

  factory QuranNoteModel.fromJson(Map<String, dynamic> json) {
    final targetName = json['target']?.toString() ?? 'ayah';
    return QuranNoteModel(
      id: json['id']?.toString() ?? '',
      surah: (json['surah'] as num?)?.toInt() ?? 1,
      ayah: (json['ayah'] as num?)?.toInt() ?? 1,
      page: (json['page'] as num?)?.toInt() ?? 1,
      target: targetName == 'word'
          ? QuranNoteTarget.word
          : QuranNoteTarget.ayah,
      colorValue:
          (json['colorValue'] as num?)?.toInt() ?? const Color(0xFFEF4444).toARGB32(),
      noteText: json['noteText']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      wordIndex: (json['wordIndex'] as num?)?.toInt(),
      wordText: json['wordText']?.toString(),
      authorName: json['authorName']?.toString(),
      isFromTeacher: json['isFromTeacher'] == true,
      meetingId: json['meetingId']?.toString(),
      errorTag: json['errorTag']?.toString(),
    );
  }
}

/// Curated palette & smart pedagogical suggestions for teacher/student notes.
abstract final class QuranNoteSuggestions {
  static const List<Color> highlightColors = [
    Color(0xFFEF4444), // Red: Hifz / major error
    Color(0xFFF59E0B), // Amber: Tajweed / hesitation
    Color(0xFF3B82F6), // Blue: Revision / focus
    Color(0xFF8B5CF6), // Purple: Mutashabihat
    Color(0xFF10B981), // Green: Mastery / praise
  ];

  static const List<String> generalTeacherSuggestions = [
    'تحتاج تثبيت ومراجعة في الحفظ',
    'خطأ في التشكيل أو حركة الحرف',
    'انتبه لمقدار المد هنا',
    'إظهار الغنة بمقدار حركتين',
    'الانتباه للقلقلة ومخرج الحرف',
    'التباس مع موضع متشابه',
    'مراعاة الوقف والابتداء الصحيح',
    'أحسنت — قراءة متقنة',
  ];

  static List<String> suggestionsFor({
    String? detectedErrorTag,
    required QuranNoteTarget target,
  }) {
    final list = <String>[];
    if (detectedErrorTag != null && detectedErrorTag.trim().isNotEmpty) {
      list.add(detectedErrorTag.trim());
    }
    if (target == QuranNoteTarget.word) {
      list.addAll([
        'تشكيل الكلمة غير صحيح',
        'تبديل حرف أو نسيان كلمة',
        'مد ناقص عن المقدار',
        'عدم تحقيق الغنة أو الشدة',
      ]);
    }
    for (final item in generalTeacherSuggestions) {
      if (!list.contains(item)) {
        list.add(item);
      }
    }
    return list;
  }
}

