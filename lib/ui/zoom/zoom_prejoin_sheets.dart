import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/maglis_link_service.dart';
import '../../core/quran_coordinate.dart';
import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../../meeting/meeting_store.dart';
import '../design/ui_style.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'meeting_name.dart';
import 'room_door.dart';
import 'zoom_palette.dart';
import 'zoom_sheet_chrome.dart';

// ── Camera and microphone before the meeting ─────────────────────────────────

/// The microphone and camera as they will be on entering, and the picture the
/// others are about to see.
class _Devices extends ChangeNotifier {
  bool micOn = !MeetingStore.instance.joinMuted;
  bool cameraOn = MeetingStore.instance.joinWithCamera;
  bool _isStarting = false;
  bool _isBlocked = false;
  bool _isDisposed = false;
  MaglisVideo? _video;

  _Devices() {
    if (cameraOn) unawaited(_open());
  }

  bool get isStarting => _isStarting;

  /// The camera was asked for but the device or the person refused it.
  bool get isBlocked => _isBlocked;
  RTCVideoRenderer? get picture => cameraOn ? _video?.localRenderer : null;

  void toggleMic() {
    micOn = !micOn;
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    cameraOn = !cameraOn;
    _isBlocked = false;
    notifyListeners();
    await (cameraOn ? _open() : _close());
  }

  Future<void> _open() async {
    if (_video != null) return;
    final video = _video = MaglisVideo(onChanged: _changed);
    _isStarting = true;
    final isAllowed = await MaglisPlatform.requestCameraPermission();
    final stream = isAllowed && _video == video
        ? await video.openCamera()
        : null;
    // Switched off again, or the meeting has begun, in the meantime.
    if (_video != video) return;
    _isStarting = false;
    if (stream == null) {
      cameraOn = false;
      _isBlocked = true;
      _video = null;
      unawaited(video.dispose());
    }
    _changed();
  }

  Future<void> _close() async {
    final video = _video;
    _video = null;
    _isStarting = false;
    await video?.dispose();
  }

  /// Lets go of the camera, so the meeting itself can open it. [cameraOn] keeps
  /// what was chosen.
  Future<void> release() async {
    await _close();
    _changed();
  }

  /// Shows the picture again when the meeting could not be entered.
  void resume() {
    if (cameraOn) unawaited(_open());
  }

  void _changed() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_close());
    super.dispose();
  }
}

/// The dark picture with two round buttons that every meeting app shows before
/// you go in.
class _Preview extends StatelessWidget {
  final _Devices devices;
  final TextEditingController name;

