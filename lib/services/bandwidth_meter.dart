import 'package:flutter/foundation.dart';

/// Immutable bandwidth snapshot exposed to diagnostics UI.
@immutable
class BandwidthSnapshot {
  const BandwidthSnapshot({
    required this.uploadBytesPerSecond,
    required this.downloadBytesPerSecond,
    required this.totalBytesSent,
    required this.totalBytesReceived,
    required this.isEstimated,
  });

  /// Current outgoing throughput in bytes per second.
  final double uploadBytesPerSecond;

  /// Current incoming throughput in bytes per second.
  final double downloadBytesPerSecond;

  /// Cumulative bytes sent during the current session.
  final int totalBytesSent;

  /// Cumulative bytes received during the current session.
  final int totalBytesReceived;

  /// `true` when derived from WebSocket PCM + protocol overhead estimates,
  /// `false` when read directly from native WebRTC `getStats()`.
  final bool isEstimated;

  double get totalBytesPerSecond =>
      uploadBytesPerSecond + downloadBytesPerSecond;

  int get totalBytes => totalBytesSent + totalBytesReceived;

  double get uploadKbps => uploadBytesPerSecond * 8 / 1000;

  double get downloadKbps => downloadBytesPerSecond * 8 / 1000;

  double get totalKbps => totalBytesPerSecond * 8 / 1000;

  static const empty = BandwidthSnapshot(
    uploadBytesPerSecond: 0,
    downloadBytesPerSecond: 0,
    totalBytesSent: 0,
    totalBytesReceived: 0,
    isEstimated: false,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BandwidthSnapshot &&
        other.uploadBytesPerSecond == uploadBytesPerSecond &&
        other.downloadBytesPerSecond == downloadBytesPerSecond &&
        other.totalBytesSent == totalBytesSent &&
        other.totalBytesReceived == totalBytesReceived &&
        other.isEstimated == isEstimated;
  }

  @override
  int get hashCode => Object.hash(
    uploadBytesPerSecond,
    downloadBytesPerSecond,
    totalBytesSent,
    totalBytesReceived,
    isEstimated,
  );
}

/// Computes live upload/download bytes per second and session totals for both
/// WebSocket (incremental chunk recording with overhead estimate) and WebRTC
/// (cumulative `outbound-rtp` / `inbound-rtp` counters from `getStats()`).
class BandwidthMeter {
  BandwidthMeter({required this.isEstimated});

  final bool isEstimated;

  int _totalSent = 0;
  int _totalReceived = 0;
  int _lastSampleSent = 0;
  int _lastSampleReceived = 0;
  DateTime? _lastSampleAt;
  double _uploadBps = 0;
  double _downloadBps = 0;

  /// Estimates the wire byte footprint of a raw PCM audio chunk transmitted
  /// over Gemini Live WebSocket (`Base64 + JSON envelope + WS/TLS/TCP/IPv4`).
  static int estimateWebSocketWireBytes(
    int pcmBytes, {
    required bool isOutgoing,
  }) {
    if (pcmBytes <= 0) return 0;
    final base64Bytes = ((pcmBytes + 2) ~/ 3) * 4;
    final envelopeBytes = isOutgoing ? 110 : 130;
    final wsHeaderBytes = isOutgoing ? 6 : 4;
    const tlsTcpIpBytes = 29 + 52;
    return base64Bytes + envelopeBytes + wsHeaderBytes + tlsTcpIpBytes;
  }

  /// Adds [bytes] to the outgoing counter (WebSocket incremental mode).
  void recordSent(int bytes) {
    if (bytes <= 0) return;
    _totalSent += bytes;
  }

  /// Adds [bytes] to the incoming counter (WebSocket incremental mode).
  void recordReceived(int bytes) {
    if (bytes <= 0) return;
    _totalReceived += bytes;
  }

  /// Updates rates from cumulative counters (WebRTC `getStats()` mode).
  ///
  /// Handles peer connection resets gracefully if cumulative counters drop.
  BandwidthSnapshot updateFromCumulative({
    required int bytesSent,
    required int bytesReceived,
    DateTime? now,
  }) {
    final safeSent = bytesSent < 0 ? 0 : bytesSent;
    final safeReceived = bytesReceived < 0 ? 0 : bytesReceived;
    final ts = now ?? DateTime.now();

    if (safeSent < _totalSent || safeReceived < _totalReceived) {
      // PeerConnection restarted: reset baseline instead of emitting negatives.
      _totalSent = safeSent;
      _totalReceived = safeReceived;
      _lastSampleSent = safeSent;
      _lastSampleReceived = safeReceived;
      _lastSampleAt = ts;
      _uploadBps = 0;
      _downloadBps = 0;
      return current;
    }

    _totalSent = safeSent;
    _totalReceived = safeReceived;
    return sample(now: ts);
  }

  /// Computes updated per-second throughput since the previous sample.
  BandwidthSnapshot sample({DateTime? now}) {
    final ts = now ?? DateTime.now();
    final prevAt = _lastSampleAt;
    if (prevAt == null) {
      _lastSampleAt = ts;
      _lastSampleSent = _totalSent;
      _lastSampleReceived = _totalReceived;
      _uploadBps = 0;
      _downloadBps = 0;
      return current;
    }

    final elapsedMs = ts.difference(prevAt).inMilliseconds;
    if (elapsedMs <= 0) {
      return current;
    }
    final elapsedSec = elapsedMs / 1000.0;
    final deltaSent = _totalSent - _lastSampleSent;
    final deltaReceived = _totalReceived - _lastSampleReceived;

    _uploadBps = deltaSent > 0 ? deltaSent / elapsedSec : 0;
    _downloadBps = deltaReceived > 0 ? deltaReceived / elapsedSec : 0;
    _lastSampleSent = _totalSent;
    _lastSampleReceived = _totalReceived;
    _lastSampleAt = ts;
    return current;
  }

  BandwidthSnapshot get current => BandwidthSnapshot(
    uploadBytesPerSecond: _uploadBps,
    downloadBytesPerSecond: _downloadBps,
    totalBytesSent: _totalSent,
    totalBytesReceived: _totalReceived,
    isEstimated: isEstimated,
  );

  void reset() {
    _totalSent = 0;
    _totalReceived = 0;
    _lastSampleSent = 0;
    _lastSampleReceived = 0;
    _lastSampleAt = null;
    _uploadBps = 0;
    _downloadBps = 0;
  }

  /// Formats throughput as `Ko/s · kbps` (or `o/s` for tiny traffic).
  static String formatRate(double bytesPerSecond) {
    final safe = bytesPerSecond < 0 ? 0.0 : bytesPerSecond;
    final kbps = (safe * 8 / 1000).round();
    if (safe < 1024) {
      return '${safe.round()} o/s · $kbps kbps';
    }
    final koPerSec = safe / 1024;
    if (koPerSec < 1024) {
      return '${koPerSec.toStringAsFixed(1)} Ko/s · $kbps kbps';
    }
    final moPerSec = koPerSec / 1024;
    return '${moPerSec.toStringAsFixed(2)} Mo/s · $kbps kbps';
  }

  /// Formats cumulative bytes as `o`, `Ko`, or `Mo`.
  static String formatTotal(int bytes) {
    final safe = bytes < 0 ? 0 : bytes;
    if (safe < 1024) return '$safe o';
    final ko = safe / 1024;
    if (ko < 1024) return '${ko.toStringAsFixed(1)} Ko';
    return '${(ko / 1024).toStringAsFixed(2)} Mo';
  }
}
