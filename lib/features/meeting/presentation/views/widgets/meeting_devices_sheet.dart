import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:quran_meeting/features/meeting/presentation/manger/cubit/meeting_cubit.dart';
import 'package:quran_meeting/generated/l10n.dart';

/// Microphone, speaker and camera pickers.
///
/// Shown as a modal bottom sheet on phones and as a dialog on larger
/// screens; use [showMeetingDevicesSheet].
class MeetingDevicesSheet extends StatefulWidget {
  const MeetingDevicesSheet({super.key});

  @override
  State<MeetingDevicesSheet> createState() => _MeetingDevicesSheetState();
}

class _MeetingDevicesSheetState extends State<MeetingDevicesSheet> {
  @override
  void initState() {
    super.initState();
    // Fresh labels: browsers and OSes only name devices after permission.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<MeetingCubit>().refreshDevices();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return BlocBuilder<MeetingCubit, MeetingState>(
      builder: (context, state) {
        if (state is! MeetingConnected) {
          return const SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final cubit = context.read<MeetingCubit>();
        final devices = state.devices;

        List<MediaDeviceInfo> ofKind(String kind) =>
            devices.where((d) => d.kind == kind).toList();

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  s.devices,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                _DeviceSection(
                  icon: Icons.mic_rounded,
                  title: s.microphone,
                  devices: ofKind('audioinput'),
                  selectedId: state.selectedMicId,
                  onSelected: cubit.selectMicrophone,
                ),
                _DeviceSection(
                  icon: Icons.volume_up_rounded,
                  title: s.speaker,
                  devices: ofKind('audiooutput'),
                  selectedId: state.selectedSpeakerId,
                  onSelected: cubit.selectSpeaker,
                ),
                _DeviceSection(
                  icon: Icons.videocam_rounded,
                  title: s.camera,
                  devices: ofKind('videoinput'),
                  selectedId: state.selectedCameraId,
                  onSelected: cubit.selectCamera,
                ),
              ],
            ),
          ),
        );
      },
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

  final IconData icon;
  final String title;
  final List<MediaDeviceInfo> devices;
  final String? selectedId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(icon, size: 18, color: Colors.white70),
            const SizedBox(width: 8),
            Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                color: Colors.white70,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        if (devices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              s.noDevicesFound,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: Colors.white38),
            ),
          )
        else
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _DeviceTile(
                label: s.systemDefault,
                value: null,
                selected: selectedId == null,
                onSelected: onSelected,
              ),
              for (final device in devices)
                _DeviceTile(
                  label: device.label.isNotEmpty
                      ? device.label
                      : device.deviceId,
                  value: device.deviceId,
                  selected: selectedId == device.deviceId,
                  onSelected: onSelected,
                ),
            ],
          ),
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

  final String label;
  final String? value;
  final bool selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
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
                  ? Theme.of(context).colorScheme.primary
                  : Colors.white38,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: selected ? Colors.white : Colors.white70,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the device pickers: a bottom sheet on narrow screens, a dialog on
/// wide ones.
Future<void> showMeetingDevicesSheet(BuildContext context) {
  final cubit = context.read<MeetingCubit>();
  final wide = MediaQuery.sizeOf(context).width >= 700;
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: Dialog(
          backgroundColor: const Color(0xFF1A1E25),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: const SizedBox(
            width: 420,
            child: MeetingDevicesSheet(),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1A1E25),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: const MeetingDevicesSheet(),
    ),
  );
}
