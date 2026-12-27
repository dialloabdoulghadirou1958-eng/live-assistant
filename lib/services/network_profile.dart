import 'package:flutter/foundation.dart';

import 'ws_transport_connector.dart';

/// User-selectable network data efficiency profile shared across WebRTC
/// (Opus SDP + adaptive bitrate ceiling) and WebSocket (local VAD silence
/// gating + optional PCM frame coalescing + explicit compression policy).
enum NetworkDataProfile {
  /// Lowest data usage for constrained mobile networks (2G/3G, capped plans).
  dataSaver,

  /// Ultra-aggressive data saving with documented tradeoffs (stricter VAD,
  /// ZCR hum rejection, shorter hangover, 60 ms Opus ptime on WebRTC).
  extremeEconomy,

  /// Default recommended balance: natural voice quality, low latency, and
  /// strong silence/overhead savings.
  balanced,

  /// Maximum vocal fidelity for Wi-Fi or unlimited plans (still uses DTX
  /// and mono speech optimization so silence is never wasted).
  highQuality,
}

/// Live adaptive quality tier chosen dynamically from WebRTC `getStats()`
/// metrics (packet loss, RTT, jitter) with hysteresis to avoid flapping.
enum AdaptiveQualityTier { excellent, medium, constrained }

extension NetworkDataProfileX on NetworkDataProfile {
  String get label => switch (this) {
    NetworkDataProfile.dataSaver => 'Économie',
    NetworkDataProfile.extremeEconomy => 'Extrême',
    NetworkDataProfile.balanced => 'Équilibré',
    NetworkDataProfile.highQuality => 'Qualité',
  };

  String get description => switch (this) {
    NetworkDataProfile.dataSaver =>
      'Débit minimal (Opus 16 kbps, paquets 40 ms, VAD strict + filtre ZCR) '
          'pour réseaux mobiles limités.',
    NetworkDataProfile.extremeEconomy =>
      'Économie maximale (Opus 12 kbps 60 ms, VAD très strict, hangover '
          '550 ms). Compromis : légers risques de coupure en voix très basse.',
    NetworkDataProfile.balanced =>
      'Recommandé : voix naturelle, latence faible, DTX et filtrage du silence '
          '(Opus 24 kbps).',
    NetworkDataProfile.highQuality =>
      'Fidélité maximale en Wi-Fi tout en conservant le DTX sur les silences '
          '(Opus 36 kbps).',
  };

  OpusTuningConfig get opusConfig => switch (this) {
    NetworkDataProfile.dataSaver => OpusTuningConfig.dataSaver,
    NetworkDataProfile.extremeEconomy => OpusTuningConfig.extremeEconomy,
    NetworkDataProfile.balanced => OpusTuningConfig.balanced,
    NetworkDataProfile.highQuality => OpusTuningConfig.highQuality,
  };

  WebSocketAudioProfile get webSocketConfig => switch (this) {
    NetworkDataProfile.dataSaver => WebSocketAudioProfile.dataSaver,
    NetworkDataProfile.extremeEconomy => WebSocketAudioProfile.extremeEconomy,
    NetworkDataProfile.balanced => WebSocketAudioProfile.balanced,
    NetworkDataProfile.highQuality => WebSocketAudioProfile.highQuality,
  };
}

extension AdaptiveQualityTierX on AdaptiveQualityTier {
  String get label => switch (this) {
    AdaptiveQualityTier.excellent => 'Excellent',
    AdaptiveQualityTier.medium => 'Moyen',
    AdaptiveQualityTier.constrained => 'Faible',
  };
}

/// RFC 7587 Opus parameters negotiated once during SDP offer creation and
/// paired with runtime `RTCRtpSender.setParameters(maxBitrate)` adaptation.
@immutable
class OpusTuningConfig {
  const OpusTuningConfig({
    required this.maxAverageBitrateBps,
    required this.minBitrateBps,
    required this.mediumBitrateBps,
    required this.maxPlaybackRateHz,
    this.useDtx = true,
    this.useInbandFec = true,
    this.stereo = false,
    this.cbr = false,
    this.minPtimeMs = 10,
    this.ptimeMs,
    this.maxPtimeMs = 60,
  });

  /// Target ceiling in bits per second (`maxaveragebitrate` in SDP `fmtp` and
  /// initial `RTCRtpEncoding.maxBitrate`).
  final int maxAverageBitrateBps;

  /// Floor bitrate applied under severe packet loss / high RTT.
  /// Never drops below intelligible mono speech (12 kbps).
  final int minBitrateBps;

