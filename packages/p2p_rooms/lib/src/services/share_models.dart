import '../errors/p2p_exception.dart';

/// Who may share a screen in a room.
enum ScreenSharePolicy {
  /// Only the host may share.
  hostOnly,

  /// Participants may ask; the host application approves each request.
  hostApproves,

  /// Any participant may share while a slot is free.
  anyone,
}

/// What the shared content is, so the encoder can favor sharpness or motion.
enum ScreenContentHint {
  /// Video-like content: keep the frame rate.
  motion,

  /// Slides and diagrams: keep detail.
  detail,

  /// Documents and code: keep legibility.
  text;

  /// Value of `MediaStreamTrack.contentHint`.
  String get wireName => name;
}

/// Room-wide screen sharing rules, chosen by the host and replicated to
/// every participant (and therefore kept when the host role moves).
final class ScreenShareSettings {
  /// Creates settings.
  const ScreenShareSettings({
    this.policy = ScreenSharePolicy.anyone,
    this.maxConcurrent = 1,
    this.allowRemoteControl = true,
  });

  /// Who may share.
  final ScreenSharePolicy policy;

  /// How many participants may share at the same time (1 to 4).
  final int maxConcurrent;

  /// Whether sharers may hand control of their screen to others.
  final bool allowRemoteControl;

  /// Checks the values.
  void validate() {
    if (maxConcurrent < 1 || maxConcurrent > 4) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'maxConcurrent must be between 1 and 4');
    }
  }

  /// Wire form.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'p': policy.index,
        'n': maxConcurrent,
        'rc': allowRemoteControl,
      };

  /// Parses [json]; unknown or invalid values fall back to defaults.
  factory ScreenShareSettings.fromJson(Object? json) {
    if (json is! Map) return const ScreenShareSettings();
    final p = json['p'];
    final n = json['n'];
    return ScreenShareSettings(
      policy: p is int && p >= 0 && p < ScreenSharePolicy.values.length
          ? ScreenSharePolicy.values[p]
          : ScreenSharePolicy.anyone,
      maxConcurrent: n is int && n >= 1 && n <= 4 ? n : 1,
      allowRemoteControl: json['rc'] != false,
    );
  }
}

/// How to capture the screen.
final class ScreenCaptureOptions {
  /// Creates options.
  const ScreenCaptureOptions({
    this.sourceId,
    this.includeAudio = false,
    this.frameRate = 15,
    this.maxBitrateKbps = 2500,
    this.contentHint = ScreenContentHint.detail,
    this.fullScreenOnly = false,
  });

  /// Desktop source (screen or window) chosen with `ScreenSources.list`;
  /// null lets the platform or browser show its own picker.
  final String? sourceId;

  /// Capture system or tab audio where the platform allows it.
  final bool includeAudio;

  /// Target frames per second (1 to 60).
  final int frameRate;

  /// Encoder bitrate cap in kbit/s per receiver (100 to 20000).
  final int maxBitrateKbps;

  /// Encoder preference.
  final ScreenContentHint contentHint;

  /// Android 14 and later: offer only whole-screen capture.
  final bool fullScreenOnly;

  /// Checks the values.
  void validate() {
    if (frameRate < 1 || frameRate > 60) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'frameRate must be 1..60');
    }
    if (maxBitrateKbps < 100 || maxBitrateKbps > 20000) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'maxBitrateKbps must be 100..20000');
    }
  }
}

/// One active screen share.
final class ScreenShareInfo {
  /// Creates the description.
  const ScreenShareInfo({
    required this.participantId,
    required this.streamId,
    required this.hasAudio,
    required this.paused,
    required this.startedAt,
    this.width,
    this.height,
  });

  /// Sharing participant.
  final String participantId;

  /// Identifier of the media stream carrying the share.
  final String streamId;

  /// Whether the share includes audio.
  final bool hasAudio;

  /// Whether the sharer paused it.
  final bool paused;

  /// Start time (local clock).
  final DateTime startedAt;

  /// Announced capture width, if known.
  final int? width;

  /// Announced capture height, if known.
  final int? height;

  /// Copy with a different paused flag.
  ScreenShareInfo withPaused(bool value) => ScreenShareInfo(
        participantId: participantId,
        streamId: streamId,
        hasAudio: hasAudio,
        paused: value,
        startedAt: startedAt,
        width: width,
        height: height,
      );
}

/// Kind of remote input.
enum RemoteInputType {
  /// Pointer moved.
  move,

  /// Pointer button pressed.
  down,

  /// Pointer button released.
  up,

  /// Wheel or touchpad scroll.
  wheel,

  /// Keyboard key.
  key,
}

/// One input event sent by a participant who controls a shared screen.
///
/// Pointer coordinates are fractions of the shared surface (0 to 1), so they
/// do not depend on resolutions.
final class RemoteInput {
  /// Creates an input event.
  const RemoteInput({
    required this.type,
    this.x = 0,
    this.y = 0,
    this.button = 0,
    this.deltaX = 0,
    this.deltaY = 0,
    this.key,
    this.pressed = true,
    this.modifiers = 0,
  });

  /// Pointer move at ([x], [y]).
  const RemoteInput.move(double x, double y)
      : this(type: RemoteInputType.move, x: x, y: y);

  /// Event type.
  final RemoteInputType type;

  /// Horizontal position, 0 (left) to 1 (right).
  final double x;

