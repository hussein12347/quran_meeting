import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;

import '../errors/p2p_exception.dart';
import '../events/room_events.dart';
import '../media/media_controller.dart' show MediaScreenCapture;
import 'service_host.dart';
import 'share_models.dart';

/// A running local capture.
abstract interface class ScreenCapture {
  /// Identifier of the media stream that carries the capture.
  String get streamId;

  /// Whether audio is part of the capture.
  bool get hasAudio;

  /// Capture width in pixels, when known.
  int? get width;

  /// Capture height in pixels, when known.
  int? get height;

  /// Completes when the operating system or browser ends the capture (for
  /// example the user presses "Stop sharing" in the browser bar).
  Future<void> get ended;
}

/// Media operations behind [ScreenShareService]; implemented by the room.
abstract interface class ScreenShareBackend {
  /// Starts capturing according to [options].
  Future<ScreenCapture> capture(ScreenCaptureOptions options);

  /// Adds the capture to every peer connection and renegotiates.
  Future<void> publish(ScreenCapture capture, ScreenCaptureOptions options);

  /// Removes the capture from every peer connection and stops it.
  Future<void> unpublish(ScreenCapture capture);

  /// Pauses or resumes the video without renegotiation.
  void setPaused(ScreenCapture capture, bool paused);
}

class _LocalShare {
  _LocalShare(this.capture, this.options, this.info);

  final ScreenCapture capture;
  final ScreenCaptureOptions options;
  ScreenShareInfo info;
}

class _PendingStart {
  _PendingStart(this.body, this.expires);

  final Map<String, dynamic> body;
  final Timer expires;
}

/// Screen sharing with a host-arbitrated slot model.
///
/// The host keeps the set of participants allowed to share and announces it
/// to everybody. A receiver only shows a share whose author is in that set,
/// so a participant cannot show its screen without the host's slot logic.
/// Media itself still flows directly between peers (full mesh); a modified
/// client can send frames to others but they will not surface it as a share.
final class ScreenShareService {
  /// Creates the service.
  ScreenShareService({
    required this.host,
    required this.backend,
    ScreenShareSettings settings = const ScreenShareSettings(),
    this.requestTimeout = const Duration(seconds: 60),
    this.onShareEnded,
  }) : _settings = settings;

  /// Owning room.
  final RoomServiceHost host;

  /// Media operations.
  final ScreenShareBackend backend;

  /// How long a request waits for the host.
  final Duration requestTimeout;

  /// Called when a share ended (including the local one).
  final void Function(String sharerId)? onShareEnded;

  ScreenShareSettings _settings;
  final Set<String> _sharers = <String>{};
  final Map<String, ScreenShareInfo> _active = <String, ScreenShareInfo>{};
  final Map<String, _PendingStart> _pendingStart = <String, _PendingStart>{};
  final Map<String, Timer> _requestTimers = <String, Timer>{};
  final Map<String, MediaStream> _streams = <String, MediaStream>{};
  Completer<void>? _grantWaiter;
  _LocalShare? _local;
  bool _starting = false;
  bool _disposed = false;

  /// Current room-wide rules.
  ScreenShareSettings get settings => _settings;

  /// Whether the local participant is sharing.
  bool get isSharing => _local != null;

  /// The local share, if any.
  ScreenShareInfo? get local => _local?.info;

  /// The local screen capture stream while sharing, or null.
  MediaStream? get localStream {
    final capture = _local?.capture;
    return capture is MediaScreenCapture ? capture.stream : null;
  }

  /// Every announced and authorized share (local and remote).
  List<ScreenShareInfo> get active =>
      List<ScreenShareInfo>.unmodifiable(_active.values);

  /// The media stream carrying the share of [participantId], if that share is
  /// active and its stream has arrived.
  ///
  /// [ScreenShareStream] events already hand the stream to the application;
  /// this lookup covers widgets built after the event fired (for example
  /// after navigating back to a meeting).
  MediaStream? streamFor(String participantId) {
    if (participantId == host.selfId) return localStream;
    final streamId = _active[participantId]?.streamId;
    if (streamId == null) return null;
    return _streams[streamId] ??
        host.findRemoteStream(participantId, streamId);
  }

