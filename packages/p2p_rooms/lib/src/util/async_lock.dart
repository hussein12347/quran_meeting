import 'dart:async';

/// Serializes asynchronous operations in submission order.
final class AsyncLock {
  Future<void> _tail = Future<void>.value();

  /// Runs [action] after all previously submitted actions finished.
  Future<T> run<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final previous = _tail;
    _tail = completer.future.then<void>((_) {}, onError: (Object _) {});
    previous.then<void>((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }
}