  const _Preview({required this.devices, required this.name});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final double height = (MediaQuery.sizeOf(context).height * 0.3).clamp(
      150,
      250,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: height,
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.3),
            radius: 1.2,
            colors: [ZoomPalette.stageElevated, ZoomPalette.stageBg],
          ),
        ),
        child: ListenableBuilder(
          listenable: Listenable.merge([devices, name]),
          builder: (context, _) {
            final picture = devices.picture;
            final String person = name.text.trim();
            final String? note = devices.isBlocked
                ? l10n.prejoinCameraBlocked
                : !devices.cameraOn
                ? l10n.prejoinCameraOff
                : picture == null && devices.isStarting
                ? l10n.prejoinCameraStarting
                : null;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (picture != null)
                  RTCVideoView(
                    picture,
                    mirror: true,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 78),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 34,
                            backgroundColor: person.isEmpty
                                ? ZoomPalette.controlFill
                                : ZoomPalette.avatarColorFor(person),
                            child: person.isEmpty
                                ? const Icon(
                                    Icons.person_rounded,
                                    color: Colors.white,
                                    size: 38,
                                  )
                                : Text(
                                    ZoomPalette.initialsOf(person),
                                    style: UiType.display(
                                      Colors.white,
                                      size: 24,
                                    ),
                                  ),
                          ),
                          if (note != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              note,
                              style: UiType.body(
                                ZoomPalette.textSecondary,
                                size: 14,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                IgnorePointer(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: 78,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.54),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _DeviceButton(
                          icon: devices.micOn
                              ? Icons.mic_rounded
                              : Icons.mic_off_rounded,
                          label: devices.micOn
                              ? l10n.meetingMute
                              : l10n.meetingUnmute,
                          isOff: !devices.micOn,
                          onTap: devices.toggleMic,
                        ),
                        const SizedBox(width: 20),
                        _DeviceButton(
                          icon: devices.cameraOn
                              ? Icons.videocam_rounded
                              : Icons.videocam_off_rounded,
                          label: devices.cameraOn
                              ? l10n.roomStopVideo
                              : l10n.roomStartVideo,
                          isOff: !devices.cameraOn,
                          onTap: () => unawaited(devices.toggleCamera()),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The microphone or the camera, large enough to be found at once. Looks like
/// the round buttons in the meeting.
class _DeviceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isOff;
  final VoidCallback onTap;

  const _DeviceButton({
    required this.icon,
    required this.label,
    required this.isOff,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    style: IconButton.styleFrom(
      backgroundColor: isOff
          ? ZoomPalette.barGlass
          : ZoomPalette.controlFill.withValues(alpha: 0.88),
      foregroundColor: isOff ? ZoomPalette.mutedRed : Colors.white,
      side: BorderSide(
        color: isOff
            ? ZoomPalette.mutedRed.withValues(alpha: 0.45)
            : Colors.white.withValues(alpha: 0.14),
      ),
      fixedSize: const Size.square(58),
    ),
    icon: Icon(icon, size: 28),
  );
}

// ── Shared pieces of these sheets ────────────────────────────────────────────

/// A sheet whose main button stays in reach while the rest scrolls.
class _MeetingSheet extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget button;

  const _MeetingSheet({
    required this.title,
    required this.children,
    required this.button,
  });

  static Future<T?> show<T>(BuildContext context, Widget sheet) =>
      AppSheets.show<T>(context, builder: (_) => sheet);

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final media = MediaQuery.of(context);
    return ZoomSheetFrame(
      backgroundColor: c.surface,
      padding: const EdgeInsets.only(top: 10),
      constraints: BoxConstraints(
        maxHeight: media.size.height - media.padding.top - 12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ZoomSheetHandle(color: c.sub.withValues(alpha: 0.35)),
          AppSheetHeader(title: title),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            child: button,
          ),
        ],
      ),
    );
  }
}

InputDecoration _fieldStyle(
  ZoomSurfaceColors c, {
  required String hint,
  IconData? icon,
  Widget? suffix,
}) => InputDecoration(
  hintText: hint,
  hintStyle: UiType.body(c.sub, size: 15, height: 1.3),
  prefixIcon: icon == null ? null : Icon(icon, size: 21, color: c.sub),
  suffixIcon: suffix,
  counterText: '',
  filled: true,
  fillColor: c.card,
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c.hairline),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c.hairline),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c.accent, width: 1.5),
  ),
);

/// A field that says below itself what is wrong with it, if anything is.
InputDecoration _withError(
  BuildContext context,
  InputDecoration style,
  String? error,
) {
  final Color red = context.colors.red;
  final line = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: red, width: 1.5),
  );
  return style.copyWith(
    errorText: error,
    errorStyle: UiType.body(red, size: 13, height: 1.3),
    errorMaxLines: 2,
    errorBorder: line,
    focusedErrorBorder: line,
  );
}

/// A meeting code as "12 345". The marks around it keep this order: of two
/// Arabic numbers with a space between them, the first would stand on the
/// right, and the code be read as "345 12".
String meetingCodeText(AppLocalizations l10n, String code) =>
    '\u2066\u202D${l10n.digits(MeetingStore.formatCodeSpaced(code))}'
    '\u202C\u2069';

