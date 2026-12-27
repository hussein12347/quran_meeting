import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/app_state.dart';
import '../../l10n/l10n.dart';
import '../design/ui_style.dart';
import '../feature_hints.dart';
import 'slow_steps.dart';

/// How the bar offers to recite.
enum ReciteKey {
  /// A recitation cannot be recognised here, so the bar shows nothing about it.
  none,

  /// The only microphone on the screen.
  mic,

  /// Beside a microphone that mutes: with a picture of its own, and always with
  /// its name.
  besideMute,
}

/// The unified meeting Mushaf action bar:
/// - Right dock: Hide Verses, Tajweed Rules, Surah selector (with Voice Search),
///   and the hero Recite / Stop mic button.
/// - Left dock: Return to Meeting / Meetings button (with live participant count
///   badge when in a session) and Leave Call button during an active session.
class BottomActionBar extends StatelessWidget {
  final bool isRecording;
  final bool isLoadingEngine;
  final ThemeColors c;
  final ReciteKey reciteKey;
  final VoidCallback onMic;
  final bool isBlur;
  final VoidCallback onToggleBlur;
  final bool isTajweed;
  final VoidCallback onToggleTajweed;
  final String surahName;
  final VoidCallback onSurahTap;
  final bool isInMaglis;
  final VoidCallback? onMaglisExitTap;
  final VoidCallback? onReturnToMeeting;
  final String? maglisRoomCode;
  final int maglisPeerCount;
  final bool isRemoteReciting;

  const BottomActionBar({
    super.key,
    required this.isRecording,
    this.isLoadingEngine = false,
    required this.c,
    this.reciteKey = ReciteKey.mic,
    required this.onMic,
    required this.isBlur,
    required this.onToggleBlur,
    required this.isTajweed,
    required this.onToggleTajweed,
    required this.surahName,
    required this.onSurahTap,
    this.isInMaglis = false,
    this.onMaglisExitTap,
    this.onReturnToMeeting,
    this.maglisRoomCode,
    this.maglisPeerCount = 0,
    this.isRemoteReciting = false,
  });

  /// Buttons are plain icons at rest; one that is switched on is filled.
  Color _btnBg(bool isDark, {bool isActive = false}) => isActive
      ? c.primary.withValues(alpha: isDark ? 0.20 : 0.13)
      : c.primary.withValues(alpha: 0);

  Color _btnFg(bool isDark, {bool isActive = false}) =>
      isActive ? c.primary : c.text;

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final bool isDark = app.isDarkMode;
    final l10n = context.l10n;

