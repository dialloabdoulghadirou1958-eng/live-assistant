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
    this.audioBytesSent = 0,
    this.audioBytesReceived = 0,
    this.controlBytesSent = 0,
    this.controlBytesReceived = 0,
    this.savedSilenceBytes = 0,
    this.savedSilenceWireBytes = 0,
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

  /// Cumulative outgoing audio payload/wire bytes attributed to audio.
  final int audioBytesSent;

  /// Cumulative incoming audio payload/wire bytes attributed to audio.
  final int audioBytesReceived;

  /// Cumulative outgoing non-audio control/JSON bytes (text turns, context
  /// updates, DataChannel events).
  final int controlBytesSent;

  /// Cumulative incoming non-audio control/JSON bytes (transcripts, events).
  final int controlBytesReceived;

  /// Raw PCM audio bytes avoided via local VAD silence gate or echo-guard drop.
  final int savedSilenceBytes;

  /// Estimated wire bytes saved (including Base64 + JSON + framing overhead).
  final int savedSilenceWireBytes;

  double get totalBytesPerSecond =>
      uploadBytesPerSecond + downloadBytesPerSecond;

  int get totalBytes => totalBytesSent + totalBytesReceived;

  int get totalAudioBytes => audioBytesSent + audioBytesReceived;

  int get totalControlBytes => controlBytesSent + controlBytesReceived;

  double get uploadKbps => uploadBytesPerSecond * 8 / 1000;

  double get downloadKbps => downloadBytesPerSecond * 8 / 1000;

  double get totalKbps => totalBytesPerSecond * 8 / 1000;

  /// Estimated uplink silence reduction ratio (0..100 %).
  double get uplinkSavingsPercent {
    final baseline = totalBytesSent + savedSilenceWireBytes;
    if (baseline <= 0 || savedSilenceWireBytes <= 0) return 0;
    return (savedSilenceWireBytes / baseline * 100).clamp(0.0, 100.0);
  }

  /// Average bytes per minute over [duration].
  double bytesPerMinute(Duration duration) {
    final seconds = duration.inMilliseconds / 1000.0;
    if (seconds <= 0) return 0;
    return totalBytes / seconds * 60.0;
  }

  static const empty = BandwidthSnapshot(
    uploadBytesPerSecond: 0,
    downloadBytesPerSecond: 0,
    totalBytesSent: 0,
    totalBytesReceived: 0,
    isEstimated: false,
  );

  /// Explicit methodological caveat shown in developer diagnostics.
  static const String measurementCaveat =
      'Mesures applicatives / RTP uniquement : le volume réellement facturé '
      'par l’opérateur inclut également les en-têtes réseau (IP/UDP/TCP/TLS), '
      'STUN/ICE et les retransmissions radio.';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BandwidthSnapshot &&
        other.uploadBytesPerSecond == uploadBytesPerSecond &&
        other.downloadBytesPerSecond == downloadBytesPerSecond &&
        other.totalBytesSent == totalBytesSent &&
        other.totalBytesReceived == totalBytesReceived &&
        other.isEstimated == isEstimated &&
        other.audioBytesSent == audioBytesSent &&
        other.audioBytesReceived == audioBytesReceived &&
        other.controlBytesSent == controlBytesSent &&
        other.controlBytesReceived == controlBytesReceived &&
        other.savedSilenceBytes == savedSilenceBytes &&
        other.savedSilenceWireBytes == savedSilenceWireBytes;
  }

  @override
  int get hashCode => Object.hash(
    uploadBytesPerSecond,
    downloadBytesPerSecond,
    totalBytesSent,
    totalBytesReceived,
    isEstimated,
    audioBytesSent,
    audioBytesReceived,
    controlBytesSent,
    controlBytesReceived,
    savedSilenceBytes,
    savedSilenceWireBytes,
  );
}

/// Computes live upload/download bytes per second, session totals, audio vs
/// control breakdown, and silence-gate savings for both WebSocket and WebRTC.
class BandwidthMeter {
  BandwidthMeter({required this.isEstimated});

