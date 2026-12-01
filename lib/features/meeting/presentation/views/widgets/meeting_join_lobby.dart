import 'package:flutter/material.dart';
import 'package:quran_meeting/core/utiles/helper/show_messages.dart';
import 'package:quran_meeting/core/widgets/app_surface_card.dart';
import 'package:quran_meeting/core/widgets/app_svg_icon.dart';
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

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(widget.meetingTitle),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AppSurfaceCard(
                padding: const EdgeInsets.all(26),
                borderRadius: 24,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              colorScheme.primary.withValues(alpha: 0.18),
                              colorScheme.primary.withValues(alpha: 0.06),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: colorScheme.primary.withValues(alpha: 0.2),
                          ),
                        ),
                        child: AppSvgIcon(
                          AppIcons.quranLogo,
                          size: 36,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      s.readyToJoin,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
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
                    const SizedBox(height: 24),
                    TextField(
                      controller: _nameController,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _handleJoin(),
                      decoration: InputDecoration(
                        labelText: s.enterYourName,
                        prefixIcon: const Icon(Icons.person_outline_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _LobbyMediaToggle(
                            svgAsset: _audioEnabled
                                ? AppIcons.micOn
                                : AppIcons.micOff,
                            label: _audioEnabled ? s.micOn : s.micOff,
                            selected: _audioEnabled,
                            onTap: () =>
                                setState(() => _audioEnabled = !_audioEnabled),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _LobbyMediaToggle(
                            svgAsset: _videoEnabled
                                ? AppIcons.cameraOn
                                : AppIcons.cameraOff,
                            label: _videoEnabled ? s.cameraOn : s.cameraOff,
                            selected: _videoEnabled,
                            onTap: () =>
                                setState(() => _videoEnabled = !_videoEnabled),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    CustomButton(
                      text: s.joinMeeting,
                      svgAsset: AppIcons.joinCode,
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

class _LobbyMediaToggle extends StatelessWidget {
  const _LobbyMediaToggle({
    required this.svgAsset,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String svgAsset;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primary.withValues(alpha: 0.12)
                : colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? colorScheme.primary.withValues(alpha: 0.5)
                  : colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppSvgIcon(
                svgAsset,
                size: 18,
                color: selected
                    ? colorScheme.primary
                    : colorScheme.onSurface.withValues(alpha: 0.65),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurface.withValues(alpha: 0.78),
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