/// Going on would end the meeting they are in, so they should know of it.
class _OtherMeetingNote extends StatelessWidget {
  const _OtherMeetingNote();

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 20, color: c.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.meetingAlreadyInOther,
              style: UiType.body(c.text, size: 14, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// The name others see. Somebody without one finds it first on the page, ready
/// to type.
class _NameField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isFirstTime;

  /// They tried to go in without a name.
  final bool isMissing;
  final bool enabled;
  final TextInputAction action;
  final VoidCallback onChanged;

  const _NameField({
    required this.controller,
    required this.focusNode,
    required this.isFirstTime,
    required this.isMissing,
    this.enabled = true,
    this.action = TextInputAction.done,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: isFirstTime,
      enabled: enabled,
      maxLength: meetingNameLength,
      textCapitalization: TextCapitalization.words,
      textInputAction: action,
      onChanged: (_) => onChanged(),
      style: UiType.body(c.text, height: 1.3),
      decoration: _withError(
        context,
        _fieldStyle(
          c,
          hint: l10n.homeYourName,
          icon: Icons.person_outline_rounded,
        ).copyWith(
          helperText: isFirstTime ? l10n.homeNameHint : null,
          helperStyle: UiType.body(c.sub, size: 13, height: 1.3),
          helperMaxLines: 2,
        ),
        isMissing ? l10n.homeNameHint : null,
      ),
    );
  }
}

/// Rows on a quiet card, like the settings.
class _Group extends StatelessWidget {
  final List<Widget> children;

  const _Group({required this.children});

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    return Material(
      color: c.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

Widget _switchRow(
  ZoomSurfaceColors c, {
  required String title,
  String? subtitle,
  required bool value,
  required ValueChanged<bool> onChanged,
}) => SwitchListTile.adaptive(
  title: Text(title, style: UiType.rowTitle(c.text)),
  subtitle: subtitle == null
      ? null
      : Text(subtitle, style: UiType.body(c.sub, size: 14, height: 1.4)),
  value: value,
  activeTrackColor: c.accent,
  onChanged: onChanged,
);

/// What only few people need, behind one quiet row. Closed, it still says what
/// is not as usual.
class _MoreOptions extends StatefulWidget {
  final List<String> changed;
  final List<Widget> children;

  const _MoreOptions({required this.changed, required this.children});

  @override
  State<_MoreOptions> createState() => _MoreOptionsState();
}

class _MoreOptionsState extends State<_MoreOptions> {
  bool _isOpen = false;

  void _toggle() {
    setState(() => _isOpen = !_isOpen);
    if (!_isOpen) return FocusScope.of(context).unfocus();
    // On a small phone they open below the edge of the sheet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          duration: UiMotion.normal,
          curve: UiMotion.curve,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    return _Group(
      children: [
        MergeSemantics(
          child: Semantics(
            expanded: _isOpen,
            child: ListTile(
              minTileHeight: 56,
              title: Text(
                context.l10n.prejoinMore,
                style: UiType.rowTitle(c.text),
              ),
              subtitle: _isOpen || widget.changed.isEmpty
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final text in widget.changed)
                          Text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiType.body(c.accent, size: 14, height: 1.4),
                          ),
                      ],
                    ),
              trailing: Icon(
                _isOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                color: c.sub,
              ),
              onTap: _toggle,
            ),
          ),
        ),
        if (_isOpen) ...widget.children,
      ],
    );
  }
}

// ── New meeting ──────────────────────────────────────────────────────────────

class ZoomNewMeetingResult {
  final String title;
  final bool videoOn;
  final bool startMuted;
  final bool usePmi;
  final bool asksBeforeJoin;

  const ZoomNewMeetingResult({
    required this.title,
    required this.videoOn,
    required this.startMuted,
    required this.usePmi,
    required this.asksBeforeJoin,
  });
}

class ZoomNewMeetingSheet extends StatefulWidget {
  final String pmiCode;

  const ZoomNewMeetingSheet({super.key, required this.pmiCode});

