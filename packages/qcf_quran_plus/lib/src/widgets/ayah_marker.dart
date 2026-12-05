import 'package:flutter/widgets.dart';

/// What a custom ayah-end marker widget is told about the marker it replaces.
class AyahMarkerInfo {
  /// The surah of the ayah the marker closes.
  final int surah;

  /// The ayah the marker closes.
  final int ayah;

  /// The size the printed medallion takes on screen, in logical pixels. Size
  /// the widget to this so the line keeps its rhythm; the widget is centred
  /// on the same spot as the medallion.
  final Size size;

  /// Whether dark mode is on.
  final bool isDark;

  /// The marker colour in force (the package default, or [AyahMarkerTheme.color]
  /// / [AyahMarkerTheme.darkColor]).
  final Color color;

  /// Creates an [AyahMarkerInfo].
  const AyahMarkerInfo({
    required this.surah,
    required this.ayah,
    required this.size,
    required this.isDark,
    required this.color,
  });
}

/// Builds a widget that replaces the printed ayah-end medallion.
typedef AyahMarkerBuilder = Widget Function(
    BuildContext context, AyahMarkerInfo info);

/// Customises the ayah-end marker of every Quran widget below it.
///
/// ```dart
/// AyahMarkerTheme(
///   color: Colors.deepOrange,          // recolour the printed medallion
///   child: QuranPageView(...),
/// )
///
/// AyahMarkerTheme(
///   builder: (context, info) => Container(   // or replace it entirely
///     width: info.size.width,
///     height: info.size.width,
///     alignment: Alignment.center,
///     decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.amber),
///     child: Text('${info.ayah}'),
///   ),
///   child: QuranPageView(...),
/// )
/// ```
///
/// [QuranPageView] and [QuranSurahListView] also take `ayahMarkerColor`,
/// `ayahMarkerDarkColor` and `ayahMarkerBuilder` and set this theme for you.
class AyahMarkerTheme extends InheritedWidget {
  /// Colour of the printed medallion and its numerals in light mode (and in
  /// dark mode when [darkColor] is null). Null keeps the package default.
  final Color? color;

  /// Colour used in dark mode. Null falls back to [color].
  final Color? darkColor;

  /// Replaces the whole medallion with your own widget. Null draws the
  /// printed one.
  final AyahMarkerBuilder? builder;

  /// Creates an [AyahMarkerTheme].
  const AyahMarkerTheme({
    super.key,
    this.color,
    this.darkColor,
    this.builder,
    required super.child,
  });

  /// The nearest theme, or null when none is set.
  static AyahMarkerTheme? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AyahMarkerTheme>();

  @override
  bool updateShouldNotify(AyahMarkerTheme old) =>
      old.color != color ||
      old.darkColor != darkColor ||
      old.builder != builder;
}
