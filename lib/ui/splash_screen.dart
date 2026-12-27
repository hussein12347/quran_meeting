import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design/ui_style.dart';

/// Shown until the app is ready. The launch screens of Android, iOS and the
/// website draw the same picture before Flutter runs, so a change of size, place
/// or color here belongs there too (tool/brand/make_images.py draws theirs).
class SplashScreen extends StatelessWidget {
  /// What went wrong, when the app cannot open.
  final String? error;

  const SplashScreen({super.key, this.error});

  static const List<Color> _sky = [
    Color(0xFF0A1E52),
    Color(0xFF113E9E),
    Color(0xFF1E68E8),
  ];

  /// Android shows no launch art outside a circle of 192.
  static const Widget logo = MeetingLogoIcon(
    size: 136,
    color: Colors.white,
    lensColor: MeetingLogoTile.lens,
  );

  static const Widget name = SizedBox(
    width: 200,
    height: 80,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'اجتماع القرآن',
            textDirection: TextDirection.rtl,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: 'vazirmatn',
              fontWeight: FontWeight.w700,
              fontSize: 23,
              height: 1.5,
              color: Colors.white,
            ),
          ),
          Text(
            'Quran Meeting',
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: 'onest',
              fontWeight: FontWeight.w500,
              fontSize: 16,
              height: 1.6,
              color: Color(0xFFBFD6FF),
            ),
          ),
        ],
      ),
    ),
  );

  /// The middle of the logo, higher up where a phone on its side is short.
  static double _middle(double height) => math.min(height / 2, height - 230);

  @override
  Widget build(BuildContext context) => Material(
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _sky,
        ),
      ),
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            top: _middle(MediaQuery.sizeOf(context).height) - 144,
            height: 288,
            child: const Center(child: logo),
          ),
          const Positioned(bottom: 60, child: name),
          Positioned(
            left: 32,
            right: 32,
            bottom: 156,
            child: Center(
              child: error == null
                  ? SizedBox(
                      width: 44,
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        color: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    )
                  : Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
            ),
          ),
        ],
      ),
    ),
  );
}