  static Future<ZoomNewMeetingResult?> show(
    BuildContext context, {
    required String pmiCode,
  }) => _MeetingSheet.show(context, ZoomNewMeetingSheet(pmiCode: pmiCode));

  @override
  State<ZoomNewMeetingSheet> createState() => _ZoomNewMeetingSheetState();
}

class _ZoomNewMeetingSheetState extends State<ZoomNewMeetingSheet> {
  final _devices = _Devices();
  final _title = TextEditingController();
  final _name = TextEditingController(text: MeetingStore.instance.displayName);
  final _nameFocus = FocusNode();

  /// Asked once; later it is changed on the home page.
  late final bool _asksName = _name.text.isEmpty;
  bool _isNameMissing = false;
  bool _usePmi = false;
  bool _asksBeforeJoin = false;
  bool _isLeaving = false;
  final bool _isInOther = MaglisController.instance.inSession;

  @override
  void dispose() {
    _devices.dispose();
    _title.dispose();
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_isLeaving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      _name.clear();
      setState(() => _isNameMissing = true);
      _nameFocus.requestFocus();
      return;
    }
    _isLeaving = true;
    final l10n = context.l10n;
    final store = MeetingStore.instance;
    if (_asksName) {
      MaglisController.instance.setLocalDisplayName(name);
      await store.setDisplayName(name);
    }
    final title = _title.text.trim();
    await _devices.release();
    if (!mounted) return;
    Navigator.pop(
      context,
      ZoomNewMeetingResult(
        title: title.isNotEmpty ? title : l10n.homeMeetingOf(name),
        videoOn: _devices.cameraOn,
        startMuted: !_devices.micOn,
        usePmi: _usePmi,
        asksBeforeJoin: _asksBeforeJoin,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    final String topic = _title.text.trim();
    final String personalId = meetingCodeText(l10n, widget.pmiCode);
    return _MeetingSheet(
      title: l10n.prejoinReady,
      button: AppButton(
        label: l10n.prejoinStart,
        icon: Icons.videocam_rounded,
        onPressed: _start,
      ),
      children: [
        if (_isInOther) const _OtherMeetingNote(),
        if (_asksName) ...[
          _NameField(
            controller: _name,
            focusNode: _nameFocus,
            isFirstTime: true,
            isMissing: _isNameMissing,
            onChanged: () => setState(() => _isNameMissing = false),
          ),
          const SizedBox(height: 12),
        ],
        _Preview(devices: _devices, name: _name),
        const SizedBox(height: 14),
        _MoreOptions(
          changed: [
            if (topic.isNotEmpty) topic,
            if (_usePmi) '${l10n.homePersonalId} $personalId',
            if (_asksBeforeJoin) l10n.roomAskToJoin,
          ],
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: TextField(
                controller: _title,
                maxLength: 60,
                textInputAction: TextInputAction.done,
                style: UiType.body(c.text, height: 1.3),
                decoration: _fieldStyle(
                  c,
                  hint: l10n.prejoinTopic,
                  icon: Icons.edit_note_rounded,
                ).copyWith(fillColor: c.surface),
              ),
            ),
            _switchRow(
              c,
              title: l10n.prejoinUsePersonal,
              subtitle: personalId,
              value: _usePmi,
              onChanged: (value) => setState(() => _usePmi = value),
            ),
            _switchRow(
              c,
              title: l10n.roomAskToJoin,
              value: _asksBeforeJoin,
              onChanged: (value) => setState(() => _asksBeforeJoin = value),
            ),
          ],
        ),
      ],
    );
  }
}

// ── Join ─────────────────────────────────────────────────────────────────────

/// Lets only the five digits of a code into its field, and finds them in
/// whatever is pasted: a link, a whole invitation, or "49 882".
class _CodeFormatter extends TextInputFormatter {
  static const int _length = 5;