  /// Intermediate bitrate applied under moderate mobile jitter or loss.
  final int mediumBitrateBps;

  /// Decoder playback bandwidth hint (16 kHz wideband, 24 kHz superwideband,
  /// 48 kHz fullband). Does not alter microphone hardware capture rate.
  final int maxPlaybackRateHz;

  /// Discontinuous Transmission (RFC 7587 §6.1): drastically reduces bitrate
  /// during pauses and conversational silence.
  final bool useDtx;

  /// In-band Forward Error Correction: protects speech intelligibility on
  /// lossy mobile links without full packet retransmissions.
  final bool useInbandFec;

  /// Mono speech uses half the bits of stereo with identical clarity for voice.
  final bool stereo;

  /// Variable Bitrate (`cbr=0`) gives higher speech quality per byte than CBR
  /// per RFC 7587 §3.1.2.
  final bool cbr;

  /// Minimum packet duration accepted by the decoder.
  final int minPtimeMs;

  /// Optional preferred packet duration in ms (`null` keeps WebRTC default
  /// 20 ms). Setting `40` halves RTP/UDP/IPv4/SRTP packet header overhead on
  /// constrained mobile networks (+20 ms packetization delay).
  final int? ptimeMs;

  /// Upper packet duration cap.
  final int maxPtimeMs;

  /// Constrained mobile / 2G–3G / capped plan: wideband speech at 16 kbps,
  /// 40 ms ptime to cut UDP/IP/SRTP header overhead in half, DTX + FEC enabled.
  static const dataSaver = OpusTuningConfig(
    maxAverageBitrateBps: 16000,
    mediumBitrateBps: 14000,
    minBitrateBps: 12000,
    maxPlaybackRateHz: 16000,
    useDtx: true,
    useInbandFec: true,
    stereo: false,
    cbr: false,
    ptimeMs: 40,
  );

  /// Ultra-aggressive mobile profile: minimum intelligible mono speech ceiling
  /// (`12 kbps`), `60 ms` ptime cuts RTP/SRTP/UDP/IPv4 headers by 66.7 % vs
  /// `20 ms`, DTX + in-band FEC active.
  static const extremeEconomy = OpusTuningConfig(
    maxAverageBitrateBps: 12000,
    mediumBitrateBps: 12000,
    minBitrateBps: 12000,
    maxPlaybackRateHz: 16000,
    useDtx: true,
    useInbandFec: true,
    stereo: false,
    cbr: false,
    ptimeMs: 60,
    maxPtimeMs: 60,
  );

  /// Balanced default: superwideband speech at 24 kbps, 20 ms low-latency
  /// framing, FEC enabled, DTX disabled to prevent voice-agent onset clipping.
  static const balanced = OpusTuningConfig(
    maxAverageBitrateBps: 24000,
    mediumBitrateBps: 18000,
    minBitrateBps: 14000,
    maxPlaybackRateHz: 24000,
    useDtx: false,
    useInbandFec: true,
    stereo: false,
    cbr: false,
  );

  /// High quality for Wi-Fi: fullband speech ceiling at 36 kbps, 20 ms
  /// framing, FEC enabled, DTX disabled for seamless turn transitions.
  static const highQuality = OpusTuningConfig(
    maxAverageBitrateBps: 36000,
    mediumBitrateBps: 28000,
    minBitrateBps: 20000,
    maxPlaybackRateHz: 48000,
    useDtx: false,
    useInbandFec: true,
    stereo: false,
    cbr: false,
  );

  int bitrateForTier(AdaptiveQualityTier tier) => switch (tier) {
    AdaptiveQualityTier.excellent => maxAverageBitrateBps,
    AdaptiveQualityTier.medium => mediumBitrateBps,
    AdaptiveQualityTier.constrained => minBitrateBps,
  };
}

/// WebSocket PCM audio optimization settings compatible with Gemini Live
/// `BidiGenerateContent` (16 kHz / 16-bit / mono PCM input, server VAD active).
@immutable
class WebSocketAudioProfile {
  const WebSocketAudioProfile({
    required this.silenceGateEnabled,
    required this.speechThresholdRms,
    required this.hangoverDuration,
    required this.preRollFrames,
    required this.coalesceFrames,
    required this.bargeInThresholdMultiplier,
    this.enableZeroCrossingFilter = false,
    this.adaptivePreRoll = true,
    this.compressionPolicy = WsCompressionPolicy.off,
  });

  /// Suppresses continuous transmission of pure silence frames after
  /// [hangoverDuration] while preserving server-side VAD turn boundaries
  /// and full-duplex barge-in.
  final bool silenceGateEnabled;

