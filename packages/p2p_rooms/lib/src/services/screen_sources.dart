import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show SourceType, ThumbnailSize, desktopCapturer;

import '../errors/p2p_exception.dart';

/// A screen or window that can be shared on desktop.
final class ScreenSource {
  /// Creates a description.
  const ScreenSource({
    required this.id,
    required this.name,
    required this.isWindow,
    this.thumbnail,
  });

  /// Value for `ScreenCaptureOptions.sourceId`.
  final String id;

  /// Screen name or window title.
  final String name;

  /// Whether this is a window (otherwise a whole screen).
  final bool isWindow;

  /// JPEG preview, when requested and available.
  final Uint8List? thumbnail;
}

/// Lists what can be shared, to build a picker like Zoom's.
///
/// Only desktop platforms (Windows, macOS, Linux) can list sources. Browsers
/// and Android show their own picker or consent dialog when sharing starts,
/// so there is nothing to list there.
abstract final class ScreenSources {
  /// Whether [list] may work on this platform. It is false in browsers; on
  /// mobile the call throws [P2PErrorCode.unsupported].
  static bool get isSupported {
    if (kIsWeb) return false;
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
        return true;
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        return false;
    }
  }

  /// Lists screens and, optionally, windows.
  static Future<List<ScreenSource>> list({
    bool screens = true,
    bool windows = true,
    int thumbnailWidth = 240,
  }) async {
    if (kIsWeb) {
      throw const P2PException(P2PErrorCode.unsupported,
          'Browsers show their own picker when sharing starts');
    }
    final types = <SourceType>[
      if (screens) SourceType.Screen,
      if (windows) SourceType.Window,
    ];
    if (types.isEmpty) return const <ScreenSource>[];
    try {
      final sources = await desktopCapturer.getSources(
        types: types,
        thumbnailSize: ThumbnailSize(thumbnailWidth, (thumbnailWidth * 9) ~/ 16),
      );
      return <ScreenSource>[
        for (final source in sources)
          ScreenSource(
            id: source.id,
            name: source.name,
            isWindow: source.type == SourceType.Window,
            thumbnail: source.thumbnail,
          ),
      ];
    } catch (error) {
      throw P2PException(
          P2PErrorCode.unsupported, 'This platform cannot list screen sources',
          cause: error);
    }
  }
}