  /// How a link begins that somebody types letter by letter.
  static const List<String> _linkStarts = ['https://', 'http://', 'natlu'];
  static final RegExp _notDigits = RegExp('[^0-9٠-٩۰-۹०-९০-৯]');
  static final RegExp _separators = RegExp(r'[\s\-\u200E\u200F\u202A-\u202E\u2066-\u2069]');

  /// A field of one line loses the line breaks of an invitation, so the text
  /// after a link sticks to its code.
  static final RegExp _codeInLink = RegExp(r'([/=]\d{5})(?!\d)');

  /// What came in has no code in it. More than one letter was pasted.
  final void Function({required bool isPasted}) onRefused;

  const _CodeFormatter({required this.onRefused});

  static String? codeIn(String text) => MeetingStore.extractCode(
    QuranTypography.toWesternDigits(
      text,
    ).replaceAllMapped(_codeInLink, (m) => '${m[1]} '),
  );

  /// What was put in where the cursor or the selection was, or everything when
  /// that cannot be told.
  static String _added(TextEditingValue before, TextEditingValue after) {
    final selection = before.selection;
    if (!selection.isValid) return after.text;
    final head = selection.textBefore(before.text);
    final tail = selection.textAfter(before.text);
    return after.text.length >= head.length + tail.length &&
            after.text.startsWith(head) &&
            after.text.endsWith(tail)
        ? after.text.substring(head.length, after.text.length - tail.length)
        : after.text;
  }

  static TextEditingValue _whole(String code) => TextEditingValue(
    text: code,
    selection: TextSelection.collapsed(offset: code.length),
  );

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final String text = newValue.text;
    final String added = _added(oldValue, newValue);
    // First, as an older code may still be in the field.
    if (codeIn(added) case final code?) return _whole(code);
    final bool isShorter = text.length < oldValue.text.length;

    final String typed = QuranTypography.toWesternDigits(text).toLowerCase();
    if (typed.isNotEmpty &&
        _linkStarts.any((l) => l.startsWith(typed) || typed.startsWith(l))) {
      final uri = Uri.tryParse(
        typed.contains('://') ? typed : 'https://$typed',
      );
      final code = uri == null ? null : MaglisLinkService.extractRoomCode(uri);
      if (code != null) return _whole(code);
      if (isShorter || added.length <= 1) return newValue;
    }

    final String digits = text.replaceAll(_notDigits, '');
    final bool hasLetters = text
        .replaceAll(_separators, '')
        .contains(_notDigits);
    if (digits.length > _length || (hasLetters && !isShorter)) {
      // One digit too many is only left out.
      if (hasLetters || added.length > 1) {
        onRefused(isPasted: added.length > 1);
      }
      return oldValue;
    }
    if (digits == text) return newValue;
    final int end = newValue.selection.end.clamp(0, text.length);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(
        offset: text.substring(0, end).replaceAll(_notDigits, '').length,
      ),
    );
  }
}

typedef MeetingJoiner =
    Future<MaglisJoinResult> Function({
      required String code,
      required String displayName,
      required bool videoOn,
      required bool startMuted,
    });

class ZoomJoinSheet extends StatefulWidget {
  final String? initialCode;
  final String initialName;
  final MeetingJoiner onJoin;

  const ZoomJoinSheet({
    super.key,
    this.initialCode,
    required this.initialName,
    required this.onJoin,
  });

  static Future<bool> show(
    BuildContext context, {
    String? initialCode,
    required String initialName,
    required MeetingJoiner onJoin,
  }) async =>
      await _MeetingSheet.show<bool>(
        context,
        ZoomJoinSheet(
          initialCode: initialCode,
          initialName: initialName,
          onJoin: onJoin,
        ),
      ) ??
      false;

  @override
  State<ZoomJoinSheet> createState() => _ZoomJoinSheetState();
}

class _ZoomJoinSheetState extends State<ZoomJoinSheet> {
  final _devices = _Devices();
  late final _code = TextEditingController(text: widget.initialCode);
  late final _name = TextEditingController(text: widget.initialName);
  final _nameFocus = FocusNode();

