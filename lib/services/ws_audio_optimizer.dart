import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'network_profile.dart';

/// Single-pass acoustic metrics computed without heap allocations.
class PcmFrameStats {
  const PcmFrameStats({
    required this.rms,
    required this.zeroCrossingRate,
    required this.peakAbs,
  });

  /// Normalized RMS energy (0..1).
  final double rms;

  /// Ratio of sign transitions across adjacent samples (0..1). Steady low-
  /// frequency hum sits near 0.002–0.012; natural speech typically 0.04–0.35.
  final double zeroCrossingRate;

  /// Peak normalized sample magnitude (0..1).
  final double peakAbs;

  /// Peak-to-RMS crest factor (high on isolated clicks/desk knocks).
  double get crestFactor => rms <= 1e-6 ? 0 : peakAbs / rms;
}

/// Computes normalized RMS, zero-crossing rate, and peak magnitude of a 16-bit
/// little-endian PCM buffer in a single zero-allocation pass.
PcmFrameStats computePcmStats(Uint8List pcm) {
  if (pcm.length < 2) {
    return const PcmFrameStats(rms: 0, zeroCrossingRate: 0, peakAbs: 0);
  }
  final usableLength = pcm.length.isEven ? pcm.length : pcm.length - 1;
  final data = ByteData.sublistView(pcm, 0, usableLength);
  final sampleCount = usableLength ~/ 2;
  var sumSquares = 0.0;
  var peakAbs = 0.0;
  var zeroCrossings = 0;
  var prevSign = 0;
  for (var i = 0; i < sampleCount; i++) {
    final sample = data.getInt16(i * 2, Endian.little) / 32768.0;
    sumSquares += sample * sample;
    final absVal = sample < 0 ? -sample : sample;
    if (absVal > peakAbs) peakAbs = absVal;
    final sign = sample > 0 ? 1 : (sample < 0 ? -1 : 0);
    if (sign != 0) {
      if (prevSign != 0 && sign != prevSign) zeroCrossings++;
      prevSign = sign;
    }
  }
  final zcr = sampleCount > 1 ? zeroCrossings / (sampleCount - 1) : 0.0;
  return PcmFrameStats(
    rms: math.sqrt(sumSquares / sampleCount),
    zeroCrossingRate: zcr,
    peakAbs: peakAbs,
  );
}

/// Computes raw normalized RMS energy (0..1) of a 16-bit little-endian PCM
/// buffer in a single zero-allocation pass.
double computePcmRms(Uint8List pcm) => computePcmStats(pcm).rms;

/// Result of passing a mic PCM chunk through [LocalVadSilenceGate].
class VadGateDecision {
  const VadGateDecision({
    required this.chunksToSend,
    required this.suppressedPcmBytes,
    required this.isSpeechActive,
    this.isOnset = false,
    this.endedUtterance = false,
  });

  /// Ordered PCM chunks to transmit right now (empty when silence is gated;
  /// may contain pre-roll frames followed by current chunk on speech onset).
  final List<Uint8List> chunksToSend;

  /// Number of raw PCM bytes dropped during silence suppression.
  final int suppressedPcmBytes;

  /// Current VAD speech state (including hangover tail).
  final bool isSpeechActive;

  /// `true` on the rising edge when speech resumes from sustained silence
  /// (allows callers to bypass steady-state coalescing for instant barge-in).
  final bool isOnset;

  /// `true` exactly once when an utterance with real speech (`>= 2` active
  /// frames) finishes its hangover tail and transitions to silence. Safe to
  /// map onto Gemini Live `audioStreamEnd: true`.
  final bool endedUtterance;
}

