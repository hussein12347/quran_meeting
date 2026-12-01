import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quran_meeting/core/helpers/show_message.dart';
import 'package:quran_meeting/meeting/meeting_controller.dart';
import 'package:quran_meeting/generated/l10n.dart';

class MeetingLogsSheet extends StatelessWidget {
  const MeetingLogsSheet({super.key, required this.controller});

  final MeetingController controller;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final logs = controller.connectionLogs;

        return SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.terminal_rounded,
                      color: Colors.greenAccent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.connectionLog,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: logs.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: logs.reversed.join('\n')),
                              );
                              if (context.mounted) {
                                ShowMessage.showToast(
                                  s.logsCopied,
                                  backgroundColor: Colors.green,
                                  context: context,
                                );
                              }
                            },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: Text(s.copyLogs),
                    ),
                    TextButton(
                      onPressed: logs.isEmpty ? null : controller.clearLogs,
                      child: Text(s.clearLogs),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Expanded(
                child: logs.isEmpty
                    ? Center(
                        child: Text(
                          s.connectionLog,
                          style: const TextStyle(color: Colors.white54),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: logs.length,
                        itemBuilder: (context, index) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: SelectableText(
                            logs[index],
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

void showMeetingLogsSheet(BuildContext context, MeetingController controller) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF161920),
    isScrollControlled: true,
    builder: (_) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: MeetingLogsSheet(controller: controller),
    ),
  );
}
