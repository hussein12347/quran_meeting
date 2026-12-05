import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:qcf_quran_plus/qcf_quran_plus.dart';

/// Allows both touch and mouse/trackpad drag gestures for swiping Mushaf pages on Desktop.
class MushafScrollBehavior extends MaterialScrollBehavior {
  const MushafScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

enum MushafPaperTheme {
  cream('كريمي', Color(0xFFFBF8EE), Color(0xFFC5A059), Color(0xFFE5D7B7), Color(0xFF6B5A3B), false),
  sepia('عتيق', Color(0xFFF3E7CF), Color(0xFFA9844F), Color(0xFFDAC49C), Color(0xFF5D4829), false),
  sage('هادئ', Color(0xFFEDF2EB), Color(0xFF7E9680), Color(0xFFC9D6C9), Color(0xFF425944), false),
  night('ليلي', Color(0xFF0E1117), Color(0xFF5C4B2E), Color(0xFF282319), Color(0xFFB8A88A), true);

  const MushafPaperTheme(
    this.labelAr,
    this.paperColor,
    this.outerFrame,
    this.innerFrame,
    this.mutedInk,
    this.isDark,
  );

  final String labelAr;
  final Color paperColor;
  final Color outerFrame;
  final Color innerFrame;
  final Color mutedInk;
  final bool isDark;
}

/// Authentic Madani Mushaf visual system with 4 curated paper themes,
/// ornate double-line frame, dual spread headers, and 3D center book-spine.
abstract final class NatluMushafTheme {
  static Color paperColor(bool isDark, [MushafPaperTheme? paperTheme]) =>
      paperTheme?.paperColor ??
      (isDark ? MushafPaperTheme.night.paperColor : MushafPaperTheme.cream.paperColor);

  static String toArabicDigits(int number) {
    const digits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return number
        .toString()
        .split('')
        .map((c) {
          final d = c.codeUnitAt(0) - 48;
          return (d >= 0 && d <= 9) ? digits[d] : c;
        })
        .join();
  }

  static (int surah, int ayah) _firstAyahOnPage(int pageNumber) {
    final sections = getPageData(pageNumber);
    if (sections.isEmpty) return (1, 1);
    final first = sections.first as Map;
    return (
      (first['sora'] as num? ?? first['surah'] as num? ?? 1).toInt(),
      (first['start'] as num? ?? 1).toInt(),
    );
  }

  static Widget buildPageHeader(
    BuildContext context,
    int pageNumber, {
    bool isTwoPage = false,
    MushafPaperTheme? paperTheme,
  }) {
    final isDark =
        paperTheme?.isDark ?? (Theme.of(context).brightness == Brightness.dark);
    final resolved =
        paperTheme ?? (isDark ? MushafPaperTheme.night : MushafPaperTheme.cream);

    if (!isTwoPage) {
      return _SinglePageHeader(pageNumber: pageNumber, paper: resolved);
    }

    final rightPage = ((pageNumber - 1) ~/ 2) * 2 + 1;
    final leftPage = rightPage + 1;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Row(
        children: [
          Expanded(
            child: _SinglePageHeader(pageNumber: rightPage, paper: resolved),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: leftPage <= totalPagesCount
                ? _SinglePageHeader(pageNumber: leftPage, paper: resolved)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  static Widget buildPageFooter(
    BuildContext context,
    int pageNumber, {
    bool isTwoPage = false,
    MushafPaperTheme? paperTheme,
  }) {
    // Page number is now displayed inline inside the top page header
    // to maximize vertical space for the Mushaf text.
    return const SizedBox.shrink();
  }
}

class _SinglePageHeader extends StatelessWidget {
  const _SinglePageHeader({required this.pageNumber, required this.paper});

  final int pageNumber;
  final MushafPaperTheme paper;

  @override
  Widget build(BuildContext context) {
    final (surahNum, firstAyah) = NatluMushafTheme._firstAyahOnPage(pageNumber);
    final juzNum = getJuzNumber(surahNum, firstAyah);
    final hizbText = getHizbTextByPage(pageNumber);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 3),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: paper.innerFrame.withValues(alpha: 0.7),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'سورة ${getSurahNameArabic(surahNum)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: paper.mutedInk,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 6),
          _PageNumberBadge(pageNumber: pageNumber, paper: paper),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'الجزء ${NatluMushafTheme.toArabicDigits(juzNum > 0 ? juzNum : 1)} • $hizbText',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: paper.mutedInk.withValues(alpha: 0.88),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PageNumberBadge extends StatelessWidget {
  const _PageNumberBadge({required this.pageNumber, required this.paper});

  final int pageNumber;
  final MushafPaperTheme paper;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paper.outerFrame.withValues(alpha: 0.7)),
        color: paper.outerFrame.withValues(alpha: 0.10),
      ),
      child: Text(
        NatluMushafTheme.toArabicDigits(pageNumber),
        style: TextStyle(
          color: paper.mutedInk,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Expands [child] to fill the full available screen width and height across
/// all screen sizes (mobile, tablet, and desktop) without shrinking into a small card.
class NatluMushafViewport extends StatelessWidget {
  const NatluMushafViewport({
    super.key,
    required this.isTwoPage,
    required this.backdropColor,
    required this.child,
  });

  final bool isTwoPage;
  final Color backdropColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: backdropColor,
      width: double.infinity,
      height: double.infinity,
      child: SizedBox.expand(child: child),
    );
  }
}

/// Wraps a Mushaf view in an authentic double-bordered open-book container
/// with realistic outer book elevation and center spine gradient in two-page mode
/// that fades out cleanly while turning pages.
class NatluMushafShell extends StatefulWidget {
  const NatluMushafShell({
    super.key,
    required this.child,
    this.isTwoPage = false,
    this.paperTheme,
  });

  final Widget child;
  final bool isTwoPage;
  final MushafPaperTheme? paperTheme;

  @override
  State<NatluMushafShell> createState() => _NatluMushafShellState();
}

class _NatluMushafShellState extends State<NatluMushafShell> {
  bool _isTurningPage = false;

  @override
  Widget build(BuildContext context) {
    final isDark =
        widget.paperTheme?.isDark ??
        (Theme.of(context).brightness == Brightness.dark);
    final resolved =
        widget.paperTheme ??
        (isDark ? MushafPaperTheme.night : MushafPaperTheme.cream);

    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        color: resolved.paperColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: resolved.outerFrame, width: 1.4),
      ),
      padding: const EdgeInsets.all(3),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: resolved.innerFrame, width: 0.9),
        ),
        clipBehavior: Clip.antiAlias,
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.axis == Axis.horizontal) {
              if (notification is ScrollStartNotification && !_isTurningPage) {
                setState(() => _isTurningPage = true);
              } else if (notification is ScrollEndNotification &&
                  _isTurningPage) {
                setState(() => _isTurningPage = false);
              }
            }
            return false;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              if (widget.isTwoPage)
                IgnorePointer(
                  child: Align(
                    alignment: Alignment.center,
                    child: AnimatedOpacity(
                      opacity: _isTurningPage ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 120),
                      child: Container(
                        width: 22,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(
                                alpha: isDark ? 0.22 : 0.05,
                              ),
                              Colors.black.withValues(
                                alpha: isDark ? 0.36 : 0.10,
                              ),
                              Colors.black.withValues(
                                alpha: isDark ? 0.22 : 0.05,
                              ),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