/// Lightweight adaptive-noise-floor Voice Activity Detector (DTX-style gate)
/// for WebSocket PCM streaming.
///
/// Key conversational guarantees:
/// - **Pre-roll ring buffer** flushes recent silent frames when speech resumes
///   so initial plosives and first syllables are never clipped.
/// - **Hangover tail** (700–1100 ms) keeps frames flowing after pauses so
///   server-side Gemini VAD (`automaticActivityDetection`) still sees natural
///   word breaks and end-of-turn silence cleanly.
/// - **Full-duplex barge-in safe**: never disables the microphone when the
///   assistant is speaking; uses a modest [bargeInThresholdMultiplier] only to
///   reduce mild residual echo triggers.
/// - **Adaptive noise floor**: tracks quiet background energy slowly so noisy
///   environments do not keep the uplink permanently wide open.
class LocalVadSilenceGate {
  LocalVadSilenceGate({
    this._profile = WebSocketAudioProfile.balanced,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  WebSocketAudioProfile _profile;

  final Queue<Uint8List> _preRoll = Queue<Uint8List>();
  DateTime? _hangoverUntil;
  bool _inSpeech = false;
  double _noiseFloorRms = 0.004;
  int _sentPcmBytes = 0;
  int _suppressedPcmBytes = 0;
  int _sentFrames = 0;
  int _suppressedFrames = 0;
  int _speechOnsets = 0;
  int _utteranceVoiceFrames = 0;
  int _endedUtterances = 0;
  int _rejectedNoiseFrames = 0;

  WebSocketAudioProfile get profile => _profile;
  bool get isSpeechActive => _inSpeech;
  double get noiseFloorRms => _noiseFloorRms;
  int get sentPcmBytes => _sentPcmBytes;
  int get suppressedPcmBytes => _suppressedPcmBytes;
  int get sentFrames => _sentFrames;
  int get suppressedFrames => _suppressedFrames;
  int get speechOnsets => _speechOnsets;
  int get endedUtterances => _endedUtterances;
  int get rejectedNoiseFrames => _rejectedNoiseFrames;

  int get _effectivePreRollFrames {
    if (!_profile.adaptivePreRoll || _profile.preRollFrames <= 1) {
      return _profile.preRollFrames;
    }
    return _noiseFloorRms > 0.014
        ? _profile.preRollFrames - 1
        : _profile.preRollFrames;
  }

  void setProfile(WebSocketAudioProfile next) {
    _profile = next;
    while (_preRoll.length > _profile.preRollFrames) {
      _preRoll.removeFirst();
    }
  }

  /// Evaluates [chunk] using its normalized [rms] (0..1, or computed if null).
  VadGateDecision processChunk(
    Uint8List chunk, {
    double? rms,
    bool modelSpeaking = false,
    DateTime? now,
  }) {
    if (chunk.isEmpty) {
      return const VadGateDecision(
        chunksToSend: <Uint8List>[],
        suppressedPcmBytes: 0,
        isSpeechActive: false,
      );
    }

    if (!_profile.silenceGateEnabled) {
      _inSpeech = true;
      _sentFrames++;
      _sentPcmBytes += chunk.length;
      return VadGateDecision(
        chunksToSend: <Uint8List>[chunk],
        suppressedPcmBytes: 0,
        isSpeechActive: true,
      );
    }

    final ts = now ?? _clock();
    final stats = rms == null ? computePcmStats(chunk) : null;
    final energy = rms ?? stats!.rms;

    // Dynamic threshold respects both static floor and noisy ambient floor,
    // capped so loud background chatter cannot lock out the user permanently.
    final adaptiveBase = math.max(
      _profile.speechThresholdRms,
      (_noiseFloorRms * 2.6).clamp(0.0, 0.065),
    );
    final effectiveThreshold = modelSpeaking
        ? adaptiveBase * _profile.bargeInThresholdMultiplier
        : adaptiveBase;

    var voiceDetected = energy >= effectiveThreshold;
    if (voiceDetected &&
        _profile.enableZeroCrossingFilter &&
        stats != null &&
        !_inSpeech) {
      final isLowFreqHum =
          stats.zeroCrossingRate < 0.015 && energy < effectiveThreshold * 1.45;
      final isIsolatedKnock =
          stats.crestFactor > 9.0 &&
          stats.zeroCrossingRate < 0.025 &&
          energy < effectiveThreshold * 1.5;
      if (isLowFreqHum || isIsolatedKnock) {
        voiceDetected = false;
        _rejectedNoiseFrames++;
      }
    }

    if (voiceDetected) {
      final wasSilent = !_inSpeech;
      _inSpeech = true;
      _hangoverUntil = ts.add(_profile.hangoverDuration);
      _utteranceVoiceFrames++;

      if (wasSilent) {
        _speechOnsets++;
        final batch = <Uint8List>[..._preRoll, chunk];
        _preRoll.clear();
        for (final frame in batch) {
          _sentFrames++;
          _sentPcmBytes += frame.length;
        }
        return VadGateDecision(
          chunksToSend: batch,
          suppressedPcmBytes: 0,
          isSpeechActive: true,
          isOnset: true,
        );
      }

      _sentFrames++;
      _sentPcmBytes += chunk.length;
      return VadGateDecision(
        chunksToSend: <Uint8List>[chunk],
        suppressedPcmBytes: 0,
        isSpeechActive: true,
      );
    }

    // Update ambient noise floor slowly during non-speech frames.
    // Falls faster than it rises so sudden claps do not raise the floor.
    if (energy < _noiseFloorRms) {
      _noiseFloorRms = _noiseFloorRms * 0.88 + energy * 0.12;
    } else if (!modelSpeaking && energy < adaptiveBase * 1.1) {
      _noiseFloorRms = _noiseFloorRms * 0.985 + energy * 0.015;
    }

    // Maintain transmission during hangover tail so server VAD closes turns
    // naturally without chopping sentence-ending consonants.
    final until = _hangoverUntil;
    if (_inSpeech && until != null && ts.isBefore(until)) {
      _sentFrames++;
      _sentPcmBytes += chunk.length;
      return VadGateDecision(
        chunksToSend: <Uint8List>[chunk],
        suppressedPcmBytes: 0,
        isSpeechActive: true,
      );
    }

    // Sustained silence: emit single-shot endedUtterance on speech -> silence
    // transition when real speech occurred, keep pre-roll warm, suppress uplink.
    final wasSpeech = _inSpeech;
    final endedUtterance = wasSpeech && _utteranceVoiceFrames >= 2;
    if (endedUtterance) {
      _endedUtterances++;
    }
    _inSpeech = false;
    _hangoverUntil = null;
    _utteranceVoiceFrames = 0;
    final maxPreRoll = _effectivePreRollFrames;
    if (maxPreRoll > 0) {
      while (_preRoll.length >= maxPreRoll) {
        _preRoll.removeFirst();
      }
      _preRoll.addLast(chunk);
    } else {
      _preRoll.clear();
    }
    _suppressedFrames++;
    _suppressedPcmBytes += chunk.length;
    return VadGateDecision(
      chunksToSend: const <Uint8List>[],
      suppressedPcmBytes: chunk.length,
      isSpeechActive: false,
      endedUtterance: endedUtterance,
    );
  }

  /// Drops buffered pre-roll and resets active hangover (e.g. on barge-in or
  /// session stop).
  void reset() {
    _preRoll.clear();
    _hangoverUntil = null;
    _inSpeech = false;
    _noiseFloorRms = 0.004;
    _sentPcmBytes = 0;
    _suppressedPcmBytes = 0;
    _sentFrames = 0;
    _suppressedFrames = 0;
    _speechOnsets = 0;
    _utteranceVoiceFrames = 0;
    _endedUtterances = 0;
    _rejectedNoiseFrames = 0;
  }

  /// Clears only the transient speech/pre-roll state while keeping counters.
  void clearBuffer() {
    _preRoll.clear();
    _hangoverUntil = null;
    _inSpeech = false;
    _utteranceVoiceFrames = 0;
  }
}

/// Optional micro-batcher that coalesces `coalesceFrames` consecutive PCM
/// chunks before Base64+JSON WebSocket transmission to reduce JSON envelope,
/// WebSocket framing, and TLS/TCP/IP header overhead on constrained networks.
///
/// With `coalesceFrames == 1` (default balanced/highQuality), returns chunks
/// immediately with zero copy and zero added latency.
class PcmChunkCoalescer {
  PcmChunkCoalescer({int coalesceFrames = 1})
    : _coalesceFrames = math.max(1, coalesceFrames);

  int _coalesceFrames;
  final List<Uint8List> _pending = [];
  int _pendingBytes = 0;

  int get coalesceFrames => _coalesceFrames;
  int get pendingBytes => _pendingBytes;

  void setCoalesceFrames(int frames) {
    _coalesceFrames = math.max(1, frames);
  }

  /// Adds [chunk]. Returns a coalesced buffer when ready, otherwise `null`.
  Uint8List? add(Uint8List chunk) {
    if (chunk.isEmpty) return null;
    if (_coalesceFrames <= 1) {
      if (_pending.isEmpty) return chunk;
      _pending.add(chunk);
      _pendingBytes += chunk.length;
      return flush();
    }

    _pending.add(chunk);
    _pendingBytes += chunk.length;
    if (_pending.length >= _coalesceFrames) {
      return flush();
    }
    return null;
  }

  /// Drains any buffered audio immediately (called on silence transition,
  /// barge-in, or session stop so no trailing syllable is ever lost).
  Uint8List? flush() {
    if (_pending.isEmpty) return null;
    if (_pending.length == 1) {
      final single = _pending.removeLast();
      _pendingBytes = 0;
      return single;
    }
    final merged = Uint8List(_pendingBytes);
    var offset = 0;
    for (final part in _pending) {
      merged.setRange(offset, offset + part.length, part);
      offset += part.length;
    }
    _pending.clear();
    _pendingBytes = 0;
    return merged;
  }

  void clear() {
    _pending.clear();
    _pendingBytes = 0;
  }
}
