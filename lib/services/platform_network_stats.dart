import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Immutable snapshot of OS-level per-UID network counters returned by Android
/// `TrafficStats.getUidRxBytes(uid)` / `TrafficStats.getUidTxBytes(uid)`.
///
/// Unlike RTP/WebSocket estimates, these counters include all sockets opened by
/// the application UID (SRTP/UDP/TCP/TLS/ICE/HTTPS). Returns `supported: false`
/// on Web, desktop, unit tests, or devices returning `TrafficStats.UNSUPPORTED`.
@immutable
class UidTrafficCounters {
  const UidTrafficCounters({
    required this.rxBytes,
    required this.txBytes,
    required this.supported,
    required this.source,
    this.uid,
    this.capturedAt,
  });

  final int rxBytes;
  final int txBytes;
  final bool supported;
  final String source;
  final int? uid;
  final DateTime? capturedAt;

  int get totalBytes => supported ? rxBytes + txBytes : 0;

  static const UidTrafficCounters unsupported = UidTrafficCounters(
    rxBytes: -1,
    txBytes: -1,
    supported: false,
    source: 'unsupported',
  );

  /// Computes the traffic delta relative to an earlier [baseline] snapshot.
  /// Returns `null` if either snapshot is unsupported or if counters reset.
  UidTrafficDelta? deltaSince(UidTrafficCounters baseline) {
    if (!supported || !baseline.supported) return null;
    final deltaRx = rxBytes - baseline.rxBytes;
    final deltaTx = txBytes - baseline.txBytes;
    if (deltaRx < 0 || deltaTx < 0) return null;
    final elapsed = (capturedAt != null && baseline.capturedAt != null)
        ? capturedAt!.difference(baseline.capturedAt!)
        : null;
    return UidTrafficDelta(
      rxBytes: deltaRx,
      txBytes: deltaTx,
      elapsed: elapsed,
      source: source,
    );
  }
}

/// Measured RX/TX delta between two Android `TrafficStats` UID snapshots.
@immutable
class UidTrafficDelta {
  const UidTrafficDelta({
    required this.rxBytes,
    required this.txBytes,
    required this.source,
    this.elapsed,
  });

  final int rxBytes;
  final int txBytes;
  final Duration? elapsed;
  final String source;

  int get totalBytes => rxBytes + txBytes;

  /// Decimal megabytes (`MB`, 10^6 bytes) used by telecom carriers.
  double get totalMbDecimal => totalBytes / 1000000.0;

  /// French alias kept for compatibility (`10^6` bytes).
  double get totalMoDecimal => totalMbDecimal;

  /// Binary mebibytes (`MiB`, 2^20 bytes).
  double get totalMioBinary => totalBytes / (1024.0 * 1024.0);
}

/// Bridge to the native Android `TrafficStats` MethodChannel.
///
/// Safe no-op returning [UidTrafficCounters.unsupported] on Web, desktop, iOS,
/// or inside widget/unit tests where no platform channel handler is registered.
class PlatformNetworkStats {
  PlatformNetworkStats._();

  static const MethodChannel _channel = MethodChannel(
    'live_assistant/network_stats',
  );

  static bool get _isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<UidTrafficCounters> readUidCounters() async {
    if (!_isAndroidNative) {
      return UidTrafficCounters.unsupported;
    }
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'getUidByteCounters',
      );
      if (raw == null) return UidTrafficCounters.unsupported;
      final supported = raw['supported'] == true;
      final rxBytes = (raw['rxBytes'] as num?)?.toInt() ?? -1;
      final txBytes = (raw['txBytes'] as num?)?.toInt() ?? -1;
      if (!supported || rxBytes < 0 || txBytes < 0) {
        return UidTrafficCounters.unsupported;
      }
      return UidTrafficCounters(
        uid: (raw['uid'] as num?)?.toInt(),
        rxBytes: rxBytes,
        txBytes: txBytes,
        supported: true,
        source: (raw['source'] as String?) ?? 'TrafficStats.UID',
        capturedAt: DateTime.now().toUtc(),
      );
    } on MissingPluginException {
      return UidTrafficCounters.unsupported;
    } on PlatformException {
      return UidTrafficCounters.unsupported;
    }
  }
}
