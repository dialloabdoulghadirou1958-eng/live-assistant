import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform;

/// Pure routing & echo-gating logic shared by [LiveSessionManager] and unit
/// tests.
///
/// On Chrome / Chromium for Android (including Samsung One UI), calling
/// `getUserMedia` with `echoCancellation: true` triggers Chromium's
/// `AudioManagerAndroid` `MODE_IN_COMMUNICATION`, which routes audio playback
/// to the top handset earpiece and shifts volume keys to Call Volume.
/// Disabling browser voice processing keeps Android Chrome in `MODE_NORMAL`
/// (`STREAM_MUSIC` loudspeaker + hands-free microphone), while [AudioEchoGuard]
/// silences outgoing mic frames briefly as Gemini speaks so the loudspeaker
/// does not feed back into Gemini's VAD.
bool shouldBypassWebVoiceProcessing({
  required bool isWeb,
  required TargetPlatform platform,
  required bool speakerphoneEnabled,
  required bool webBrowserSpeakerFix,
}) {
  return isWeb &&
      platform == TargetPlatform.android &&
      speakerphoneEnabled &&
      webBrowserSpeakerFix;
}

/// Time-windowed outgoing mic silencer active when loudspeaker output plays
/// without hardware/OS acoustic echo cancellation (Chrome Android media mode).
class AudioEchoGuard {
  AudioEchoGuard({
    this.holdDuration = const Duration(milliseconds: 650),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration holdDuration;
  final DateTime Function() _clock;
  DateTime? _suppressUntil;

  /// Minimum normalized RMS amplitude (from `pcmAmplitude`) considered audible
  /// model speech rather than near-zero comfort noise.
  static const double speechActivityThreshold = 0.015;

  bool get isGated {
    final until = _suppressUntil;
    if (until == null) return false;
    return _clock().isBefore(until);
  }

  void notifyModelAudio({required double amplitude}) {
    if (amplitude <= speechActivityThreshold) return;
    _extendHold();
  }

  void notifyModelSpeaking(bool speaking) {
    if (speaking) {
      _extendHold();
    }
  }

  void _extendHold() {
    final candidate = _clock().add(holdDuration);
    final current = _suppressUntil;
    if (current == null || candidate.isAfter(current)) {
      _suppressUntil = candidate;
    }
  }

  /// Returns `true` when outgoing mic PCM should be suppressed (dropped on
  /// WebSocket instead of allocating and sending zeroed Base64 frames).
  bool shouldSuppressOutgoing({
    required bool enabled,
    required bool modelSpeaking,
  }) {
    if (!enabled) return false;
    if (modelSpeaking) {
      _extendHold();
    }
    return modelSpeaking || isGated;
  }

  /// Replaces [chunk] with a zeroed PCM frame of identical byte length while
  /// gating is active and [enabled] is `true`. When [enabled] is `false`
  /// (native hardware AEC or headphones), [chunk] passes straight through for
  /// full-duplex barge-in.
  Uint8List filterOutgoingPcm(
    Uint8List chunk, {
    required bool enabled,
    required bool modelSpeaking,
  }) {
    if (!shouldSuppressOutgoing(
      enabled: enabled,
      modelSpeaking: modelSpeaking,
    )) {
      return chunk;
    }
    return Uint8List(chunk.length);
  }

  void reset() {
    _suppressUntil = null;
  }
}