  /// Minimum normalized RMS (0..1) above adaptive noise floor to trigger speech.
  final double speechThresholdRms;

  /// Trailing audio kept after speech drops below threshold so mid-sentence
  /// pauses and server-side `silenceDurationMs` always close turns naturally.
  final Duration hangoverDuration;

  /// Number of recent mic frames kept in a ring buffer and flushed when speech
  /// resumes so initial plosives/syllables ("P", "T", "K") are never clipped.
  final int preRollFrames;

  /// Number of 100 ms mic chunks batched before Base64+JSON framing (`1` =
  /// 100 ms low latency, `2` = 200 ms reduced framing overhead for mobile).
  final int coalesceFrames;

  /// Threshold multiplier while assistant audio is playing with hardware AEC
  /// (prevents mild residual echo from waking the gate while keeping real
  /// user interruptions responsive).
  final double bargeInThresholdMultiplier;

  /// Rejects steady low-frequency hum/rumble and sparse desk-knock pops using
  /// single-pass zero-crossing rate and crest factor.
  final bool enableZeroCrossingFilter;

  /// Trims one pre-roll frame automatically in noisy rooms so sustained
  /// background chatter is not needlessly flushed before speech onset.
  final bool adaptivePreRoll;

  /// Explicit RFC 7692 (`permessage-deflate`) negotiation policy. Defaults to
  /// [WsCompressionPolicy.off] because live probes confirmed Google's
  /// `BidiGenerateContent` frontend does not negotiate it.
  final WsCompressionPolicy compressionPolicy;

  /// Constrained mobile: stricter noise gate + ZCR hum filter, 200 ms
  /// steady-state framing halves JSON/WS/TLS/TCP/IP headers (bypassed on onset).
  static const dataSaver = WebSocketAudioProfile(
    silenceGateEnabled: true,
    speechThresholdRms: 0.018,
    hangoverDuration: Duration(milliseconds: 700),
    preRollFrames: 2,
    coalesceFrames: 2,
    bargeInThresholdMultiplier: 1.5,
    enableZeroCrossingFilter: true,
    adaptivePreRoll: true,
    compressionPolicy: WsCompressionPolicy.off,
  );

  /// Extreme economy: tightest safe VAD + ZCR filter + shorter hangover +
  /// 200 ms steady-state framing (onset & barge-in still flush immediately).
  /// Tradeoff: very soft whispered syllables may trigger slightly later.
  static const extremeEconomy = WebSocketAudioProfile(
    silenceGateEnabled: true,
    speechThresholdRms: 0.022,
    hangoverDuration: Duration(milliseconds: 550),
    preRollFrames: 2,
    coalesceFrames: 2,
    bargeInThresholdMultiplier: 1.65,
    enableZeroCrossingFilter: true,
    adaptivePreRoll: true,
    compressionPolicy: WsCompressionPolicy.off,
  );

  /// Recommended default: balanced gate with 300 ms pre-roll, 900 ms hangover,
  /// and 100 ms low-latency framing.
  static const balanced = WebSocketAudioProfile(
    silenceGateEnabled: true,
    speechThresholdRms: 0.012,
    hangoverDuration: Duration(milliseconds: 900),
    preRollFrames: 3,
    coalesceFrames: 1,
    bargeInThresholdMultiplier: 1.35,
    enableZeroCrossingFilter: false,
    adaptivePreRoll: true,
    compressionPolicy: WsCompressionPolicy.off,
  );

  /// Wi-Fi / maximum naturalness: let Gemini's server-side VAD own turn
  /// boundaries with zero client-side silence gating or mid-sentence cuts.
  static const highQuality = WebSocketAudioProfile(
    silenceGateEnabled: false,
    speechThresholdRms: 0.008,
    hangoverDuration: Duration(milliseconds: 1100),
    preRollFrames: 3,
    coalesceFrames: 1,
    bargeInThresholdMultiplier: 1.25,
    enableZeroCrossingFilter: false,
    adaptivePreRoll: false,
    compressionPolicy: WsCompressionPolicy.off,
  );
}

/// Snapshot emitted by [AdaptiveBitrateController] whenever network quality
/// requires adjusting the audio sender bitrate.
@immutable
class BitrateDecision {
  const BitrateDecision({
    required this.tier,
    required this.targetBitrateBps,
    required this.changed,
    required this.lossRate,
  });

  final AdaptiveQualityTier tier;
  final int targetBitrateBps;
  final bool changed;
  final double lossRate;
}

