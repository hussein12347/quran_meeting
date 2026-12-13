import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaDeviceInfo;

import '../../models/participant_info.dart';
import '../meeting_ui_config.dart';
import 'meeting_ui_scope.dart';

/// Header of a meeting panel: an icon, optional trailing widgets, close.
class MeetingPanelHeader extends StatelessWidget {
  /// Creates a header.
  const MeetingPanelHeader({
    super.key,
    required this.icon,
    this.title,
    this.trailing = const [],
    this.onClose,
  });

  /// What the panel is about.
  final Widget icon;

  /// Heading next to the icon.
  final String? title;

  /// Extra widgets before the close button.
  final List<Widget> trailing;

  /// Close handler; null hides the button.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: scope.theme.foreground,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ...trailing,
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              icon: scope.icon(MeetingIconKind.close,
                  color: scope.theme.foreground.withValues(alpha: 0.7)),
            ),
        ],
      ),
    );
  }
}

String _nameOf(ParticipantInfo p) => p.displayName?.trim().isNotEmpty == true
    ? p.displayName!.trim()
    : p.id.substring(0, p.id.length.clamp(0, 6));

/// The built-in chat.
class MeetingChatPanel extends StatefulWidget {
  /// Creates the panel.
  const MeetingChatPanel({super.key, this.onClose});

  /// Close handler.
  final VoidCallback? onClose;

  @override
  State<MeetingChatPanel> createState() => _MeetingChatPanelState();
}