  /// Vertical position, 0 (top) to 1 (bottom).
  final double y;

  /// Pointer button: 0 primary, 1 middle, 2 secondary.
  final int button;

  /// Horizontal scroll amount in logical pixels.
  final double deltaX;

  /// Vertical scroll amount in logical pixels.
  final double deltaY;

  /// Keyboard key as a DOM `KeyboardEvent.code`-style name ("KeyA", "Enter").
  final String? key;

  /// For [RemoteInputType.key]: true on key down, false on key up.
  final bool pressed;

  /// Bit mask: 1 shift, 2 control, 4 alt, 8 meta.
  final int modifiers;

  /// Largest accepted key name.
  static const int maxKeyLength = 32;

  /// Wire form.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'k': type.index,
        'x': x,
        'y': y,
        if (button != 0) 'b': button,
        if (deltaX != 0) 'dx': deltaX,
        if (deltaY != 0) 'dy': deltaY,
        if (key != null) 'c': key,
        if (type == RemoteInputType.key) 'p': pressed,
        if (modifiers != 0) 'm': modifiers,
      };

  /// Parses and validates [json]; returns null for anything malformed.
  static RemoteInput? tryParse(Object? json) {
    if (json is! Map) return null;
    final k = json['k'];
    if (k is! int || k < 0 || k >= RemoteInputType.values.length) return null;
    double number(Object? v, double min, double max) {
      if (v is! num) return double.nan;
      final d = v.toDouble();
      return d.isFinite && d >= min && d <= max ? d : double.nan;
    }

    final type = RemoteInputType.values[k];
    final x = number(json['x'] ?? 0, 0, 1);
    final y = number(json['y'] ?? 0, 0, 1);
    final dx = number(json['dx'] ?? 0, -10000, 10000);
    final dy = number(json['dy'] ?? 0, -10000, 10000);
    final b = json['b'] ?? 0;
    final m = json['m'] ?? 0;
    final c = json['c'];
    if (x.isNaN || y.isNaN || dx.isNaN || dy.isNaN) return null;
    if (b is! int || b < 0 || b > 4) return null;
    if (m is! int || m < 0 || m > 15) return null;
    if (type == RemoteInputType.key) {
      if (c is! String || c.isEmpty || c.length > maxKeyLength) return null;
    } else if (c != null) {
      return null;
    }
    return RemoteInput(
      type: type,
      x: x,
      y: y,
      button: b,
      deltaX: dx,
      deltaY: dy,
      key: c as String?,
      pressed: json['p'] != false,
      modifiers: m,
    );
  }
}

/// Application hook that turns [RemoteInput] into operating-system input.
///
/// The package cannot do this portably: it needs a desktop plugin, or an
/// accessibility service on Android, and it needs the user's consent. The
/// package only delivers validated events from participants the sharer
/// approved.
abstract interface class RemoteInputInjector {
  /// Applies [input] to the shared surface.
  Future<void> inject(RemoteInput input, {required String fromParticipantId});
}

/// Kind of annotation message.
enum AnnotationKind {
  /// A pen stroke (one or more points).
  stroke,

  /// Erase every stroke of the share.
  clear,

  /// Transient laser pointer position.
  laser,
}

/// A drawing or pointer message over a shared screen.
final class Annotation {
  /// Creates an annotation.
  const Annotation({
    required this.kind,
    this.strokeId = '',
    this.color = 0xFFFF0000,
    this.width = 3,
    this.points = const <List<double>>[],
  });

  /// Message kind.
  final AnnotationKind kind;

  /// Stroke identifier; points sent later with the same id extend the stroke.
  final String strokeId;

  /// ARGB color.
  final int color;

  /// Pen width in logical pixels (0.5 to 64).
  final double width;

  /// Points as `[x, y]` fractions of the shared surface (at most 256).
  final List<List<double>> points;

  /// Most points in one message.
  static const int maxPoints = 256;

  /// Wire form.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'k': kind.index,
        if (strokeId.isNotEmpty) 'i': strokeId,
        'c': color,
        'w': width,
        'p': points,
      };

  /// Parses and validates [json]; null if malformed.
  static Annotation? tryParse(Object? json) {
    if (json is! Map) return null;
    final k = json['k'];
    if (k is! int || k < 0 || k >= AnnotationKind.values.length) return null;
    final id = json['i'] ?? '';
    final c = json['c'] ?? 0xFFFF0000;
    final w = json['w'] ?? 3;
    final p = json['p'] ?? const <Object>[];
    if (id is! String || id.length > 64) return null;
    if (c is! int || c < 0 || c > 0xFFFFFFFF) return null;
    if (w is! num || !w.isFinite || w < 0.5 || w > 64) return null;
    if (p is! List || p.length > maxPoints) return null;
    final points = <List<double>>[];
    for (final entry in p) {
      if (entry is! List || entry.length != 2) return null;
      final x = entry[0];
      final y = entry[1];
      if (x is! num || y is! num) return null;
      final dx = x.toDouble();
      final dy = y.toDouble();
      if (!dx.isFinite || !dy.isFinite || dx < 0 || dx > 1 || dy < 0 || dy > 1) {
        return null;
      }
      points.add(<double>[dx, dy]);
    }
    return Annotation(
      kind: AnnotationKind.values[k],
      strokeId: id,
      color: c,
      width: w.toDouble(),
      points: points,
    );
  }
}
