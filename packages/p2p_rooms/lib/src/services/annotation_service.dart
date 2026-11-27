import 'dart:async';

import '../errors/p2p_exception.dart';
import '../events/room_events.dart';
import 'screen_share_service.dart';
import 'service_host.dart';
import 'share_models.dart';

/// Drawing and laser pointer over a shared screen.
///
/// The sharer chooses who may draw. Messages carry normalized coordinates so
/// every viewer can render them over its own copy of the share. Strokes are
/// not replayed to participants who join later.
final class AnnotationService {
  /// Creates the service.
  AnnotationService({
    required this.host,
    required this.screen,
    this.maxMessagesPerSecond = 120,
  });

  /// Owning room.
  final RoomServiceHost host;

  /// Screen sharing state.
  final ScreenShareService screen;

  /// Messages accepted per second from one author.
  final int maxMessagesPerSecond;

  bool _everyone = false;
  final Set<String> _allowed = <String>{};
  final Map<String, ({bool everyone, Set<String> ids})> _remote =
      <String, ({bool everyone, Set<String> ids})>{};
  final Map<String, List<int>> _recent = <String, List<int>>{};
  bool _disposed = false;

  /// Whether the local participant may draw on the share of [sharerId].
  bool canDraw(String sharerId) {
    if (sharerId == host.selfId) return screen.isSharing;
    if (!screen.isActive(sharerId)) return false;
    final permission = _remote[sharerId];
    if (permission == null) return false;
    return permission.everyone || permission.ids.contains(host.selfId);
  }

  /// Sends [annotation] over the share of [sharerId].
  Future<void> send(String sharerId, Annotation annotation) async {
    if (_disposed) {
      throw const P2PException(P2PErrorCode.disposed, 'The room is closed');
    }
    if (!canDraw(sharerId)) {
      throw const P2PException(
          P2PErrorCode.notAuthorized, 'You may not draw on that screen');
    }
    final laser = annotation.kind == AnnotationKind.laser;
    await host.sendJson(
      laser ? laserTopic : annotationTopic,
      <String, dynamic>{'t': 'a', 's': sharerId, 'a': annotation.toJson()},
      reliable: !laser,
    );
    if (sharerId != host.selfId || screen.isSharing) {
      host.emit(AnnotationReceived(
          roomId: host.roomId,
          participantId: host.selfId,
          sharerId: sharerId,
          annotation: annotation));
    }
  }

  /// Sharer only: lets everybody draw, or only [participants].
  Future<void> setPermission(
      {bool everyone = false, Iterable<String> participants = const <String>[]}) async {
    if (!screen.isSharing) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'You are not sharing your screen');
    }
    _everyone = everyone;
    _allowed
      ..clear()
      ..addAll(participants.where((String id) => id != host.selfId));
    await _announce();
    host.emit(AnnotationPermissionChanged(
        roomId: host.roomId,
        sharerId: host.selfId,
        everyone: _everyone,
        participantIds: _allowed.toList()));
  }

  /// Handles a message from [from] on [annotationTopic] or [laserTopic].
  void handle(String from, Map<String, dynamic> body) {
    if (_disposed || !host.isMember(from)) return;
    switch (body['t']) {
      case 'perm':
        if (!screen.isActive(from)) return;
        final ids = body['ids'];
        final set = <String>{
          if (ids is List)
            for (final id in ids)
              if (id is String && id.length <= 64) id
        };
        final everyone = body['all'] == true;
        _remote[from] = (everyone: everyone, ids: set);
        host.emit(AnnotationPermissionChanged(
            roomId: host.roomId,
            sharerId: from,
            everyone: everyone,
            participantIds: set.toList()));
      case 'a':
        _onAnnotation(from, body);
    }
  }

  /// A participant joined: the sharer repeats the permissions.
  void onMemberJoined(String id) {
    if (screen.isSharing && (_everyone || _allowed.isNotEmpty)) {
      unawaited(host
          .sendJson(annotationTopic, _permBody(), to: id)
          .catchError((Object _) {}));
    }
  }

  /// A share ended.
  void onShareEnded(String sharerId) {
    if (sharerId == host.selfId) {
      _everyone = false;
      _allowed.clear();
    } else {
      _remote.remove(sharerId);
    }
  }

  /// A participant left.
  void onMemberRemoved(String id) {
    _recent.remove(id);
    _allowed.remove(id);
  }

  /// Releases state.
  void dispose() {
    _disposed = true;
    _remote.clear();
    _recent.clear();
  }

  Map<String, dynamic> _permBody() => <String, dynamic>{
        't': 'perm',
        'all': _everyone,
        'ids': _allowed.toList(),
      };

  Future<void> _announce() async {
    try {
      await host.sendJson(annotationTopic, _permBody());
    } catch (error) {
      host.log('annotation permission broadcast failed: $error');
    }
  }

  void _onAnnotation(String from, Map<String, dynamic> body) {
    final sharer = body['s'];
    if (sharer is! String || !screen.isActive(sharer)) return;
    final allowed = from == sharer ||
        (sharer == host.selfId && (_everyone || _allowed.contains(from))) ||
        (sharer != host.selfId &&
            ((_remote[sharer]?.everyone ?? false) ||
                (_remote[sharer]?.ids.contains(from) ?? false)));
    if (!allowed) return;
    if (!_withinRate(from)) return;
    final annotation = Annotation.tryParse(body['a']);
    if (annotation == null) return;
    host.emit(AnnotationReceived(
        roomId: host.roomId,
        participantId: from,
        sharerId: sharer,
        annotation: annotation));
  }

  bool _withinRate(String from) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = _recent.putIfAbsent(from, () => <int>[]);
    list.removeWhere((int t) => now - t > 1000);
    if (list.length >= maxMessagesPerSecond) return false;
    list.add(now);
    return true;
  }
}
