import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quran_meeting/core/helpers/adaptive_layout.dart';
import 'package:quran_meeting/core/helpers/show_message.dart';
import 'package:quran_meeting/core/widgets/custom_button.dart';
import 'package:quran_meeting/meeting/meeting_controller.dart';
import 'package:quran_meeting/meeting/meeting_session.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_desktop_layout.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_join_lobby.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_logs_sheet.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_mobile_layout.dart';
import 'package:quran_meeting/meeting/views/widgets/meeting_tablet_layout.dart';
import 'package:quran_meeting/schedule/models/scheduled_meeting.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:share_plus/share_plus.dart';

class MeetingView extends StatefulWidget {
  const MeetingView({super.key, required this.meeting});

  final ScheduledMeeting meeting;

  @override
  State<MeetingView> createState() => _MeetingViewState();
}

class _MeetingViewState extends State<MeetingView> {
  MeetingSidePanel _activePanel = MeetingSidePanel.none;
  MeetingController? _controller;
  String? _displayName;
  bool _initialAudio = true;
  bool _initialVideo = false;
  String? _lastShownActionError;
  bool _hasPopped = false;

  @override
  void dispose() {
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final controller = _controller;
    if (controller == null || !mounted) return;

    final actionError = controller.actionError;
    if (actionError == null) {
      _lastShownActionError = null;
    } else if (actionError != _lastShownActionError) {
      _lastShownActionError = actionError;
      ShowMessage.showToast(actionError, context: context);
    }

    if (controller.isEnded && !_hasPopped) {
      _hasPopped = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final navigator = Navigator.of(context);
        final currentRoute = ModalRoute.of(context);
        if (currentRoute != null && currentRoute.isActive) {
          navigator.popUntil((route) => route == currentRoute);
          navigator.maybePop();
        }
      });
    }
  }

  void _join({
    required String displayName,
    required bool audioEnabled,
    required bool videoEnabled,
  }) {
    final controller = MeetingController(meeting: widget.meeting)
      ..addListener(_onControllerChanged);
    setState(() {
      _displayName = displayName;
      _initialAudio = audioEnabled;
      _initialVideo = videoEnabled;
      _controller = controller;
    });
    controller.joinOrStart(
      displayName: displayName,
      audioEnabled: audioEnabled,
      videoEnabled: videoEnabled,
    );
  }

  Future<void> _shareLink(BuildContext context) async {
    final s = S.of(context);
    final shareText = widget.meeting.toShareText();
    await Clipboard.setData(ClipboardData(text: shareText));
    if (context.mounted) {
      ShowMessage.showToast(
        s.linkCopied,
        backgroundColor: Colors.green,
        context: context,
      );
    }
    await SharePlus.instance.share(ShareParams(text: shareText));
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return MeetingJoinLobby(
        meetingTitle: widget.meeting.title,
        onJoin:
            ({
              required String displayName,
              required bool audioEnabled,
              required bool videoEnabled,
            }) {
              _join(
                displayName: displayName,
                audioEnabled: audioEnabled,
                videoEnabled: videoEnabled,
              );
            },
      );
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = S.of(context);
        if (controller.phase == MeetingPhase.connected) {
          final canTwoPage = MediaQuery.sizeOf(context).width >= 820;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            controller.reportSelfTwoPageCapability(canTwoPage);
          });
        }

        return Scaffold(
          backgroundColor: const Color(0xFF0E1014),
          body: SafeArea(
            child: switch (controller.phase) {
              MeetingPhase.connecting => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(
                      s.connectingToMeeting,
                      style: Theme.of(context).textTheme.bodyLarge
                          ?.copyWith(color: Colors.white),
                    ),
                  ],
                ),
              ),
              MeetingPhase.waitingForHost => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 20),
                        Text(
                          s.waitingForHost,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: Colors.white),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          s.autoJoiningWhenHostStarts,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: Colors.white70),
                        ),
                        const SizedBox(height: 22),
                        CustomButton(
                          text: s.connectionLog,
                          icon: Icons.terminal_rounded,
                          isOutlined: true,
                          onPressed: () =>
                              showMeetingLogsSheet(context, controller),
                        ),
                        const SizedBox(height: 10),
                        CustomButton(
                          text: s.leaveMeeting,
                          isOutlined: true,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              MeetingPhase.failed => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.hourglass_empty_rounded,
                          size: 48,
                          color: Colors.amber,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          widget.meeting.isHost
                              ? (controller.errorMessage ?? '')
                              : s.waitingForHost,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: Colors.white),
                        ),
                        const SizedBox(height: 20),
                        CustomButton(
                          text: s.retry,
                          onPressed: () => controller.joinOrStart(
                            displayName: _displayName!,
                            audioEnabled: _initialAudio,
                            videoEnabled: _initialVideo,
                          ),
                        ),
                        const SizedBox(height: 10),
                        CustomButton(
                          text: s.connectionLog,
                          icon: Icons.terminal_rounded,
                          isOutlined: true,
                          onPressed: () =>
                              showMeetingLogsSheet(context, controller),
                        ),
                        const SizedBox(height: 10),
                        CustomButton(
                          text: s.leaveMeeting,
                          isOutlined: true,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              MeetingPhase.connected => AdaptiveLayout(
                mobileLayout: (_) => MeetingMobileLayout(
                  session: controller.session!,
                  controller: controller,
                  meetingTitle: widget.meeting.title,
                  onShareLink: () => _shareLink(context),
                ),
                tabletLayout: (_) => MeetingTabletLayout(
                  session: controller.session!,
                  controller: controller,
                  meetingTitle: widget.meeting.title,
                  activePanel: _activePanel,
                  onPanelChanged: (panel) {
                    controller.setChatOpen(panel == MeetingSidePanel.chat);
                    setState(() => _activePanel = panel);
                  },
                  onShareLink: () => _shareLink(context),
                ),
                desktopLayout: (_) => MeetingDesktopLayout(
                  session: controller.session!,
                  controller: controller,
                  meetingTitle: widget.meeting.title,
                  activePanel: _activePanel,
                  onPanelChanged: (panel) {
                    controller.setChatOpen(panel == MeetingSidePanel.chat);
                    setState(() => _activePanel = panel);
                  },
                  onShareLink: () => _shareLink(context),
                ),
              ),
              MeetingPhase.ended => const SizedBox.shrink(),
            },
          ),
        );
      },
    );
  }
}
