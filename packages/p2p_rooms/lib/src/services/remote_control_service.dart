import 'dart:async';

import '../errors/p2p_exception.dart';
import '../events/room_events.dart';
import 'screen_share_service.dart';
import 'service_host.dart';
import 'share_models.dart';

/// Remote control of a shared screen, with explicit consent.
///
/// The sharer decides who may control, when, and can revoke at any moment.
/// This service moves and validates input events and tells the sharer's
/// application about them; applying them to the operating system is up to a
/// [RemoteInputInjector] that the application supplies.
final class RemoteControlService {
  /// Creates the service.
  RemoteControlService({
    required this.host,
    required this.screen,
    this.maxControllers = 1,
    this.requestTimeout = const Duration(seconds: 60),
    this.maxEventsPerSecond = 300,
  });

  /// Owning room.
  final RoomServiceHost host;

  /// Screen sharing state, used to check that a share exists.
  final ScreenShareService screen;

  /// How many participants may control the local screen at once.
  int maxControllers;

  /// How long a request waits for the sharer's decision.
  final Duration requestTimeout;

  /// Input events accepted per second from one controller.
  final int maxEventsPerSecond;

  /// Applies approved input to the operating system (optional).
  RemoteInputInjector? injector;

  final Set<String> _controllers = <String>{};
  final Set<String> _allowList = <String>{};
  final Map<String, Timer> _pendingRequests = <String, Timer>{};
  final Map<String, Completer<void>> _waiting = <String, Completer<void>>{};
  final Set<String> _granted = <String>{};
  final Map<String, Set<String>> _remoteControllers = <String, Set<String>>{};
  final Map<String, _Bucket> _buckets = <String, _Bucket>{};
  bool _disposed = false;

  /// Participants currently controlling the local screen.
  Set<String> get controllers => Set<String>.unmodifiable(_controllers);

  /// Participants approved automatically when they ask.
  Set<String> get allowList => Set<String>.unmodifiable(_allowList);

  /// Whether the local participant may send input to [sharerId].
  bool canControl(String sharerId) => _granted.contains(sharerId);

  /// Participants controlling the share of [sharerId], as last announced.
  Set<String> controllersOf(String sharerId) => sharerId == host.selfId
      ? controllers
      : Set<String>.unmodifiable(
          _remoteControllers[sharerId] ?? const <String>{});

  // ------------------------------------------------------------- controller