/// Hysteresis-based adaptive bitrate controller driven by WebRTC `getStats()`.
///
/// Design:
/// - Steps **down quickly** when packet loss, RTT, or jitter degrade so calls
///   stay clear and avoid congestion collapse on mobile links.
/// - Steps **up cautiously** after sustained clean samples so bitrate never
///   oscillates on bursty 3G/4G networks.
/// - Operates strictly through `RTCRtpSender.setParameters(maxBitrate)` —
///   never mutates SDP after establishment.
class AdaptiveBitrateController {
  AdaptiveBitrateController({
    this._profile = NetworkDataProfile.balanced,
    this.upgradeStabilityWindow = const Duration(seconds: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration upgradeStabilityWindow;
  final DateTime Function() _clock;

  NetworkDataProfile _profile;
  AdaptiveQualityTier _tier = AdaptiveQualityTier.excellent;
  int? _prevPacketsLost;
  int? _prevPacketsReceived;
  DateTime? _healthySince;
  int _consecutiveBadSamples = 0;

  NetworkDataProfile get profile => _profile;
  AdaptiveQualityTier get currentTier => _tier;
  int get currentBitrateBps => _profile.opusConfig.bitrateForTier(_tier);

  void setProfile(NetworkDataProfile next) {
    _profile = next;
  }

  void reset() {
    _tier = AdaptiveQualityTier.excellent;
    _prevPacketsLost = null;
    _prevPacketsReceived = null;
    _healthySince = null;
    _consecutiveBadSamples = 0;
  }

  /// Evaluates the latest WebRTC stats sample and returns whether
  /// `setParameters(maxBitrate)` should be invoked.
  BitrateDecision evaluate({
    required int? packetsLost,
    required int? packetsReceived,
    required double? jitterMs,
    required double? roundTripTimeMs,
    DateTime? now,
  }) {
    final ts = now ?? _clock();
    final lossRate = _computeLossRate(
      packetsLost: packetsLost,
      packetsReceived: packetsReceived,
    );
    final jitter = jitterMs ?? 0;
    final rtt = roundTripTimeMs ?? 0;

    final isConstrained = lossRate >= 0.04 || rtt >= 400 || jitter >= 70;
    final isMedium =
        !isConstrained && (lossRate >= 0.015 || rtt >= 220 || jitter >= 35);

    AdaptiveQualityTier desired = _tier;

    if (isConstrained) {
      _healthySince = null;
      _consecutiveBadSamples++;
      // Step down rapidly on sustained congestion (2 consecutive samples or
      // severe loss spike >= 8%).
      if (_consecutiveBadSamples >= 2 || lossRate >= 0.08) {
        desired = AdaptiveQualityTier.constrained;
      } else if (_tier == AdaptiveQualityTier.excellent) {
        desired = AdaptiveQualityTier.medium;
      }
    } else if (isMedium) {
      _healthySince = null;
      _consecutiveBadSamples++;
      if (_tier == AdaptiveQualityTier.excellent &&
          _consecutiveBadSamples >= 2) {
        desired = AdaptiveQualityTier.medium;
      }
    } else {
      _consecutiveBadSamples = 0;
      _healthySince ??= ts;
      if (_tier != AdaptiveQualityTier.excellent &&
          ts.difference(_healthySince!) >= upgradeStabilityWindow) {
        // Recover gradually one tier at a time.
        desired = _tier == AdaptiveQualityTier.constrained
            ? AdaptiveQualityTier.medium
            : AdaptiveQualityTier.excellent;
        _healthySince = ts;
      }
    }

    final changed = desired != _tier;
    _tier = desired;
    return BitrateDecision(
      tier: _tier,
      targetBitrateBps: _profile.opusConfig.bitrateForTier(_tier),
      changed: changed,
      lossRate: lossRate,
    );
  }

  double _computeLossRate({
    required int? packetsLost,
    required int? packetsReceived,
  }) {
    if (packetsLost == null || packetsReceived == null) return 0;
    final prevLost = _prevPacketsLost;
    final prevRecv = _prevPacketsReceived;
    _prevPacketsLost = packetsLost;
    _prevPacketsReceived = packetsReceived;

    if (prevLost == null || prevRecv == null) return 0;
    final deltaLost = packetsLost - prevLost;
    final deltaRecv = packetsReceived - prevRecv;
    if (deltaLost <= 0 || deltaRecv < 0) return 0;
    final total = deltaLost + deltaRecv;
    if (total <= 0) return 0;
    return (deltaLost / total).clamp(0.0, 1.0);
  }
}