    return ValueListenableBuilder<bool>(
      valueListenable: DockLabels.instance,
      builder: (context, labels, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: labels ? 1.0 : 0.0),
        duration: UiMotion.slow,
        curve: Curves.easeOutCubic,
        builder: (context, labelT, _) => _buildDock(isDark, l10n, labelT),
      ),
    );
  }

  /// [labelT] runs from 0 (icons only) to 1 (a name under every button).
  Widget _buildDock(bool isDark, AppLocalizations l10n, double labelT) {
    return SafeArea(
      top: false,
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double maxW = constraints.maxWidth;
            final bool isNarrow = maxW < 360.0;

            final double dockHeight = (isNarrow ? 50.0 : 52.0) + 6.0 * labelT;
            const double dockRadius = UiRadius.dock;
            const double hPad = 6.0;
            const double borderW = 1.0;
            const double rightTuck = 4.0;
            final double btnHeight = (isNarrow ? 38.0 : 42.0) + 7.0 * labelT;

            const double protrusion = 4.5;
            final double recHeight = dockHeight + (protrusion * 2.0);
            // As wide as it is tall, so the record key is a true circle.
            final double micWidth = recHeight;

            // The meeting shares the row with its own small dock, so its
            // buttons have less room to grow.
            final double labelRoom = isNarrow ? 2.0 : 4.0;
            final double stdBtnWidth =
                (isNarrow ? 38.0 : 42.0) + labelRoom * labelT;
            final double gap = isNarrow ? 5.0 : 6.0;

            final bool hasRecite = reciteKey != ReciteKey.none;
            final double rightDockWidth = hasRecite
                ? hPad +
                      borderW +
                      micWidth +
                      gap +
                      stdBtnWidth +
                      gap +
                      stdBtnWidth +
                      gap +
                      stdBtnWidth +
                      1.0
                : (hPad * 2.0) +
                      (borderW * 2.0) +
                      stdBtnWidth +
                      gap +
                      stdBtnWidth;

            final double miniCloseW =
                (isNarrow ? 32.0 : 36.0) + (isNarrow ? 4.0 : 8.0) * labelT;
            final double miniDockWidth = isInMaglis
                ? (hPad * 2.0) +
                      (borderW * 2.0) +
                      stdBtnWidth +
                      gap +
                      miniCloseW
                : (hPad * 2.0) + (borderW * 2.0) + stdBtnWidth;

            final double normalWidth = math.max(
              0.0,
              math.min(maxW - 20.0, 480.0),
            );
            final double normalRightMargin = math.max(
              10.0,
              (maxW - normalWidth) / 2.0,
            );
            final double maxSafeRight = math.max(
              8.0,
              maxW - rightDockWidth - miniDockWidth - 16.0,
            );
            final double rightMargin = math.min(
              normalRightMargin,
              maxSafeRight,
            );

            final Color pillBg = isDark ? c.surfaceHigh : c.surface;
            final Color pillBorder = UiFill.line(c, isDark);

            return Padding(
              padding: EdgeInsets.only(
                bottom: 6.0 - protrusion,
                right: rightMargin,
                left: 8.0,
              ),
              child: SizedBox(
                height: recHeight,
                width: double.infinity,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: SizedBox(
                        width: rightDockWidth,
                        height: recHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.centerRight,
                          children: [
                            // 1. Rectangular-Pill Back Chassis
                            Container(
                              width: rightDockWidth,
                              height: dockHeight,
                              margin: EdgeInsets.only(
                                right: hasRecite ? rightTuck : 0.0,
                              ),
                              padding: EdgeInsets.only(
                                left: hPad,
                                right: hasRecite ? 0.0 : hPad,
                              ),
                              decoration: BoxDecoration(
                                color: pillBg,
                                borderRadius: BorderRadius.circular(dockRadius),
                                border: Border.all(
                                  color: pillBorder,
                                  width: borderW,
                                ),
                                boxShadow: UiShadow.floating(isDark),
                              ),
                              child: Directionality(
                                textDirection: TextDirection.rtl,
                                child: Row(
                                  children: [
                                    if (hasRecite)
                                      SizedBox(
                                        width:
                                            micWidth -
                                            rightTuck -
                                            borderW +
                                            gap,
                                      ),
                                    Expanded(
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            ..._buildRecitationToolButtons(
                                              isDark: isDark,
                                              l10n: l10n,
                                              width: stdBtnWidth,
                                              height: btnHeight,
                                              dockHeight: dockHeight,
                                              labelT: labelT,
                                              gap: gap,
                                            ),
                                            SizedBox(width: gap),
                                            _buildActionButton(
                                              child: _EmptyMushafIcon(
                                                size: 20.0,
                                                color: _btnFg(isDark),
                                              ),
                                              tooltip: l10n.dockSelectSurah,
                                              label: l10n.dockSurah,
                                              hints: const {
                                                FeatureHint.voiceSearch,
                                              },
                                              isActive: false,
                                              isDark: isDark,
                                              width: stdBtnWidth,
                                              height: btnHeight,
                                              dockHeight: dockHeight,
                                              labelT: labelT,
                                              onTap: onSurahTap,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // 2. Protruding Hero Record Key (Flush with right edge)
                            if (hasRecite)
                              Positioned(
                                top: 0.0,
                                bottom: 0.0,
                                right: 0.0,
                                child: _buildMicButton(
                                  width: micWidth,
                                  height: recHeight,
                                  isDark: isDark,
                                  labelT: labelT,
                                  l10n: l10n,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0.0,
                      bottom: protrusion,
                      child: _buildMinimizedMeetingDock(
                        dockHeight: dockHeight,
                        labelT: labelT,
                        dockRadius: dockRadius,
                        borderW: borderW,
                        hPad: hPad,
                        btnHeight: btnHeight,
                        meetingBtnW: stdBtnWidth,
                        closeBtnW: miniCloseW,
                        gap: gap,
                        l10n: l10n,
                        isDark: isDark,
                        onReturn: onReturnToMeeting ?? () {},
                        onEndCall: onMaglisExitTap ?? () {},
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMicButton({
    required double width,
    required double height,
    required bool isDark,
    required double labelT,
    required AppLocalizations l10n,
  }) {
    final Color fill = isRecording ? UiFill.stop : c.primary;
    final Color ink = isRecording ? Colors.white : c.onPrimary;
    final bool isBesideMute = reciteKey == ReciteKey.besideMute;

    return Tooltip(
      message: isRecording ? l10n.dockStopTooltip : l10n.dockReciteTooltip,
      waitDuration: const Duration(milliseconds: 350),
      child: _TapScale(
        onTap: onMic,
        child: HintGlow(
          hints: const {FeatureHint.recite, FeatureHint.takeTurn},
          radius: UiRadius.pill,
          // A circle to start and a rounded square to stop, the shapes every
          // recorder uses. The rim in the bar's colour sets it apart.
          child: AnimatedContainer(
            duration: UiMotion.normal,
            curve: Curves.easeOutCubic,
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                isRecording ? UiRadius.dock : height / 2,
              ),
              gradient: UiFill.accent(fill),
              border: Border.all(
                color: isDark ? c.surfaceHigh : c.surface,
                width: 3,
              ),
              boxShadow: [
                BoxShadow(
                  color: fill.withValues(alpha: isDark ? 0.18 : 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: ValueListenableBuilder<ModelDownloadProgress>(
              valueListenable: AppState.instance.modelDownloadNotifier,
              builder: (_, download, _) {
                final (String label, IconData? icon) = !isLoadingEngine
                    ? (l10n.dockRecite, isBesideMute ? null : Icons.mic_rounded)
                    : download.isDownloading
                    ? (l10n.cancel, Icons.close_rounded)
                    : (l10n.dockRecite, Icons.hourglass_top_rounded);
                return _Labelled(
                  label: isRecording ? l10n.dockStop : label,
                  t: isBesideMute ? 1 : labelT,
                  color: ink,
                  child: isRecording
                      ? const _AudioWaveform()
                      : icon == null
                      ? ReciteIcon(size: 28, color: ink)
                      : Icon(icon, color: ink, size: 28),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildRecitationToolButtons({
    required bool isDark,
    required AppLocalizations l10n,
    required double width,
    required double height,
    required double dockHeight,
    required double labelT,
    required double gap,
  }) => [
    _buildActionButton(
      child: Icon(
        isBlur ? Icons.visibility_off_rounded : Icons.visibility_outlined,
        size: 21,
        color: _btnFg(isDark, isActive: isBlur),
      ),
      tooltip: l10n.dockHideVerses,
      label: isBlur ? l10n.dockShow : l10n.hide,
      hints: const {FeatureHint.hideVerses},
      isActive: isBlur,
      isDark: isDark,
      width: width,
      height: height,
      dockHeight: dockHeight,
      labelT: labelT,
      onTap: onToggleBlur,
    ),
    if (reciteKey != ReciteKey.none) ...[
      SizedBox(width: gap),
      _buildActionButton(
        child: Icon(
          isTajweed
              ? Icons.record_voice_over_rounded
              : Icons.record_voice_over_outlined,
          size: 21,
          color: _btnFg(isDark, isActive: isTajweed),
        ),
        tooltip: l10n.dockTajweedTooltip,
        label: l10n.dockTajweed,
        // The teacher is in there too.
        hints: const {FeatureHint.tajweed, FeatureHint.teacher},
        isActive: isTajweed,
        isDark: isDark,
        width: width,
        height: height,
        dockHeight: dockHeight,
        labelT: labelT,
        onTap: onToggleTajweed,
      ),
    ],
  ];

  Widget _buildActionButton({
    required Widget child,
    required String tooltip,
    required String label,
    Set<FeatureHint> hints = const {},
    required bool isActive,
    Color? fill,
    required bool isDark,
    double? width,
    required double height,
    required double dockHeight,
    required double labelT,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 350),
      child: _TapScale(
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: dockHeight,
          child: Center(
            child: HintGlow(
              hints: hints,
              radius: UiRadius.dockButton,
              child: Container(
                width: width ?? double.infinity,
                height: height,
                decoration: BoxDecoration(
                  color: fill ?? _btnBg(isDark, isActive: isActive),
                  borderRadius: BorderRadius.circular(UiRadius.dockButton),
                ),
                alignment: Alignment.center,
                child: _Labelled(
                  label: label,
                  t: labelT,
                  color: _btnFg(isDark, isActive: isActive),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMinimizedMeetingDock({
    required double dockHeight,
    required double labelT,
    required double dockRadius,
    required double borderW,
    required double hPad,
    required double btnHeight,
    required double meetingBtnW,
    required double closeBtnW,
    required double gap,
    required AppLocalizations l10n,
    required bool isDark,
    required VoidCallback onReturn,
    required VoidCallback onEndCall,
  }) {
    final int memberCount = maglisPeerCount > 0 ? maglisPeerCount : 1;
    const Color closeFg = Colors.white;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            height: dockHeight,
            padding: EdgeInsets.symmetric(horizontal: hPad),
            decoration: BoxDecoration(
              color: isDark ? c.surfaceHigh : c.surface,
              borderRadius: BorderRadius.circular(dockRadius),
              border: Border.all(color: UiFill.line(c, isDark), width: borderW),
              boxShadow: UiShadow.floating(isDark),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Tooltip(
                  message: isInMaglis
                      ? l10n.dockBackToMeeting
                      : l10n.dockMeetingTooltip,
                  waitDuration: const Duration(milliseconds: 350),
                  child: _TapScale(
                    onTap: onReturn,
                    child: HintGlow(
                      hints: const {FeatureHint.invite, FeatureHint.meeting},
                      radius: UiRadius.dockButton,
                      child: Container(
                        width: meetingBtnW,
                        height: btnHeight,
                        decoration: BoxDecoration(
                          color: c.primary.withValues(
                            alpha: isDark ? 0.20 : 0.12,
                          ),
                          borderRadius: BorderRadius.circular(
                            UiRadius.dockButton,
                          ),
                          border: Border.all(
                            color: c.primary.withValues(alpha: 0),
                            width: 1.0,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: _Labelled(
                          label: l10n.dockMeeting,
                          t: labelT,
                          color: c.primary,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 4, top: 3),
                            child: MeetingLogoIcon(size: 18, color: c.primary),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (isInMaglis) ...[
                  SizedBox(width: gap),
                  Tooltip(
                    message: l10n.dockLeaveMeeting,
                    waitDuration: const Duration(milliseconds: 350),
                    child: _TapScale(
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        onEndCall();
                      },
                      child: Container(
                        width: closeBtnW,
                        height: btnHeight,
                        decoration: BoxDecoration(
                          color: UiFill.stop,
                          borderRadius: BorderRadius.circular(
                            UiRadius.dockButton,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: _Labelled(
                          label: l10n.leave,
                          t: labelT,
                          color: closeFg,
                          child: const Icon(
                            Icons.call_end_rounded,
                            size: 17,
                            color: closeFg,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (isInMaglis)
            Positioned(
              top: 1,
              left: 2,
              child: _AnimatedMemberCountBadge(
                count: memberCount,
                isActivePulse: isRemoteReciting,
                c: c,
              ),
            ),
        ],
      ),
    );
  }
}

/// A dock icon with its name underneath; [t] folds the name away.
class _Labelled extends StatelessWidget {
  final String label;
  final double t;
  final Color color;
  final Widget child;

  const _Labelled({
    required this.label,
    required this.t,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (t == 0) return child;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        ClipRect(
          child: Align(
            heightFactor: t,
            child: Opacity(
              opacity: t,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: UiType.display(color, size: 10, height: 1.2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyMushafIcon extends StatelessWidget {
  final double size;
  final Color color;

  const _EmptyMushafIcon({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _EmptyMushafPainter(color)),
    );
  }
}

/// Reciting: a voice that rises from an open Mushaf. Not a microphone, which in
/// a meeting stands for being heard.
class ReciteIcon extends StatelessWidget {
  final double size;
  final Color color;

  const ReciteIcon({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _RecitePainter(color)),
  );
}

class _RecitePainter extends CustomPainter {
  final Color color;

  const _RecitePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w * 0.095;
    // The voice, as waves above the middle of the book.
    for (final (x, half) in const [
      (0.26, 0.05),
      (0.38, 0.11),
      (0.50, 0.17),
      (0.62, 0.11),
      (0.74, 0.05),
    ]) {
      canvas.drawLine(
        Offset(w * x, w * (0.25 - half)),
        Offset(w * x, w * (0.25 + half)),
        paint,
      );
    }
    canvas
      ..translate(0, w * 0.31)
      ..scale(1, 0.80);
    _EmptyMushafPainter(color).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_RecitePainter old) => old.color != color;
}

class _EmptyMushafPainter extends CustomPainter {
  static final Paint _paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  static final Path _path = Path();

  final Color color;
  const _EmptyMushafPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    _paint
      ..color = color
      ..strokeWidth = w * 0.095;

    _path.reset();
    _path
      ..moveTo(w * 0.50, h * 0.25)
      ..quadraticBezierTo(w * 0.31, h * 0.17, w * 0.12, h * 0.23)
      ..lineTo(w * 0.12, h * 0.75)
      ..quadraticBezierTo(w * 0.31, h * 0.69, w * 0.50, h * 0.79)
      ..moveTo(w * 0.50, h * 0.25)
      ..quadraticBezierTo(w * 0.69, h * 0.17, w * 0.88, h * 0.23)
      ..lineTo(w * 0.88, h * 0.75)
      ..quadraticBezierTo(w * 0.69, h * 0.69, w * 0.50, h * 0.79);

    canvas.drawPath(_path, _paint);
    canvas.drawLine(
      Offset(w * 0.50, h * 0.25),
      Offset(w * 0.50, h * 0.80),
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _EmptyMushafPainter old) => old.color != color;
}

class _AudioWaveform extends StatelessWidget {
  const _AudioWaveform();

  static const int _stepsPerWave = 16;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 22,
    height: 18,
    child: SlowSteps(
      builder: (_, step) => CustomPaint(
        painter: _WaveformPainter(step % _stepsPerWave / _stepsPerWave),
      ),
    ),
  );
}

class _WaveformPainter extends CustomPainter {
  /// How far through one wave, from 0 to 1.
  final double phase;

  const _WaveformPainter(this.phase);

  static final Paint _paint = Paint()..color = Colors.white;

  @override
  void paint(Canvas canvas, Size size) {
    final double t = phase * 2.0 * math.pi;
    const double barW = 2.6;
    const double gap = 2.6;
    double x = (size.width - (4 * barW + 3 * gap)) / 2.0;
    final double cy = size.height / 2.0;

    void drawBar(double h) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, cy - h / 2.0, barW, h),
          const Radius.circular(1.3),
        ),
        _paint,
      );
      x += barW + gap;
    }

    drawBar(6.0 + 3.0 * math.sin(t));
    drawBar(10.0 + 4.5 * math.sin(t + 1.4));
    drawBar(9.5 + 4.0 * math.sin(t + 2.8));
    drawBar(6.5 + 3.0 * math.sin(t + 4.2));
  }

  @override
  bool shouldRepaint(_WaveformPainter old) => old.phase != phase;
}

class _TapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _TapScale({required this.child, required this.onTap});

  @override
  State<_TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<_TapScale> {
  final ValueNotifier<bool> _down = ValueNotifier<bool>(false);
  Offset? _downPos;

  @override
  void dispose() {
    _down.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final button = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        _downPos = event.position;
        _down.value = true;
      },
      onPointerUp: (event) {
        final bool wasDown = _down.value;
        _down.value = false;
        if (wasDown && _downPos != null) {
          if ((event.position - _downPos!).distance <= 36.0) {
            DockLabels.instance.tapped();
            widget.onTap();
          }
        }
        _downPos = null;
      },
      onPointerCancel: (_) {
        _down.value = false;
        _downPos = null;
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: _down,
        builder: (context, isDown, child) {
          return AnimatedScale(
            scale: isDown ? 0.94 : 1.0,
            duration: UiMotion.instant,
            curve: Curves.easeOutCubic,
            child: child,
          );
        },
        child: widget.child,
      ),
    );
    // Screen readers cannot press what only listens for touches.
    return Semantics(button: true, onTap: widget.onTap, child: button);
  }
}

/// How many are in the meeting. It pops whenever somebody joins or leaves.
class _AnimatedMemberCountBadge extends StatefulWidget {
  final int count;
  final bool isActivePulse;
  final ThemeColors c;

  const _AnimatedMemberCountBadge({
    required this.count,
    required this.isActivePulse,
    required this.c,
  });

  @override
  State<_AnimatedMemberCountBadge> createState() =>
      _AnimatedMemberCountBadgeState();
}

class _AnimatedMemberCountBadgeState extends State<_AnimatedMemberCountBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _joinCtrl;
  late final Animation<double> _settleScale;
  int _lastCount = 1;

  @override
  void initState() {
    super.initState();
    _lastCount = widget.count;
    _joinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _settleScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 1.12,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.12,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInOutCubic)),
        weight: 55,
      ),
    ]).animate(_joinCtrl);
  }

  @override
  void didUpdateWidget(covariant _AnimatedMemberCountBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count != _lastCount) {
      _lastCount = widget.count;

      HapticFeedback.lightImpact();

      final reduceMotion =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!reduceMotion) {
        _joinCtrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _joinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final String label = context.l10n.digits(widget.count);

    return ScaleTransition(
      scale: _settleScale,
      child: Container(
        constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: widget.isActivePulse ? c.green : c.primary,
          shape: BoxShape.circle,
          border: Border.all(color: c.surface, width: 1.5),
        ),
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, anim) => SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.35),
              end: Offset.zero,
            ).animate(anim),
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: Text(
            label,
            key: ValueKey(label),
            style: TextStyle(
              fontFamily: UiFont.display,
              fontFamilyFallback: UiFont.fallback,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              height: 1.0,
              color: c.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
