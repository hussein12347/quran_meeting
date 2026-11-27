import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:quran_meeting/core/utiles/helper/adaptive_layout_widget.dart';
import 'package:quran_meeting/core/utiles/helper/show_messages.dart';
import 'package:quran_meeting/core/widgets/custom_button.dart';
import 'package:quran_meeting/features/meeting/data/services/p2p_meeting_service.dart';
import 'package:quran_meeting/features/meeting/presentation/manger/cubit/meeting_cubit.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_desktop_layout.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_join_lobby.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_logs_sheet.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_mobile_layout.dart';
import 'package:quran_meeting/features/meeting/presentation/views/widgets/meeting_tablet_layout.dart';
import 'package:quran_meeting/features/schedule/data/models/scheduled_meeting_item_model.dart';
import 'package:quran_meeting/generated/l10n.dart';
import 'package:share_plus/share_plus.dart';

class MeetingView extends StatefulWidget {
  const MeetingView({super.key, required this.meeting});

  final ScheduledMeetingItemModel meeting;

  @override
  State<MeetingView> createState() => _MeetingViewState();
}

class _MeetingViewState extends State<MeetingView> {
  MeetingSidePanel _activePanel = MeetingSidePanel.none;
  String? _displayName;
  bool _initialAudio = true;
  bool _initialVideo = false;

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
    final displayName = _displayName;
    if (displayName == null) {
      return MeetingJoinLobby(
        meetingTitle: widget.meeting.title,
        onJoin:
            ({
              required String displayName,
              required bool audioEnabled,
              required bool videoEnabled,
            }) {
              setState(() {
                _displayName = displayName;
                _initialAudio = audioEnabled;
                _initialVideo = videoEnabled;
              });
            },
      );
    }

    return BlocProvider(
      create: (_) =>
          MeetingCubit(meeting: widget.meeting, service: P2PMeetingService())
            ..joinOrStart(
              displayName: displayName,
              audioEnabled: _initialAudio,
              videoEnabled: _initialVideo,
            ),
      child: BlocConsumer<MeetingCubit, MeetingState>(
        listener: (context, state) {
          if (state is MeetingEnded && context.mounted) {
            final navigator = Navigator.of(context);
            final currentRoute = ModalRoute.of(context);
            if (currentRoute != null && currentRoute.isActive) {
              navigator.popUntil((route) => route == currentRoute);
              navigator.maybePop();
            }
          } else if (state is MeetingConnected &&
              state.actionError != null &&
              context.mounted) {
            ShowMessage.showToast(state.actionError!, context: context);
          }
        },
        builder: (context, state) {
          final s = S.of(context);
          final cubit = context.read<MeetingCubit>();

          return Scaffold(
            backgroundColor: const Color(0xFF0E1014),
            body: SafeArea(
              child: switch (state) {
                MeetingConnecting() => Center(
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
                MeetingWaitingForHost() => Center(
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
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(color: Colors.white),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            s.autoJoiningWhenHostStarts,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: Colors.white70),
                          ),
                          const SizedBox(height: 22),
                          CustomButton(
                            text: s.connectionLog,
                            icon: Icons.terminal_rounded,
                            isOutlined: true,
                            onPressed: () => showMeetingLogsSheet(context),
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
                MeetingError(:final message) => Center(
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
                            widget.meeting.isHost ? message : s.waitingForHost,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(color: Colors.white),
                          ),
                          const SizedBox(height: 20),
                          CustomButton(
                            text: s.retry,
                            onPressed: () => cubit.joinOrStart(
                              displayName: displayName,
                              audioEnabled: _initialAudio,
                              videoEnabled: _initialVideo,
                            ),
                          ),
                          const SizedBox(height: 10),
                          CustomButton(
                            text: s.connectionLog,
                            icon: Icons.terminal_rounded,
                            isOutlined: true,
                            onPressed: () => showMeetingLogsSheet(context),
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
                MeetingConnected() => AdaptiveLayout(
                  mobileLayout: (_) => MeetingMobileLayout(
                    state: state,
                    meetingTitle: widget.meeting.title,
                    onShareLink: () => _shareLink(context),
                  ),
                  tabletLayout: (_) => MeetingTabletLayout(
                    state: state,
                    meetingTitle: widget.meeting.title,
                    activePanel: _activePanel,
                    onPanelChanged: (panel) {
                      cubit.setChatOpen(panel == MeetingSidePanel.chat);
                      setState(() => _activePanel = panel);
                    },
                    onShareLink: () => _shareLink(context),
                  ),
                  desktopLayout: (_) => MeetingDesktopLayout(
                    state: state,
                    meetingTitle: widget.meeting.title,
                    activePanel: _activePanel,
                    onPanelChanged: (panel) {
                      cubit.setChatOpen(panel == MeetingSidePanel.chat);
                      setState(() => _activePanel = panel);
                    },
                    onShareLink: () => _shareLink(context),
                  ),
                ),
                MeetingEnded() => const SizedBox.shrink(),
              },
            ),
          );
        },
      ),
    );
  }
}
