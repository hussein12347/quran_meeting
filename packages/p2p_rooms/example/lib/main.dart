import 'dart:async';

import 'package:flutter/material.dart';
import 'package:p2p_rooms/meeting.dart';
import 'package:p2p_rooms/src/ui/meeting_v2_stage.dart';

void main() {
  runApp(const MaterialApp(home: MeetingExampleScreen()));
}

/// Minimal end-to-end caller example using `package:p2p_rooms/meeting.dart`.
class MeetingExampleScreen extends StatefulWidget {
  const MeetingExampleScreen({super.key});

  @override
  State<MeetingExampleScreen> createState() => _MeetingExampleScreenState();
}

class _MeetingExampleScreenState extends State<MeetingExampleScreen> {
  final TextEditingController _roomController = TextEditingController(
    text: SignalingCodec.generateRoomCode(),
  );
  MeetingRoom? _room;

  Future<void> _join() async {
    final signaling = WsSignalingClient(
      endpoints: <Uri>[
        Uri.parse('wss://signal-1.example.com/ws'),
        Uri.parse('wss://signal-2.example.com/ws'),
        Uri.parse('wss://signal-3.example.com/ws'),
      ],
    );
    final room = MeetingRoom(
      signaling: signaling,
      peers: const WebRtcPeerLinkFactory(),
      media: WebRtcLocalMedia(),
      audioRouter: AudioRouter(),
      screenShare: MeetingScreenShare(),
      config: MeetingConfig(
        localParticipantId: 'peer-${DateTime.now().millisecondsSinceEpoch}',
        displayName: 'Caller',
        joinToken: debugNoOpJoinToken,
      ),
    );
    await room.join(roomCode: _roomController.text.trim());
    if (mounted) {
      setState(() => _room = room);
    }
  }

  Future<void> _leave() async {
    final room = _room;
    if (room == null) return;
    await room.leave();
    if (mounted) {
      setState(() => _room = null);
    }
  }

  @override
  void dispose() {
    unawaited(_room?.leave());
    _roomController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    if (room != null) {
      return Scaffold(
        appBar: AppBar(title: Text('Room ${_roomController.text}')),
        body: MeetingV2Stage(room: room, onLeave: () => unawaited(_leave())),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('p2p_rooms Meeting Example')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            TextField(
              controller: _roomController,
              decoration: const InputDecoration(labelText: 'Room Code'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => unawaited(_join()),
              child: const Text('Join Meeting'),
            ),
          ],
        ),
      ),
    );
  }
}

