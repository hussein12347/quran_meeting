import 'package:flutter/material.dart';

/// Centralized [TextStyle] factories for Quran rendering.
///
/// The mushaf pages themselves are drawn from vector outlines (see
/// `QuranLine`), so these styles are not used to draw them. They are kept
/// with the `qcf_quran_plus` signatures: [qcfStyle] still carries the
/// colour and size a `QuranPageView` reads from its `ayahStyle`, and
/// [hafsStyle] is the real text font for UI text and search results.
abstract final class QuranTextStyles {
  /// The QCF font family for [pageNumber], [isTajweed] and [isDark].
  static String getQcfFontFamily({
    required int pageNumber,
    required bool isTajweed,
    required bool isDark,
  }) {
    final page = pageNumber.toString().padLeft(3, '0');
    final base = 'QCF4${page}_COLOR-Regular';
    if (isTajweed) return isDark ? '$base-d' : base;
    return isDark ? '$base-nd' : '$base-n';
  }

  /// The default body style for mushaf page text.
  static TextStyle qcfStyle({
    required int pageNumber,
    required bool isTajweed,
    required bool isDark,
    Color? color,
    double fontSize = 23.55,
    double? height,
  }) {
    return TextStyle(
      fontFamily: getQcfFontFamily(
        pageNumber: pageNumber,
        isTajweed: isTajweed,
        isDark: isDark,
      ),
      color: color ?? (isDark ? Colors.white : Colors.black),
      fontSize: fontSize,
      height: height,
    );
  }

  /// A style using the bundled Hafs font (for UI text, search results, ...).
  static TextStyle hafsStyle({
    Color? color,
    double fontSize = 23.55,
    double? height,
  }) {
    return TextStyle(
      fontFamily: 'hafs',
      package: 'qcf_quran_plus',
      color: color,
      fontSize: fontSize,
      height: height,
    );
  }

  /// The Uthmanic text style for tajweed-coloured UI text (rule cards, word
  /// sheets). Same font as [hafsStyle]; kept as a separate name for
  /// qcf_quran_lite code.
  static TextStyle tajweedHafsStyle({
    Color? color,
    double fontSize = 23.55,
    double? height,
  }) =>
      hafsStyle(color: color, fontSize: fontSize, height: height);

  /// The surah-header font style (surah names rendered as calligraphy).
  static TextStyle surahHeaderStyle({Color? color, double fontSize = 30}) {
    return TextStyle(
      fontFamily: 'arsura',
      package: 'qcf_quran_plus',
      color: color ?? Colors.black,
      fontSize: fontSize,
    );
  }

  /// The basmallah calligraphy style.
  static TextStyle basmallahStyle({Color? color, double fontSize = 30}) {
    return TextStyle(
      fontFamily: 'QCF4_BSML',
      package: 'qcf_quran_plus',
      color: color ?? Colors.black,
      fontSize: fontSize,
    );
  }
}
