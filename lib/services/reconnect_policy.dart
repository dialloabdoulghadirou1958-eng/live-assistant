import 'dart:math' as math;

import 'package:gemini_live/gemini_live.dart';

/// Exponential backoff reconnection policy with bounded random jitter.
///
/// The package's default [GeminiLiveReconnectPolicy] is deterministic: if
/// Google drops many sessions simultaneously (e.g. a server roll or `GoAway`
/// wave), every client retries on the exact same schedule. Adding bounded
/// symmetric jitter (±[jitterRatio]) spreads retries while respecting
/// [initialDelay] and [maxDelay].
///
/// Pure Dart and deterministic when given a seeded [math.Random] so unit
/// tests can assert exact bounds without flakiness.
class JitteredReconnectPolicy extends GeminiLiveReconnectPolicy {
  JitteredReconnectPolicy({
    super.maxAttempts = 5,
    super.initialDelay = const Duration(milliseconds: 500),
    super.maxDelay = const Duration(seconds: 12),
    super.backoffMultiplier = 2.0,
    super.reconnectOnGoAway = true,
    super.reconnectOnAbnormalClose = true,
    this.jitterRatio = 0.25,
    math.Random? random,
  }) : assert(jitterRatio >= 0.0 && jitterRatio <= 0.5),
       _random = random ?? math.Random();

  /// Maximum symmetric jitter fraction (0.25 = ±25% around base delay).
  final double jitterRatio;
  final math.Random _random;

  @override
  Duration delayForAttempt(int attempt) {
    final baseMs = super.delayForAttempt(attempt).inMilliseconds;
    if (jitterRatio == 0.0) {
      return Duration(milliseconds: baseMs);
    }
    // Uniform value in [-jitterRatio, +jitterRatio].
    final jitterFactor =
        1.0 + ((_random.nextDouble() * 2.0) - 1.0) * jitterRatio;
    final jitteredMs = (baseMs * jitterFactor).round();
    final minMs = initialDelay.inMilliseconds;
    final maxMs = math.max(minMs, maxDelay.inMilliseconds);
    return Duration(milliseconds: jitteredMs.clamp(minMs, maxMs));
  }
}