  /// The first time it comes before everything else; later it is filled in.
  late final bool _asksName = widget.initialName.isEmpty;
  bool _isNameMissing = false;
  bool _isJoining = false;
  final bool _isInOther = MaglisController.instance.inSession;

  /// What is wrong with the code, and what else went wrong.
  String? _codeError;
  String? _error;

  @override
  void dispose() {
    WaitingAtDoor.leave();
    _devices.dispose();
    _code.dispose();
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  String? get _validCode => _CodeFormatter.codeIn(_code.text);

  void _refuse({required bool isPasted}) {
    final l10n = context.l10n;
    setState(
      () => _codeError = isPasted ? l10n.meetingNoCode : l10n.meetingEnterCode,
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final code = _CodeFormatter.codeIn(data?.text ?? '');
    if (code == null) return _refuse(isPasted: true);
    setState(() {
      _code.text = code;
      _codeError = _error = null;
    });
  }

  Future<void> _submit() async {
    if (_isJoining) return;
    final code = _validCode;
    if (code == null) return _refuse(isPasted: false);
    if (_name.text.trim().isEmpty) {
      _name.clear();
      setState(() => _isNameMissing = true);
      _nameFocus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isJoining = true;
      _codeError = _error = null;
    });
    await _devices.release();
    final result = await widget.onJoin(
      code: code,
      displayName: _name.text.trim(),
      videoOn: _devices.cameraOn,
      startMuted: !_devices.micOn,
    );
    if (!mounted) return;
    if (result == MaglisJoinResult.success) {
      Navigator.pop(context, true);
      return;
    }
    _devices.resume();
    final l10n = context.l10n;
    setState(() {
      _isJoining = false;
      _codeError = result == MaglisJoinResult.notFound
          ? l10n.meetingNotFound
          : null;
      _error = switch (result) {
        MaglisJoinResult.notFound => null,
        MaglisJoinResult.full => l10n.meetingFullMax,
        MaglisJoinResult.denied => l10n.joinDeclined,
        _ => l10n.meetingJoinFailed,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    final Color red = context.colors.red;
    final name = _NameField(
      controller: _name,
      focusNode: _nameFocus,
      isFirstTime: _asksName,
      isMissing: _isNameMissing,
      enabled: !_isJoining,
      action: _asksName && _validCode == null
          ? TextInputAction.next
          : TextInputAction.done,
      onChanged: () => setState(() => _isNameMissing = false),
    );
    return _MeetingSheet(
      title: l10n.prejoinReadyJoin,
      button: AppButton(
        label: l10n.meetingJoin,
        icon: _isJoining ? null : Icons.login_rounded,
        onPressed: _validCode != null && !_isJoining ? _submit : null,
      ),
      children: [
        if (_isInOther) const _OtherMeetingNote(),
        if (_asksName) ...[name, const SizedBox(height: 12)],
        TextField(
          controller: _code,
          enabled: !_isJoining,
          autofocus: !_asksName && widget.initialCode == null,
          keyboardType: TextInputType.number,
          inputFormatters: [_CodeFormatter(onRefused: _refuse)],
          autocorrect: false,
          enableSuggestions: false,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() => _codeError = _error = null),
          onSubmitted: (_) => _submit(),
          style: UiType.number(c.text, size: 22, letterSpacing: 3),
          decoration: _withError(
            context,
            _fieldStyle(
              c,
              hint: l10n.homeEnterCode,
              suffix: IconButton(
                tooltip: l10n.meetingPaste,
                constraints: const BoxConstraints(
                  minWidth: 48,
                  minHeight: 48,
                ),
                icon: Icon(Icons.content_paste_rounded, color: c.accent),
                onPressed: _isJoining ? null : _paste,
              ),
            ).copyWith(
              // Not as wide apart as the digits.
              hintStyle: UiType.body(
                c.sub,
                size: 15,
                height: 1.3,
              ).copyWith(letterSpacing: 0),
            ),
            _codeError,
          ),
        ),
        if (_error case final error?) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: red.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(UiRadius.lg),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 20, color: red),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    error,
                    style: UiType.body(red, size: 14, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_isJoining) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(UiRadius.pill),
            child: LinearProgressIndicator(
              minHeight: 4,
              color: c.accent,
              backgroundColor: c.card,
            ),
          ),
          WaitingAtDoor(color: c.text),
        ],
        const SizedBox(height: 12),
        _Preview(devices: _devices, name: _name),
        if (!_asksName) ...[const SizedBox(height: 12), name],
      ],
    );
  }
}