class _MeetingChatPanelState extends State<MeetingChatPanel> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submit(MeetingUiScope scope) {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    scope.controller.sendChatMessage(text);
  }

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final theme = scope.theme;
    final accent = theme.accentOf(context);
    final messages = scope.controller.chatMessages;
    final muted = theme.foreground.withValues(alpha: 0.6);

    return ColoredBox(
      color: theme.panel,
      child: Column(
        children: [
          MeetingPanelHeader(
            icon: scope.icon(MeetingIconKind.chat, color: accent),
            title: scope.texts.chat,
            onClose: widget.onClose,
          ),
          Divider(height: 1, color: theme.foreground.withValues(alpha: 0.08)),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        scope.icon(MeetingIconKind.empty,
                            color: theme.foreground.withValues(alpha: 0.25),
                            size: 48),
                        const SizedBox(height: 10),
                        Text(scope.texts.noMessages,
                            style: TextStyle(color: muted)),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[messages.length - 1 - index];
                      return Align(
                        alignment: msg.isSelf
                            ? AlignmentDirectional.centerEnd
                            : AlignmentDirectional.centerStart,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          constraints: const BoxConstraints(maxWidth: 260),
                          decoration: BoxDecoration(
                            color: msg.isSelf ? accent : theme.button,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!msg.isSelf) ...[
                                Text(
                                  msg.senderName,
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                              ],
                              Text(
                                msg.text,
                                style: TextStyle(color: theme.foreground),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Divider(height: 1, color: theme.foreground.withValues(alpha: 0.08)),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submit(scope),
                    style: TextStyle(color: theme.foreground),
                    cursorColor: accent,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: scope.texts.messageHint,
                      hintStyle: TextStyle(color: muted),
                      filled: true,
                      fillColor: theme.button,
                      prefixIcon: Padding(
                        padding: const EdgeInsets.all(10),
                        child: scope.icon(MeetingIconKind.chat,
                            color: muted, size: 18),
                      ),
                      prefixIconConstraints:
                          const BoxConstraints(minWidth: 38, minHeight: 38),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                MeetingIconButton(
                  icon: scope.icon(MeetingIconKind.send, size: 19),
                  active: true,
                  onPressed: () => _submit(scope),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Everybody in the room with their microphone and camera state.
class MeetingParticipantsPanel extends StatelessWidget {
  /// Creates the panel.
  const MeetingParticipantsPanel({super.key, this.onClose});

  /// Close handler.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final theme = scope.theme;
    final accent = theme.accentOf(context);
    final participants = scope.controller.participants;
    final dim = theme.foreground.withValues(alpha: 0.45);

    return ColoredBox(
      color: theme.panel,
      child: Column(
        children: [
          MeetingPanelHeader(
            icon: scope.icon(MeetingIconKind.participants, color: accent),
            title: '${scope.texts.participants} (${participants.length})',
            onClose: onClose,
          ),
          Divider(height: 1, color: theme.foreground.withValues(alpha: 0.08)),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: participants.length,
              itemBuilder: (context, index) {
                final p = participants[index];
                final name = _nameOf(p);
                final micOff = !p.audioEnabled || p.audioMuted;
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: accent.withValues(alpha: 0.18),
                    child: Text(
                      name.characters.first.toUpperCase(),
                      style:
                          TextStyle(color: accent, fontWeight: FontWeight.w700),
                    ),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: theme.foreground),
                        ),
                      ),
                      if (p.isHost) ...[
                        const SizedBox(width: 6),
                        scope.icon(MeetingIconKind.host,
                            color: Colors.amber.shade300, size: 16),
                      ],
                      if (p.isSelf) ...[
                        const SizedBox(width: 6),
                        Text('(${scope.texts.you})',
                            style: TextStyle(color: dim)),
                      ],
                    ],
                  ),
                  subtitle: p.isHost
                      ? Text(scope.texts.host,
                          style: TextStyle(color: dim, fontSize: 12))
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      scope.icon(
                        micOff ? MeetingIconKind.micOff : MeetingIconKind.micOn,
                        color: micOff ? theme.danger : accent,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      scope.icon(
                        p.videoEnabled
                            ? MeetingIconKind.cameraOn
                            : MeetingIconKind.cameraOff,
                        color: p.videoEnabled ? accent : dim,
                        size: 18,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Microphone, speaker and camera pickers.
class MeetingDevicesPanel extends StatefulWidget {
  /// Creates the panel.
  const MeetingDevicesPanel({super.key});

  @override
  State<MeetingDevicesPanel> createState() => _MeetingDevicesPanelState();
}

class _MeetingDevicesPanelState extends State<MeetingDevicesPanel> {
  bool _refreshed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_refreshed) return;
    _refreshed = true;
    // Fresh labels: systems only name devices after permission.
    final controller = MeetingUiScope.of(context).controller;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => controller.refreshDevices());
  }

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final c = scope.controller;
    List<MediaDeviceInfo> ofKind(String kind) =>
        c.devices.where((d) => d.kind == kind).toList();

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                scope.icon(MeetingIconKind.devices,
                    color: scope.theme.accentOf(context), size: 22),
                const SizedBox(width: 10),
                Text(
                  scope.texts.devices,
                  style: TextStyle(
                    color: scope.theme.foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            _DeviceSection(
              icon: MeetingIconKind.micOn,
              title: scope.texts.microphone,
              devices: ofKind('audioinput'),
              selectedId: c.selectedMicId,
              onSelected: c.selectMicrophone,
            ),
            _DeviceSection(
              icon: MeetingIconKind.speaker,
              title: scope.texts.speaker,
              devices: ofKind('audiooutput'),
              selectedId: c.selectedSpeakerId,
              onSelected: c.selectSpeaker,
            ),
            _DeviceSection(
              icon: MeetingIconKind.cameraOn,
              title: scope.texts.camera,
              devices: ofKind('videoinput'),
              selectedId: c.selectedCameraId,
              onSelected: c.selectCamera,
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceSection extends StatelessWidget {
  const _DeviceSection({
    required this.icon,
    required this.title,
    required this.devices,
    required this.selectedId,
    required this.onSelected,
  });

  final MeetingIconKind icon;
  final String title;
  final List<MediaDeviceInfo> devices;
  final String? selectedId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final fg = scope.theme.foreground;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            scope.icon(icon, color: fg.withValues(alpha: 0.7), size: 18),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(color: fg, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        if (devices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              scope.texts.noDevices,
              style: TextStyle(color: fg.withValues(alpha: 0.5)),
            ),
          )
        else ...[
          _DeviceTile(
            label: scope.texts.systemDefault,
            value: null,
            selected: selectedId == null,
            onSelected: onSelected,
          ),
          for (final device in devices)
            _DeviceTile(
              label:
                  device.label.isNotEmpty ? device.label : device.deviceId,
              value: device.deviceId,
              selected: selectedId == device.deviceId,
              onSelected: onSelected,
            ),
        ],
      ],
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.label,
    required this.value,
    required this.selected,
    required this.onSelected,
  });

  /// Device name as reported by the system.
  final String label;
  final String? value;
  final bool selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final fg = scope.theme.foreground;
    return InkWell(
      onTap: () => onSelected(value),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 18,
              color: selected
                  ? scope.theme.accentOf(context)
                  : fg.withValues(alpha: 0.4),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: selected ? fg : fg.withValues(alpha: 0.7)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The connection log with copy and clear.
class MeetingLogsPanel extends StatelessWidget {
  /// Creates the panel.
  const MeetingLogsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = MeetingUiScope.of(context);
    final c = scope.controller;
    final logs = c.logs;
    final fg = scope.theme.foreground;
    return SafeArea(
      child: Column(
        children: [
          MeetingPanelHeader(
            icon: scope.icon(MeetingIconKind.connectionLog,
                color: Colors.greenAccent),
            title: scope.texts.connectionLog,
            trailing: [
              IconButton(
                onPressed: logs.isEmpty
                    ? null
                    : () => Clipboard.setData(
                        ClipboardData(text: logs.reversed.join('\n'))),
                icon: scope.icon(MeetingIconKind.copy,
                    color: fg.withValues(alpha: 0.75)),
              ),
              IconButton(
                onPressed: logs.isEmpty ? null : c.clearLogs,
                icon: scope.icon(MeetingIconKind.clear,
                    color: fg.withValues(alpha: 0.75)),
              ),
            ],
            onClose: () => Navigator.maybePop(context),
          ),
          Divider(height: 1, color: fg.withValues(alpha: 0.08)),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: logs.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SelectableText(
                  logs[index],
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: fg.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