  /// Asks [sharerId] for control of its shared screen.
  ///
  /// Completes when approved. Throws [P2PErrorCode.notAuthorized] when the
  /// sharer refuses or does not answer.
  Future<void> request(String sharerId) async {
    if (_disposed) {
      throw const P2PException(P2PErrorCode.disposed, 'The room is closed');
    }
    if (sharerId == host.selfId || !screen.isActive(sharerId)) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'That participant is not sharing a screen');
    }
    if (!screen.settings.allowRemoteControl) {
      throw const P2PException(P2PErrorCode.notAuthorized,
          'Remote control is disabled in this room');
    }
    if (_granted.contains(sharerId)) return;
    final existing = _waiting[sharerId];
    if (existing != null) return existing.future;
    final waiter = _waiting[sharerId] = Completer<void>();
    try {
      await host.sendJson(controlTopic, <String, dynamic>{'t': 'req'},
          to: sharerId);
      await waiter.future.timeout(requestTimeout, onTimeout: () {
        throw const P2PException(P2PErrorCode.notAuthorized,
            'The sharer did not answer the control request');
      });
    } finally {
      _waiting.remove(sharerId);
    }
  }

  /// Sends one input event to [sharerId], which must have granted control.
  Future<void> send(String sharerId, RemoteInput input) async {
    if (!_granted.contains(sharerId)) {
      throw const P2PException(
          P2PErrorCode.notAuthorized, 'You do not control that screen');
    }
    final body = <String, dynamic>{'t': 'in', 'i': input.toJson()};
    await host.sendJson(
      input.type == RemoteInputType.move ? controlMoveTopic : controlTopic,
      body,
      to: sharerId,
      reliable: input.type != RemoteInputType.move,
    );
  }

  /// Gives control of [sharerId]'s screen back.
  Future<void> release(String sharerId) async {
    if (!_granted.remove(sharerId)) return;
    try {
      await host.sendJson(controlTopic, <String, dynamic>{'t': 'rel'},
          to: sharerId);
    } catch (error) {
      host.log('control release failed: $error');
    }
  }

  // ----------------------------------------------------------------- sharer

  /// Participants approved automatically when they ask for control.
  void setAllowList(Iterable<String> participantIds) {
    _allowList
      ..clear()
      ..addAll(participantIds.where((String id) => id != host.selfId));
  }

  /// Gives [participantId] control of the local screen right away.
  Future<void> grant(String participantId) async {
    _requireSharing();
    if (!screen.settings.allowRemoteControl) {
      throw const P2PException(P2PErrorCode.notAuthorized,
          'Remote control is disabled in this room');
    }
    if (!host.isMember(participantId) || participantId == host.selfId) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'Unknown participant');
    }
    if (!_controllers.contains(participantId) &&
        _controllers.length >= maxControllers) {
      throw const P2PException(P2PErrorCode.resourceBusy,
          'Too many participants control the screen');
    }
    _pendingRequests.remove(participantId)?.cancel();
    _controllers.add(participantId);
    await host.sendJson(controlTopic, <String, dynamic>{'t': 'grant'},
        to: participantId);
    await _announce();
  }

  /// Takes control away from [participantId].
  Future<void> revoke(String participantId) async {
    if (!_controllers.remove(participantId)) return;
    try {
      await host.sendJson(controlTopic, <String, dynamic>{'t': 'revoke'},
          to: participantId);
    } catch (error) {
      host.log('revoke send failed: $error');
    }
    await _announce();
  }

  /// Takes control away from everybody (the panic button).
  Future<void> revokeAll() async {
    final all = _controllers.toList();
    for (final id in all) {
      _controllers.remove(id);
      try {
        await host.sendJson(controlTopic, <String, dynamic>{'t': 'revoke'},
            to: id);
      } catch (error) {
        host.log('revoke send failed: $error');
      }
    }
    await _announce();
  }

  // ---------------------------------------------------------------- inbound

  /// Handles a message from [from] on [controlTopic] or [controlMoveTopic].
  void handle(String from, Map<String, dynamic> body) {
    if (_disposed || !host.isMember(from)) return;
    switch (body['t']) {
      case 'req':
        _onRequest(from);
      case 'grant':
        if (screen.isActive(from)) {
          _granted.add(from);
          final waiter = _waiting[from];
          if (waiter != null && !waiter.isCompleted) waiter.complete();
          host.emit(ControlGranted(
              roomId: host.roomId, sharerId: from, granted: true));
        }
      case 'deny':
        final waiter = _waiting[from];
        if (waiter != null && !waiter.isCompleted) {
          waiter.completeError(const P2PException(
              P2PErrorCode.notAuthorized, 'The sharer refused remote control'));
        }
      case 'revoke':
        if (_granted.remove(from)) {
          host.emit(ControlGranted(
              roomId: host.roomId, sharerId: from, granted: false));
        }
      case 'rel':
        if (_controllers.remove(from)) unawaited(_announce());
      case 'state':
        if (screen.isActive(from)) _onState(from, body['c']);
      case 'in':
        _onInput(from, body['i']);
    }
  }

  /// A share ended: control over it ends too.
  void onShareEnded(String sharerId) {
    if (sharerId == host.selfId) {
      for (var t in _pendingRequests.values) {
        t.cancel();
      }
      _pendingRequests.clear();
      if (_controllers.isNotEmpty) {
        final all = _controllers.toList();
        _controllers.clear();
        for (final id in all) {
          unawaited(host
              .sendJson(controlTopic, <String, dynamic>{'t': 'revoke'}, to: id)
              .catchError((Object _) {}));
        }
        unawaited(_announce());
      }
    } else {
      if (_granted.remove(sharerId)) {
        host.emit(ControlGranted(
            roomId: host.roomId, sharerId: sharerId, granted: false));
      }
      if (_remoteControllers.remove(sharerId) != null) {
        host.emit(ControlChanged(
            roomId: host.roomId,
            sharerId: sharerId,
            controllerIds: const <String>[]));
      }
      final waiter = _waiting[sharerId];
      if (waiter != null && !waiter.isCompleted) {
        waiter.completeError(const P2PException(
            P2PErrorCode.notAuthorized, 'The screen share ended'));
      }
    }
  }

  /// A participant left.
  void onMemberRemoved(String id) {
    _pendingRequests.remove(id)?.cancel();
    _buckets.remove(id);
    _allowList.remove(id);
    _granted.remove(id);
    _remoteControllers.remove(id);
    if (_controllers.remove(id)) unawaited(_announce());
  }

  /// A participant joined: tell it who controls the local screen.
  void onMemberJoined(String id) {
    if (_controllers.isNotEmpty) {
      unawaited(host
          .sendJson(controlTopic, _stateBody(), to: id)
          .catchError((Object _) {}));
    }
  }

  /// Releases timers.
  void dispose() {
    _disposed = true;
    for (final timer in _pendingRequests.values) {
      timer.cancel();
    }
    _pendingRequests.clear();
    for (final waiter in _waiting.values) {
      if (!waiter.isCompleted) {
        waiter.completeError(
            const P2PException(P2PErrorCode.disposed, 'The room was closed'));
        unawaited(waiter.future.catchError((Object _) {}));
      }
    }
    _waiting.clear();
    _controllers.clear();
    _granted.clear();
  }

  // ---------------------------------------------------------------- helpers

  void _requireSharing() {
    if (!screen.isSharing) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'You are not sharing your screen');
    }
  }

  void _onRequest(String from) {
    if (!screen.isSharing) {
      _deny(from);
      return;
    }
    if (!screen.settings.allowRemoteControl) {
      _deny(from);
      return;
    }
    if (_controllers.contains(from)) {
      unawaited(grant(from).catchError((Object _) {}));
      return;
    }
    if (_controllers.length >= maxControllers) {
      _deny(from);
      return;
    }
    if (_allowList.contains(from)) {
      unawaited(grant(from).catchError((Object _) {}));
      return;
    }
    if (_pendingRequests.containsKey(from)) return;
    _pendingRequests[from] = Timer(requestTimeout, () {
      _pendingRequests.remove(from);
      _deny(from);
    });
    host.emit(ControlRequested(
      roomId: host.roomId,
      controllerId: from,
      displayName: displayNameOf(host, from),
      approve: () async {
        if (!_pendingRequests.containsKey(from)) return;
        await grant(from);
      },
      deny: () async {
        final timer = _pendingRequests.remove(from);
        if (timer == null) return;
        timer.cancel();
        _deny(from);
      },
    ));
  }

  void _deny(String id) {
    unawaited(host
        .sendJson(controlTopic, <String, dynamic>{'t': 'deny'}, to: id)
        .catchError((Object error) => host.log('deny send failed: $error')));
  }

  Map<String, dynamic> _stateBody() =>
      <String, dynamic>{'t': 'state', 'c': _controllers.toList()};

  Future<void> _announce() async {
    host.emit(ControlChanged(
        roomId: host.roomId,
        sharerId: host.selfId,
        controllerIds: _controllers.toList()));
    try {
      await host.sendJson(controlTopic, _stateBody());
    } catch (error) {
      host.log('control state broadcast failed: $error');
    }
  }

  void _onState(String sharer, Object? list) {
    if (list is! List) return;
    final ids = <String>{
      for (final id in list)
        if (id is String && id.length <= 64) id
    };
    _remoteControllers[sharer] = ids;
    host.emit(ControlChanged(
        roomId: host.roomId, sharerId: sharer, controllerIds: ids.toList()));
  }

  void _onInput(String from, Object? raw) {
    if (!_controllers.contains(from) || !screen.isSharing) return;
    final bucket =
        _buckets.putIfAbsent(from, () => _Bucket(maxEventsPerSecond));
    if (!bucket.take()) return;
    final input = RemoteInput.tryParse(raw);
    if (input == null) return;
    host.emit(RemoteInputReceived(
        roomId: host.roomId, controllerId: from, input: input));
    final target = injector;
    if (target != null) {
      unawaited(target.inject(input, fromParticipantId: from).catchError(
          (Object error) => host.log('input injection failed: $error')));
    }
  }
}

/// Token bucket refilled once per second.
final class _Bucket {
  _Bucket(this.limit) : _tokens = limit;

  final int limit;
  int _tokens;
  int _second = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  bool take() {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (now != _second) {
      _second = now;
      _tokens = limit;
    }
    if (_tokens <= 0) return false;
    _tokens--;
    return true;
  }
}
