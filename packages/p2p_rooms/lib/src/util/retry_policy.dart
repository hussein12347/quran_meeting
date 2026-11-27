import 'dart:math';

import '../errors/p2p_exception.dart';

/// Bounded exponential backoff used for reconnection attempts.
final class RetryPolicy {
  /// Creates a policy.
  const RetryPolicy({
    this.maxAttempts = 5,
    this.initialDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 30),
    this.multiplier = 2.0,
    this.jitter = 0.2,
    this.iceRestartAttempts = 2,
  });

  /// A policy that never retries.
  static const RetryPolicy none = RetryPolicy(maxAttempts: 0);

  /// Number of attempts before a connection is declared lost.
  final int maxAttempts;

  /// Delay before the first attempt.
  final Duration initialDelay;

  /// Upper bound for any delay.
  final Duration maxDelay;

  /// Growth factor between attempts.
  final double multiplier;

  /// Fraction of the delay randomized in both directions (0..1).
  final double jitter;

  /// Attempts that try an ICE restart before the peer connection is rebuilt.
  final int iceRestartAttempts;

  /// Delay before [attempt] (1-based), without jitter when [random] is null.
  Duration delayFor(int attempt, {Random? random}) {
    final exponent = max(0, attempt - 1);
    final raw = initialDelay.inMilliseconds * pow(multiplier, exponent);
    final capped = min(raw, maxDelay.inMilliseconds.toDouble());
    if (random == null || jitter == 0) {
      return Duration(milliseconds: capped.round());
    }
    final spread = capped * jitter;
    final shifted = capped + (random.nextDouble() * 2 - 1) * spread;
    return Duration(milliseconds: max(0, shifted.round()));
  }

  /// Throws [P2PException] if a value is out of range.
  void validate() {
    if (maxAttempts < 0 || maxAttempts > 100) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'maxAttempts must be 0..100');
    }
    if (initialDelay <= Duration.zero || maxDelay < initialDelay) {
      throw const P2PException(P2PErrorCode.invalidConfiguration,
          'initialDelay must be positive and not above maxDelay');
    }
    if (multiplier < 1.0 || multiplier > 10.0) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'multiplier must be 1..10');
    }
    if (jitter < 0 || jitter > 1) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'jitter must be 0..1');
    }
    if (iceRestartAttempts < 0) {
      throw const P2PException(
          P2PErrorCode.invalidConfiguration, 'iceRestartAttempts must be >= 0');
    }
  }
}
