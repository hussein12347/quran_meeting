import 'package:flutter/material.dart';
import 'package:quran_meeting/core/utiles/helper/show_messages.dart';
import 'package:quran_meeting/core/widgets/custom_button.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MeetingJoinLobby extends StatefulWidget {
  const MeetingJoinLobby({
    super.key,
    required this.meetingTitle,
    required this.onJoin,
  });

  final String meetingTitle;
  final void Function({
    required String displayName,
    required bool audioEnabled,
    required bool videoEnabled,
  })
  onJoin;

  @override
  State<MeetingJoinLobby> createState() => _MeetingJoinLobbyState();
}

class _MeetingJoinLobbyState extends State<MeetingJoinLobby> {
  static const String _displayNameKey = 'userDisplayName';
  final _nameController = TextEditingController();
  bool _audioEnabled = true;
  bool _videoEnabled = false;

  @override
  void initState() {
    super.initState();
    _loadSavedName();
  }

  Future<void> _loadSavedName() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_displayNameKey);
    if (saved != null && saved.isNotEmpty && mounted) {
      _nameController.text = saved;
    }
  }

  Future<void> _handleJoin() async {
    final s = S.of(context);
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ShowMessage.showToast(s.nameRequired, context: context);
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_displayNameKey, name);

    widget.onJoin(
      displayName: name,
      audioEnabled: _audioEnabled,
      videoEnabled: _videoEnabled,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: Text(widget.meetingTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(
                      alpha: isDark ? 0.25 : 0.45,
                    ),
                  ),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CircleAvatar(
                      radius: 32,
                      backgroundColor: colorScheme.primary.withValues(
                        alpha: 0.12,
                      ),
                      child: Icon(
                        Icons.videocam_rounded,
                        size: 32,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      s.readyToJoin,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.meetingTitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                    const SizedBox(height: 22),
                    TextField(
                      controller: _nameController,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _handleJoin(),
                      decoration: InputDecoration(
                        labelText: s.enterYourName,
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FilterChip(
                          avatar: Icon(
                            _audioEnabled
                                ? Icons.mic_rounded
                                : Icons.mic_off_rounded,
                            size: 18,
                          ),
                          label: Text(s.micOn),
                          selected: _audioEnabled,
                          onSelected: (v) =>
                              setState(() => _audioEnabled = v),
                        ),
                        const SizedBox(width: 12),
                        FilterChip(
                          avatar: Icon(
                            _videoEnabled
                                ? Icons.videocam_rounded
                                : Icons.videocam_off_rounded,
                            size: 18,
                          ),
                          label: Text(s.cameraOn),
                          selected: _videoEnabled,
                          onSelected: (v) =>
                              setState(() => _videoEnabled = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    CustomButton(
                      text: s.joinMeeting,
                      icon: Icons.login_rounded,
                      onPressed: _handleJoin,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