  /// Whether [participantId] has an active share.
  bool isActive(String participantId) => _active.containsKey(participantId);

  /// Participants currently holding a sharing slot.
  Set<String> get slotHolders => Set<String>.unmodifiable(_sharers);

  /// Applies settings announced by the host.
  void applySettings(ScreenShareSettings settings) {
    _settings = settings;
  }

  /// Starts sharing the screen.
  ///
  /// Throws [P2PErrorCode.hostOnly] when the policy forbids guests,
  /// [P2PErrorCode.notAuthorized] when the host refuses, and
  /// [P2PErrorCode.resourceBusy] when all slots are taken.
  Future<ScreenShareInfo> start(
      [ScreenCaptureOptions options = const ScreenCaptureOptions()]) async {
    options.validate();
    if (_disposed) {
      throw const P2PException(P2PErrorCode.disposed, 'The room is closed');
    }
    if (_local != null || _starting) {
      throw const P2PException(
          P2PErrorCode.resourceBusy, 'You are already sharing your screen');
    }
    _starting = true;
    try {
      await _acquireSlot();
      final ScreenCapture capture;
      try {
        capture = await backend.capture(options);
      } catch (_) {
        await _releaseSlot();
        rethrow;
      }
      final info = ScreenShareInfo(
        participantId: host.selfId,
        streamId: capture.streamId,
        hasAudio: capture.hasAudio,
        paused: false,
        startedAt: DateTime.now(),
        width: capture.width,
        height: capture.height,
      );
      _local = _LocalShare(capture, options, info);
      unawaited(capture.ended.then((_) {
        if (!_disposed && identical(_local?.capture, capture)) {
          unawaited(stop());
        }
      }, onError: (Object _) {}));
      try {
        await host.sendJson(screenTopic, <String, dynamic>{
          't': 'start',
          'sid': capture.streamId,
          'a': capture.hasAudio,
          if (capture.width != null) 'w': capture.width,
          if (capture.height != null) 'h': capture.height,
        });
        await backend.publish(capture, options);
      } catch (_) {
        await stop();
        rethrow;
      }
      _active[host.selfId] = info;
      host.emit(ScreenShareStarted(roomId: host.roomId, info: info));
      return info;
    } finally {
      _starting = false;
    }
  }

  /// Stops the local share. Does nothing when not sharing.
  Future<void> stop() async {
    final local = _local;
    if (local == null) return;
    _local = null;
    _active.remove(host.selfId);
    try {
      await backend.unpublish(local.capture);
    } catch (error) {
      host.log('unpublish failed: $error');
    }
    try {
      await host.sendJson(screenTopic, <String, dynamic>{'t': 'stop'});
    } catch (error) {
      host.log('stop announcement failed: $error');
    }
    await _releaseSlot();
    host.emit(ScreenShareStopped(
        roomId: host.roomId,
        participantId: host.selfId,
        reason: ScreenShareEndReason.stopped));
    onShareEnded?.call(host.selfId);
  }

