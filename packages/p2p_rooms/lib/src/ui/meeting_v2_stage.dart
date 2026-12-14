import 'dart:async';

import 'package:flutter/material.dart';

import '../room/meeting_event.dart';
import '../room/meeting_room.dart';
import '../room/participant.dart';
import '../topology/meeting_transport.dart';

/// State-stream-driven participant stage and controls for [MeetingRoom].
///
/// Renders 1–4 participants, mute/camera indicators, topology badge, and a
/// visible "signaling offline" banner when [MeetingRoomState.degraded] is active.
/// Never calls `createOffer`, `getUserMedia`, or `close` directly.
class MeetingV2Stage extends StatefulWidget {
  const MeetingV2Stage({
    super.key,
    required this.room,
    this.tileBuilder,
    this.onLeave,
  });

  final MeetingRoom room;
  final Widget Function(BuildContext context, MeetingParticipant participant)?
      tileBuilder;
  final VoidCallback? onLeave;

  @override
  State<MeetingV2Stage> createState() => _MeetingV2StageState();
}

class _MeetingV2StageState extends State<MeetingV2Stage> {
  StreamSubscription<MeetingEvent>? _sub;
  late MeetingRoomState _state;
  late List<MeetingParticipant> _participants;
  late MeetingTopologyMode _topology;
  late bool _isScreenSharing;
  String? _lastError;

  @override
  void initState() {
    super.initState();
    _state = widget.room.state;
    _participants = widget.room.participants;
    _topology = widget.room.topologyMode;
    _isScreenSharing = widget.room.isScreenSharing;
    _sub = widget.room.events.listen(_onEvent);
  }

  void _onEvent(MeetingEvent event) {
    if (!mounted) return;
    setState(() {
      switch (event) {
        case MeetingStateChanged(:final current):
          _state = current;
        case MeetingParticipantsChanged(:final participants):
          _participants = participants;
        case MeetingTopologyChanged(:final mode):
          _topology = mode;
        case MeetingErrorEvent(:final message):
          _lastError = message;
        case MeetingScreenShareChanged(:final isSharing):
          _isScreenSharing = isSharing;
      }
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final self = _participants.where((p) => p.isSelf).firstOrNull;
    final columns = _participants.length <= 1 ? 1 : 2;

    return Column(
      children: <Widget>[
        if (_state == MeetingRoomState.degraded)
          Material(
            color: Colors.amber.shade800,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  Icon(Icons.cloud_off_rounded, color: Colors.white, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Signaling offline — media continues flowing',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_isScreenSharing)
          Material(
            color: Colors.teal.shade700,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.screen_share_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Screen sharing is active',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(widget.room.stopScreenShare()),
                    child: const Text(
                      'Stop',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_lastError != null)
          Material(
            color: Colors.red.shade700,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.error_outline, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _lastError!,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: <Widget>[
              Chip(
                label: Text('Topology: ${_topology.name}'),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 8),
              Text('Participants: ${_participants.length}'),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: _participants.length,
            itemBuilder: (context, index) {
              final participant = _participants[index];
              if (widget.tileBuilder != null) {
                return widget.tileBuilder!(context, participant);
              }
              return _DefaultParticipantTile(participant: participant);
            },
          ),
        ),
        if (self != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                IconButton(
                  tooltip: self.audioMuted ? 'Unmute' : 'Mute',
                  icon: Icon(
                    self.audioMuted ? Icons.mic_off : Icons.mic,
                  ),
                  onPressed: () =>
                      unawaited(widget.room.setAudioMuted(!self.audioMuted)),
                ),
                IconButton(
                  tooltip: self.videoMuted ? 'Start Video' : 'Stop Video',
                  icon: Icon(
                    self.videoMuted ? Icons.videocam_off : Icons.videocam,
                  ),
                  onPressed: () =>
                      unawaited(widget.room.setVideoMuted(!self.videoMuted)),
                ),
                IconButton(
                  tooltip: 'Switch Camera',
                  icon: const Icon(Icons.cameraswitch),
                  onPressed: () => unawaited(widget.room.switchCamera()),
                ),
                IconButton(
                  tooltip: widget.room.isScreenShareSupported
                      ? (_isScreenSharing ? 'Stop Screen Share' : 'Share Screen')
                      : (widget.room.screenShareUnsupportedReason ??
                          'Screen sharing unavailable'),
                  icon: Icon(
                    _isScreenSharing
                        ? Icons.stop_screen_share
                        : Icons.screen_share,
                    color: _isScreenSharing ? Colors.teal : null,
                  ),
                  onPressed: widget.room.isScreenShareSupported
                      ? () => unawaited(
                            _isScreenSharing
                                ? widget.room.stopScreenShare()
                                : widget.room.startScreenShare(),
                          )
                      : null,
                ),
                IconButton(
                  tooltip: 'Leave',
                  icon: const Icon(Icons.call_end, color: Colors.red),
                  onPressed: widget.onLeave ??
                      () => unawaited(widget.room.leave()),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DefaultParticipantTile extends StatelessWidget {
  const _DefaultParticipantTile({required this.participant});

  final MeetingParticipant participant;

  @override
  Widget build(BuildContext context) {
    final label = participant.displayName ?? participant.id;
    return Card(
      key: ValueKey<String>('tile-${participant.id}'),
      color: const Color(0xFF1E2229),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (participant.audioMuted)
                  const Icon(Icons.mic_off, size: 16, color: Colors.redAccent),
                if (participant.videoMuted) ...<Widget>[
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.videocam_off,
                    size: 16,
                    color: Colors.amber,
                  ),
                ],
              ],
            ),
            Center(
              child: Text(
                participant.isSelf ? '$label (You)' : label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              participant.linkStatus.name,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