  final bool isEstimated;

  int _totalSent = 0;
  int _totalReceived = 0;
  int _audioSent = 0;
  int _audioReceived = 0;
  int _controlSent = 0;
  int _controlReceived = 0;
  int _savedSilenceBytes = 0;
  int _savedSilenceWireBytes = 0;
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

  /// Estimates the wire byte footprint of a JSON control message over
  /// WebSocket (`UTF-8 payload + WS/TLS/TCP/IPv4` framing).
  static int estimateJsonWireBytes(int utf8Bytes, {required bool isOutgoing}) {
    if (utf8Bytes <= 0) return 0;
    final wsHeaderBytes = isOutgoing ? 6 : 4;
    const tlsTcpIpBytes = 29 + 52;
    return utf8Bytes + wsHeaderBytes + tlsTcpIpBytes;
  }

  /// Adds [bytes] to the outgoing counter (WebSocket incremental mode).
  void recordSent(int bytes) {
    if (bytes <= 0) return;
    _totalSent += bytes;
    _audioSent += bytes;
  }

  /// Adds [bytes] to the incoming counter (WebSocket incremental mode).
  void recordReceived(int bytes) {
    if (bytes <= 0) return;
    _totalReceived += bytes;
    _audioReceived += bytes;
  }

  /// Records outgoing control/JSON bytes separately from audio.
  void recordControlSent(int bytes, {bool addToTotal = true}) {
    if (bytes <= 0) return;
    _controlSent += bytes;
    if (addToTotal) {
      _totalSent += bytes;
    }
  }

  /// Records incoming control/JSON bytes separately from audio.
  void recordControlReceived(int bytes, {bool addToTotal = true}) {
    if (bytes <= 0) return;
    _controlReceived += bytes;
    if (addToTotal) {
      _totalReceived += bytes;
    }
  }

  /// Records raw PCM silence bytes suppressed before hitting the network.
  void recordSavedSilence(int pcmBytes) {
    if (pcmBytes <= 0) return;
    _savedSilenceBytes += pcmBytes;
    _savedSilenceWireBytes += estimateWebSocketWireBytes(
      pcmBytes,
      isOutgoing: true,
    );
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

    if (safeSent < _audioSent || safeReceived < _audioReceived) {
      // PeerConnection restarted: reset RTP baseline instead of negatives.
      _audioSent = safeSent;
      _audioReceived = safeReceived;
      _totalSent = safeSent + _controlSent;
      _totalReceived = safeReceived + _controlReceived;
      _lastSampleSent = _totalSent;
      _lastSampleReceived = _totalReceived;
      _lastSampleAt = ts;
      _uploadBps = 0;
      _downloadBps = 0;
      return current;
    }

    _audioSent = safeSent;
    _audioReceived = safeReceived;
    _totalSent = safeSent + _controlSent;
    _totalReceived = safeReceived + _controlReceived;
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
    audioBytesSent: _audioSent,
    audioBytesReceived: _audioReceived,
    controlBytesSent: _controlSent,
    controlBytesReceived: _controlReceived,
    savedSilenceBytes: _savedSilenceBytes,
    savedSilenceWireBytes: _savedSilenceWireBytes,
  );

  void reset() {
    _totalSent = 0;
    _totalReceived = 0;
    _audioSent = 0;
    _audioReceived = 0;
    _controlSent = 0;
    _controlReceived = 0;
    _savedSilenceBytes = 0;
    _savedSilenceWireBytes = 0;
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

  /// Formats bytes per minute cleanly (`Ko/min` or `Mo/min`).
  static String formatPerMinute(double bytesPerMin) {
    final safe = bytesPerMin < 0 ? 0.0 : bytesPerMin;
    final ko = safe / 1024;
    if (ko < 1024) return '${ko.toStringAsFixed(1)} Ko/min';
    return '${(ko / 1024).toStringAsFixed(2)} Mo/min';
  }
}