  /// Pauses or resumes the local share for everybody.
  Future<void> setPaused(bool paused) async {
    final local = _local;
    if (local == null) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'You are not sharing your screen');
    }
    if (local.info.paused == paused) return;
    backend.setPaused(local.capture, paused);
    local.info = local.info.withPaused(paused);
    _active[host.selfId] = local.info;
    await host.sendJson(
        screenTopic, <String, dynamic>{'t': 'pause', 'on': paused});
    host.emit(ScreenSharePauseChanged(
        roomId: host.roomId, participantId: host.selfId, paused: paused));
  }

  /// Host only: ends the share of [participantId] and frees its slot.
  Future<void> stopParticipant(String participantId) async {
    if (!host.isHost) {
      throw const P2PException(
          P2PErrorCode.hostOnly, 'Only the host can stop another share');
    }
    if (participantId == host.selfId) return stop();
    if (!_sharers.remove(participantId)) return;
    try {
      await host.sendJson(screenTopic, <String, dynamic>{'t': 'revoke'},
          to: participantId);
    } catch (error) {
      host.log('revoke send failed: $error');
    }
    await _broadcastState();
    _dropRemote(participantId, ScreenShareEndReason.revoked);
  }

  /// A media stream arrived from [participantId]; true if it is a screen
  /// share (announced already), false if it is the camera/microphone stream.
  bool claimStream(String participantId, MediaStream stream) {
    final announced = _active[participantId]?.streamId == stream.id ||
        _pendingStart[participantId]?.body['sid'] == stream.id;
    if (!announced) return false;
    _streams[stream.id] = stream;
    if (_active[participantId]?.streamId == stream.id) {
      host.emit(ScreenShareStream(
          roomId: host.roomId, participantId: participantId, stream: stream));
    }
    return true;
  }

  /// Handles a message from [from] on [screenTopic].
  void handle(String from, Map<String, dynamic> body) {
    if (_disposed || !host.isMember(from)) return;
    switch (body['t']) {
      case 'req':
        _onRequest(from);
      case 'grant':
        if (from == host.hostId) _grantWaiter?.complete();
      case 'deny':
        if (from == host.hostId) _onDenied(body['r']);
      case 'release':
        if (host.isHost && _sharers.remove(from)) {
          unawaited(_broadcastState());
        }
      case 'revoke':
        if (from == host.hostId && _local != null) {
          unawaited(_revokedLocally());
        }
      case 'state':
        if (from == host.hostId) _onState(body['s']);
      case 'start':
        _onStart(from, body);
      case 'stop':
        _dropRemote(from, ScreenShareEndReason.stopped);
      case 'pause':
        _onPause(from, body['on'] == true);
    }
  }

  /// A participant left; free its slot and drop its share.
  void onMemberRemoved(String id) {
    _requestTimers.remove(id)?.cancel();
    _pendingStart.remove(id)?.expires.cancel();
    if (host.isHost && _sharers.remove(id)) unawaited(_broadcastState());
    _dropRemote(id, ScreenShareEndReason.left);
  }

  /// A participant joined; the host brings it up to date.
  void onMemberJoined(String id) {
    if (host.isHost && _sharers.isNotEmpty) {
      unawaited(host
          .sendJson(screenTopic, _stateBody(), to: id)
          .catchError((Object _) {}));
    }
    final local = _local;
    if (local != null && id != host.selfId) {
      unawaited(host
          .sendJson(
              screenTopic,
              <String, dynamic>{
                't': 'start',
                'sid': local.capture.streamId,
                'a': local.capture.hasAudio,
                if (local.capture.width != null) 'w': local.capture.width,
                if (local.capture.height != null) 'h': local.capture.height,
              },
              to: id)
          .catchError((Object _) {}));
      if (local.info.paused) {
        unawaited(host
            .sendJson(screenTopic, <String, dynamic>{'t': 'pause', 'on': true},
                to: id)
            .catchError((Object _) {}));
      }
    }
  }

  /// This participant became the host: publish the slot table.
  void onBecameHost() {
    _sharers.removeWhere((String id) => !host.isMember(id) && id != host.selfId);
    if (_local != null) _sharers.add(host.selfId);
    unawaited(_broadcastState());
  }

  /// Releases timers; the room stops the capture itself.
  void dispose() {
    _disposed = true;
    for (final timer in _requestTimers.values) {
      timer.cancel();
    }
    _requestTimers.clear();
    for (final pending in _pendingStart.values) {
      pending.expires.cancel();
    }
    _pendingStart.clear();
    final waiter = _grantWaiter;
    if (waiter != null && !waiter.isCompleted) {
      waiter.completeError(const P2PException(
          P2PErrorCode.disposed, 'The room was closed'));
      unawaited(waiter.future.catchError((Object _) {}));
    }
    _local = null;
    _active.clear();
    _streams.clear();
  }

  // ------------------------------------------------------------- slot model

  Future<void> _acquireSlot() async {
    if (host.isHost) {
      if (!_sharers.contains(host.selfId) &&
          _sharers.length >= _settings.maxConcurrent) {
        throw const P2PException(
            P2PErrorCode.resourceBusy, 'All screen sharing slots are in use');
      }
      _sharers.add(host.selfId);
      await _broadcastState();
      return;
    }
    if (_settings.policy == ScreenSharePolicy.hostOnly) {
      throw const P2PException(
          P2PErrorCode.hostOnly, 'Only the host may share the screen');
    }
    final waiter = _grantWaiter = Completer<void>();
    try {
      await host.sendJson(screenTopic, <String, dynamic>{'t': 'req'},
          to: host.hostId);
      await waiter.future.timeout(requestTimeout, onTimeout: () {
        throw const P2PException(P2PErrorCode.notAuthorized,
            'The host did not answer the screen sharing request');
      });
    } finally {
      _grantWaiter = null;
    }
  }

  Future<void> _releaseSlot() async {
    if (host.isHost) {
      if (_sharers.remove(host.selfId)) await _broadcastState();
    } else {
      try {
        await host.sendJson(screenTopic, <String, dynamic>{'t': 'release'},
            to: host.hostId);
      } catch (error) {
        host.log('release failed: $error');
      }
    }
  }

  void _onDenied(Object? reason) {
    final waiter = _grantWaiter;
    if (waiter == null || waiter.isCompleted) return;
    waiter.completeError(P2PException(
        reason == 'busy'
            ? P2PErrorCode.resourceBusy
            : reason == 'policy'
                ? P2PErrorCode.hostOnly
                : P2PErrorCode.notAuthorized,
        reason == 'busy'
            ? 'All screen sharing slots are in use'
            : 'The host did not allow screen sharing'));
  }

  void _onRequest(String from) {
    if (!host.isHost) return;
    if (_settings.policy == ScreenSharePolicy.hostOnly) {
      _deny(from, 'policy');
      return;
    }
    if (_sharers.contains(from)) {
      unawaited(_grant(from));
      return;
    }
    if (_sharers.length >= _settings.maxConcurrent) {
      _deny(from, 'busy');
      return;
    }
    if (_settings.policy == ScreenSharePolicy.anyone) {
      unawaited(_authorize(from));
      return;
    }
    if (_requestTimers.containsKey(from)) return;
    _requestTimers[from] = Timer(requestTimeout, () {
      _requestTimers.remove(from);
      _deny(from, 'timeout');
    });
    host.emit(ScreenShareRequested(
      roomId: host.roomId,
      participantId: from,
      displayName: displayNameOf(host, from),
      approve: () async {
        final timer = _requestTimers.remove(from);
        if (timer == null) return;
        timer.cancel();
        await _authorize(from);
      },
      deny: ([String reason = 'denied']) async {
        final timer = _requestTimers.remove(from);
        if (timer == null) return;
        timer.cancel();
        _deny(from, reason);
      },
    ));
  }

  Future<void> _authorize(String id) async {
    if (!host.isMember(id) && id != host.selfId) return;
    if (!_sharers.contains(id) && _sharers.length >= _settings.maxConcurrent) {
      _deny(id, 'busy');
      return;
    }
    _sharers.add(id);
    await _broadcastState();
    await _grant(id);
  }

  Future<void> _grant(String id) => host
      .sendJson(screenTopic, <String, dynamic>{'t': 'grant'}, to: id)
      .catchError((Object error) => host.log('grant send failed: $error'));

  void _deny(String id, String reason) {
    unawaited(host
        .sendJson(screenTopic, <String, dynamic>{'t': 'deny', 'r': reason},
            to: id)
        .catchError((Object error) => host.log('deny send failed: $error')));
  }

  Map<String, dynamic> _stateBody() =>
      <String, dynamic>{'t': 'state', 's': _sharers.toList()};

  Future<void> _broadcastState() async {
    try {
      await host.sendJson(screenTopic, _stateBody());
    } catch (error) {
      host.log('state broadcast failed: $error');
    }
  }

  void _onState(Object? list) {
    if (list is! List) return;
    final next = <String>{
      for (final id in list)
        if (id is String && id.length <= 64) id
    };
    _sharers
      ..clear()
      ..addAll(next);
    for (final id in List<String>.of(_active.keys)) {
      if (id == host.selfId) {
        if (!next.contains(id) && _local != null) {
          unawaited(_revokedLocally());
        }
      } else if (!next.contains(id)) {
        _dropRemote(id, ScreenShareEndReason.revoked);
      }
    }
    for (final id in List<String>.of(_pendingStart.keys)) {
      if (next.contains(id)) {
        final pending = _pendingStart.remove(id)!;
        pending.expires.cancel();
        _acceptStart(id, pending.body);
      }
    }
  }

  Future<void> _revokedLocally() async {
    final local = _local;
    if (local == null) return;
    _local = null;
    _active.remove(host.selfId);
    try {
      await backend.unpublish(local.capture);
    } catch (error) {
      host.log('unpublish failed: $error');
    }
    try {
      await host.sendJson(screenTopic, <String, dynamic>{'t': 'stop'});
    } catch (_) {}
    host.emit(ScreenShareStopped(
        roomId: host.roomId,
        participantId: host.selfId,
        reason: ScreenShareEndReason.revoked));
    onShareEnded?.call(host.selfId);
  }

  // ------------------------------------------------------- remote announces

  void _onStart(String from, Map<String, dynamic> body) {
    final sid = body['sid'];
    if (sid is! String || sid.isEmpty || sid.length > 128) return;
    if (from == host.selfId) return;
    if (_sharers.contains(from)) {
      _acceptStart(from, body);
      return;
    }
    if (_pendingStart.length >= 8 && !_pendingStart.containsKey(from)) return;
    _pendingStart.remove(from)?.expires.cancel();
    _pendingStart[from] = _PendingStart(
        body, Timer(const Duration(seconds: 15), () => _pendingStart.remove(from)));
  }

  void _acceptStart(String from, Map<String, dynamic> body) {
    final sid = body['sid'] as String;
    final width = body['w'];
    final height = body['h'];
    final info = ScreenShareInfo(
      participantId: from,
      streamId: sid,
      hasAudio: body['a'] == true,
      paused: false,
      startedAt: DateTime.now(),
      width: width is int && width > 0 && width <= 16384 ? width : null,
      height: height is int && height > 0 && height <= 16384 ? height : null,
    );
    final previous = _active[from];
    if (previous != null && previous.streamId == sid) return;
    _active[from] = info;
    host.reclaimRemoteStream(from, sid);
    host.emit(ScreenShareStarted(roomId: host.roomId, info: info));
    final stream = _streams[sid] ?? host.findRemoteStream(from, sid);
    if (stream != null) {
      _streams[sid] = stream;
      host.emit(ScreenShareStream(
          roomId: host.roomId, participantId: from, stream: stream));
    }
  }

  void _onPause(String from, bool paused) {
    final info = _active[from];
    if (info == null || info.paused == paused) return;
    _active[from] = info.withPaused(paused);
    host.emit(ScreenSharePauseChanged(
        roomId: host.roomId, participantId: from, paused: paused));
  }

  void _dropRemote(String id, ScreenShareEndReason reason) {
    _pendingStart.remove(id)?.expires.cancel();
    final info = _active.remove(id);
    if (info == null) return;
    _streams.remove(info.streamId);
    host.emit(ScreenShareStopped(
        roomId: host.roomId, participantId: id, reason: reason));
    onShareEnded?.call(id);
  }
}