// ── Schedule ─────────────────────────────────────────────────────────────────

class ZoomScheduleSheet extends StatefulWidget {
  final MeetingScheduleItem? initial;

  const ZoomScheduleSheet({super.key, this.initial});

  static Future<MeetingScheduleItem?> show(
    BuildContext context, {
    MeetingScheduleItem? initial,
  }) => _MeetingSheet.show(context, ZoomScheduleSheet(initial: initial));

  @override
  State<ZoomScheduleSheet> createState() => _ZoomScheduleSheetState();
}

class _ZoomScheduleSheetState extends State<ZoomScheduleSheet> {
  static const _modes = [
    MeetingRecurrenceType.weekly,
    MeetingRecurrenceType.once,
    MeetingRecurrenceType.monthly,
  ];

  late final _title = TextEditingController(text: widget.initial?.title ?? '');
  late final String _code =
      widget.initial?.code ?? MeetingStore.generateRoomCode();
  late TimeOfDay _time = widget.initial != null
      ? TimeOfDay(hour: widget.initial!.hour, minute: widget.initial!.minute)
      : TimeOfDay.fromDateTime(
          DateTime.now().add(const Duration(hours: 1)),
        ).replacing(minute: 0);
  late DateTime _date =
      DateTime.tryParse(widget.initial?.onceDate ?? '') ??
      DateUtils.dateOnly(DateTime.now());
  late MeetingRecurrenceType _recurrence = switch (widget.initial?.recurrence) {
    final rec? when _modes.contains(rec) => rec,
    _ => MeetingRecurrenceType.weekly,
  };
  late final Set<int> _weekdays =
      widget.initial != null && widget.initial!.weekdays.isNotEmpty
      ? {...widget.initial!.weekdays}
      : {DateTime.now().weekday};
  late final Set<int> _monthDays =
      widget.initial != null && widget.initial!.monthDays.isNotEmpty
      ? {...widget.initial!.monthDays}
      : {DateTime.now().day};
  late bool _cameraOn =
      widget.initial?.hostVideoOn ?? MeetingStore.instance.joinWithCamera;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null && mounted) setState(() => _time = picked);
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(today) ? today : _date,
      firstDate: today,
      lastDate: DateTime(today.year + 5),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  /// One day always stays chosen.
  void _toggle(Set<int> days, int day) => setState(() {
    if (!days.add(day) && days.length > 1) days.remove(day);
  });

  static String _dateKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  void _save() {
    final title = _title.text.trim();
    Navigator.pop(
      context,
      MeetingScheduleItem(
        code: _code,
        title: title.isNotEmpty ? title : context.l10n.scheduleDefaultTitle,
        hour: _time.hour,
        minute: _time.minute,
        recurrence: _recurrence,
        onceDate: _recurrence == MeetingRecurrenceType.once
            ? _dateKey(_date)
            : null,
        weekdays: _recurrence == MeetingRecurrenceType.weekly
            ? (_weekdays.toList()..sort())
            : const [],
        monthDays: _recurrence == MeetingRecurrenceType.monthly
            ? (_monthDays.toList()..sort())
            : const [],
        hostVideoOn: _cameraOn,
      ),
    );
  }

  Widget _day(
    ZoomSurfaceColors c, {
    required String label,
    String? name,
    required bool isOn,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    selected: isOn,
    label: name,
    excludeSemantics: name != null,
    child: SizedBox(
      width: 48,
      height: 48,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Center(
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isOn ? c.accent : c.surface,
              shape: BoxShape.circle,
              border: isOn ? null : Border.all(color: c.hairline),
            ),
            child: Text(
              label,
              textScaler: TextScaler.noScaling,
              style: UiType.display(
                isOn ? context.colors.onPrimary : c.text,
                size: 13.5,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _valueRow(
    ZoomSurfaceColors c, {
    required IconData icon,
    required String title,
    required String value,
    VoidCallback? onTap,
  }) => ListTile(
    leading: Icon(icon, color: c.accent, size: 22),
    title: Text(title, style: UiType.rowTitle(c.text)),
    trailing: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 150),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerEnd,
        child: Text(
          value,
          maxLines: 1,
          style: UiType.display(onTap == null ? c.text : c.accent, size: 15),
        ),
      ),
    ),
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    final material = MaterialLocalizations.of(context);
    final names = [
      l10n.scheduleWeekly,
      l10n.scheduleOnce,
      l10n.scheduleMonthly,
    ];
    // The week starts where the reader's calendar starts it.
    final week = [
      for (int i = 0; i < 7; i++) (material.firstDayOfWeekIndex + i) % 7,
    ];
    return _MeetingSheet(
      title: widget.initial == null ? l10n.scheduleTitle : l10n.homeEdit,
      button: AppButton(
        label: l10n.save,
        icon: Icons.event_available_rounded,
        onPressed: _save,
      ),
      children: [
        TextField(
          controller: _title,
          maxLength: 60,
          style: UiType.body(c.text, height: 1.3),
          decoration: _fieldStyle(
            c,
            hint: l10n.scheduleTopicHint,
            icon: Icons.edit_note_rounded,
          ),
        ),
        const SizedBox(height: 12),
        AppSegmentedPillSelector(
          labels: names,
          selected: _modes.indexOf(_recurrence),
          c: context.colors,
          onSelected: (i) => setState(() => _recurrence = _modes[i]),
        ),
        const SizedBox(height: 12),
        _Group(
          children: [
            if (_recurrence == MeetingRecurrenceType.weekly)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 2,
                  runSpacing: 2,
                  children: [
                    for (final i in week)
                      _day(
                        c,
                        label: material.narrowWeekdays[i],
                        name: material
                            .formatFullDate(DateTime(2023, 1, 1 + i))
                            .split(RegExp('[,،]'))
                            .first,
                        isOn: _weekdays.contains(i == 0 ? 7 : i),
                        onTap: () => _toggle(_weekdays, i == 0 ? 7 : i),
                      ),
                  ],
                ),
              ),
            if (_recurrence == MeetingRecurrenceType.monthly)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (int day = 1; day <= 31; day++)
                      _day(
                        c,
                        label: l10n.digits(day),
                        isOn: _monthDays.contains(day),
                        onTap: () => _toggle(_monthDays, day),
                      ),
                  ],
                ),
              ),
            if (_recurrence == MeetingRecurrenceType.once)
              _valueRow(
                c,
                icon: Icons.calendar_today_rounded,
                title: l10n.scheduleDate,
                value: material.formatMediumDate(_date),
                onTap: _pickDate,
              ),
            _valueRow(
              c,
              icon: Icons.schedule_rounded,
              title: l10n.scheduleTime,
              value: _time.format(context),
              onTap: _pickTime,
            ),
            _valueRow(
              c,
              icon: Icons.tag_rounded,
              title: l10n.meetingId,
              value: meetingCodeText(l10n, _code),
            ),
            _switchRow(
              c,
              title: l10n.scheduleCamera,
              value: _cameraOn,
              onChanged: (value) => setState(() => _cameraOn = value),
            ),
          ],
        ),
      ],
    );
  }
}
