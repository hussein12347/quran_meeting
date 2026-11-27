import 'dart:async';
import 'dart:collection';

/// Fan-out stream where every listener owns a bounded buffer.
///
/// A listener that pauses its subscription (for example with `await for`)
/// accumulates at most [maxBuffered] events; older events are discarded first.
/// Events published before the first listener attached are replayed to it.
final class EventHub<T> {
  /// Creates a hub whose per-listener buffer holds [maxBuffered] events.
  EventHub({required this.maxBuffered});

  /// Maximum number of buffered events per paused listener.
  final int maxBuffered;

  final List<_Subscriber<T>> _subscribers = <_Subscriber<T>>[];
  final Queue<T> _backlog = Queue<T>();
  bool _everListened = false;
  bool _closed = false;
  int _dropped = 0;

  /// Number of events discarded because a listener was too slow.
  int get droppedEvents => _dropped;

  /// Stream delivering every event published after the listener attached.
  Stream<T> get stream => Stream<T>.multi((MultiStreamController<T> controller) {
        if (_closed) {
          controller.close();
          return;
        }
        final subscriber = _Subscriber<T>(controller, maxBuffered, () => _dropped++);
        _subscribers.add(subscriber);
        if (!_everListened) {
          _everListened = true;
          while (_backlog.isNotEmpty) {
            subscriber.add(_backlog.removeFirst());
          }
        }
        controller.onResume = subscriber.drain;
        controller.onCancel = () {
          _subscribers.remove(subscriber);
        };
      });

  /// Publishes [event] to all current listeners.
  void add(T event) {
    if (_closed) return;
    if (!_everListened) {
      _backlog.addLast(event);
      while (_backlog.length > maxBuffered) {
        _backlog.removeFirst();
      }
      return;
    }
    for (final subscriber in List<_Subscriber<T>>.of(_subscribers)) {
      subscriber.add(event);
    }
  }

  /// Completes all listeners.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final subscriber in List<_Subscriber<T>>.of(_subscribers)) {
      subscriber.close();
    }
    _subscribers.clear();
  }
}

final class _Subscriber<T> {
  _Subscriber(this._controller, this._limit, this._onDrop);

  final MultiStreamController<T> _controller;
  final int _limit;
  final void Function() _onDrop;
  final Queue<T> _queue = Queue<T>();

  void add(T event) {
    if (_controller.isClosed) return;
    if (_controller.isPaused || _queue.isNotEmpty) {
      _queue.addLast(event);
      while (_queue.length > _limit) {
        _queue.removeFirst();
        _onDrop();
      }
      return;
    }
    _controller.add(event);
  }

  void drain() {
    while (!_controller.isPaused && _queue.isNotEmpty) {
      _controller.add(_queue.removeFirst());
    }
  }

  void close() {
    drain();
    _controller.close();
  }
}
