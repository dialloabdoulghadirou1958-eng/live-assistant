import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Audio pipeline contract used by [LiveSessionManager].
///
/// Pure Dart on purpose: production implements this with the `record`
/// microphone and the SoLoud playback engine (`audio_service.dart`), while
/// tests substitute a fake and never touch native plugins (whose build
/// hooks would otherwise break `flutter test` on machines without a
/// desktop C++ toolchain).
///
/// Formats:
/// - Input : 16-bit PCM, 16 000 Hz, mono (microphone).
/// - Output: 16-bit PCM, 24 000 Hz, mono (Gemini Live response audio).
abstract class LiveAudioService {
  /// Real input level (0..1) computed from actual mic PCM (RMS).
  ValueListenable<double> get micAmplitude;

  /// Real output level (0..1) computed from actual received PCM (RMS).
  ValueListenable<double> get outputAmplitude;

  bool get isRecording;

  /// Whether hands-free loudspeaker routing is preferred over the earpiece.
  bool get speakerphoneOn;

  /// Pre-warms audio playback / browser audio session synchronously inside
  /// the user's tap gesture before async permission or network steps run.
  Future<void> prepareForSession();

  /// Updates loudspeaker vs. earpiece preference (and reapplies native routing
  /// when a session is active).
  Future<void> setSpeakerphoneOn(bool enabled);

  /// Optional user-facing reason when [ensureMicPermission] returned `false`.
  String? get lastMicPermissionError;

  /// Checks/requests mic permission. Returns true when granted.
  Future<bool> ensureMicPermission();

  /// Starts streaming mic PCM into [onChunk]. Returns null on success,
  /// or a user-facing error message on failure.
  ///
  /// When [useVoiceProcessing] is `true` (default), hardware/browser
  /// `echoCancel`, `noiseSuppress`, and `autoGain` are enabled. Setting it to
  /// `false` avoids Chrome Android's `MODE_IN_COMMUNICATION` earpiece lock
  /// when paired with caller-side echo gating.
  Future<String?> startMic(
    void Function(Uint8List chunk) onChunk, {
    bool useVoiceProcessing = true,
  });

  Future<void> stopMic();

  /// Feeds a received PCM chunk into the continuous playback stream.
  Future<void> playPcmChunk(Uint8List pcm);

  /// Barge-in: immediately drops all queued model audio.
  Future<void> flushPlayback();

  Future<void> stopPlayback();

  Future<void> dispose();
}

/// RMS amplitude of a 16-bit little-endian PCM buffer, normalized to
/// 0..1 (silence → 0, full-scale → 1). An odd trailing byte is ignored.
double pcmAmplitude(Uint8List pcm) {
  if (pcm.length < 2) return 0;
  final usableLength = pcm.length.isEven ? pcm.length : pcm.length - 1;
  final data = ByteData.sublistView(pcm, 0, usableLength);
  final sampleCount = usableLength ~/ 2;
  var sumSquares = 0.0;
  for (var i = 0; i < sampleCount; i++) {
    final sample = data.getInt16(i * 2, Endian.little) / 32768.0;
    sumSquares += sample * sample;
  }
  final rms = math.sqrt(sumSquares / sampleCount);
  return (rms * 4).clamp(0.0, 1.0);
}

/// Maintains strict 16-bit (`s16le`) sample alignment across arbitrary network
/// chunk boundaries by carrying over a single trailing odd byte to the next
/// chunk instead of misaligning every subsequent sample.
class Pcm16ByteAligner {
  int? _pendingByte;

  Uint8List align(Uint8List chunk) {
    final carry = _pendingByte;
    if (carry == null && chunk.length.isEven) {
      return chunk;
    }
    if (chunk.isEmpty) {
      return Uint8List(0);
    }
    final total = chunk.length + (carry == null ? 0 : 1);
    final alignedLen = total & ~1;
    final hasNewCarry = total.isOdd;
    final out = alignedLen == 0 ? Uint8List(0) : Uint8List(alignedLen);
    var writeIdx = 0;
    if (carry != null && alignedLen > 0) {
      out[writeIdx++] = carry;
    }
    final copyFromChunk = alignedLen - writeIdx;
    if (copyFromChunk > 0) {
      out.setRange(writeIdx, alignedLen, chunk, 0);
    }
    _pendingByte = hasNewCarry ? chunk[chunk.length - 1] : null;
    return out;
  }

  void reset() {
    _pendingByte = null;
  }
}
