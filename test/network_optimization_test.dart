import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:jumia/services/audio_echo_guard.dart';
import 'package:jumia/services/bandwidth_meter.dart';
import 'package:jumia/services/network_profile.dart';
import 'package:jumia/services/user_settings.dart';
import 'package:jumia/services/webrtc/sdp_opus_optimizer.dart';
import 'package:jumia/services/ws_audio_optimizer.dart';

import 'fakes/in_memory_secure_store.dart';

Uint8List _pcmChunk(int sampleValue, int sampleCount) {
  final bytes = Uint8List(sampleCount * 2);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < sampleCount; i++) {
    data.setInt16(i * 2, sampleValue, Endian.little);
  }
  return bytes;
}

const _sampleOfferSdp =
    'v=0\r\n'
    'o=- 12345 2 IN IP4 127.0.0.1\r\n'
    's=-\r\n'
    't=0 0\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 0 111 8 126\r\n'
    'a=rtpmap:0 PCMU/8000\r\n'
    'a=rtpmap:111 opus/48000/2\r\n'
    'a=fmtp:111 minptime=10;useinbandfec=1\r\n'
    'a=rtpmap:8 PCMA/8000\r\n'
    'a=rtpmap:126 telephone-event/8000\r\n'
    'm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\n'
    'a=sctp-port:5000\r\n';

const _noOpusOfferSdp =
    'v=0\r\n'
    'o=- 12345 2 IN IP4 127.0.0.1\r\n'
    's=-\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 0 8\r\n'
    'a=rtpmap:0 PCMU/8000\r\n'
    'a=rtpmap:8 PCMA/8000\r\n';

void main() {
  group('optimizeAudioSdp (RFC 7587)', () {
    test('prioritizes Opus, disables DTX and sets FEC/mono/VBR/bitrate without dropping fallbacks', () {
      final result = optimizeAudioSdp(
        _sampleOfferSdp,
        OpusTuningConfig.balanced,
      );

      expect(result.opusFound, isTrue);
      expect(result.opusPayloadType, '111');
      expect(result.sdp, contains('m=audio 9 UDP/TLS/RTP/SAVPF 111 0 8 126'));
      expect(result.sdp, contains('usedtx=0'));
      expect(result.sdp, contains('useinbandfec=1'));
      expect(result.sdp, contains('stereo=0'));
      expect(result.sdp, contains('sprop-stereo=0'));
      expect(result.sdp, contains('cbr=0'));
      expect(result.sdp, contains('maxaveragebitrate=24000'));
      expect(result.sdp, contains('maxplaybackrate=24000'));
      // Fallback codecs remain available.
      expect(result.sdp, contains('a=rtpmap:0 PCMU/8000'));
      expect(result.sdp, contains('a=rtpmap:8 PCMA/8000'));
      // Non-audio section untouched.
      expect(
        result.sdp,
        contains('m=application 9 UDP/DTLS/SCTP webrtc-datachannel'),
      );
      // CRLF preserved.
      expect(result.sdp, contains('\r\n'));
    });

    test('sets ptime=40 on dataSaver profile to halve packet header overhead', () {
      final result = optimizeAudioSdp(
        _sampleOfferSdp,
        OpusTuningConfig.dataSaver,
      );

      expect(result.opusFound, isTrue);
      expect(result.sdp, contains('maxaveragebitrate=16000'));
      expect(result.sdp, contains('maxplaybackrate=16000'));
      expect(result.sdp, contains('a=ptime:40'));
      expect(result.sdp, contains('a=maxptime:60'));

      final parsed = extractPreferredAudioCodec(result.sdp);
      expect(parsed, isNotNull);
      expect(parsed!.isOpus, isTrue);
      expect(parsed.hasDtxEnabled, isTrue);
      expect(parsed.ptimeMs, 40);
    });

    test('never forces Opus when offer does not contain it', () {
      final result = optimizeAudioSdp(
        _noOpusOfferSdp,
        OpusTuningConfig.dataSaver,
      );

      expect(result.opusFound, isFalse);
      expect(result.sdp, _noOpusOfferSdp);
    });
  });

  group('AdaptiveBitrateController', () {
    test('steps down on sustained loss and recovers gradually after stability', () {
      var now = DateTime.utc(2026, 12, 24, 9, 0, 0);
      final abr = AdaptiveBitrateController(
        profile: NetworkDataProfile.balanced,
        upgradeStabilityWindow: const Duration(seconds: 10),
        clock: () => now,
      );

      // Baseline sample.
      var d = abr.evaluate(
        packetsLost: 0,
        packetsReceived: 50,
        jitterMs: 8,
        roundTripTimeMs: 40,
      );
      expect(d.tier, AdaptiveQualityTier.excellent);
      expect(d.targetBitrateBps, 24000);
      expect(d.changed, isFalse);

      // Moderate loss (1st blip = 2%): no immediate flapping.
      now = now.add(const Duration(seconds: 1));
      d = abr.evaluate(
        packetsLost: 1,
        packetsReceived: 99,
        jitterMs: 15,
        roundTripTimeMs: 80,
      );
      expect(d.tier, AdaptiveQualityTier.excellent);

      // Moderate loss (2nd consecutive = 2%): drops to medium (18 kbps).
      now = now.add(const Duration(seconds: 1));
      d = abr.evaluate(
        packetsLost: 2,
        packetsReceived: 148,
        jitterMs: 18,
        roundTripTimeMs: 90,
      );
      expect(d.tier, AdaptiveQualityTier.medium);
      expect(d.targetBitrateBps, 18000);
      expect(d.changed, isTrue);

      // Severe loss spike (>= 8%): drops immediately to constrained floor (14 kbps).
      now = now.add(const Duration(seconds: 1));
      d = abr.evaluate(
        packetsLost: 14,
        packetsReceived: 196,
        jitterMs: 90,
        roundTripTimeMs: 450,
      );
      expect(d.tier, AdaptiveQualityTier.constrained);
      expect(d.targetBitrateBps, 14000);
      expect(d.changed, isTrue);

      // Clean window begins: stays constrained until 10 s elapsed.
      now = now.add(const Duration(seconds: 1));
      d = abr.evaluate(
        packetsLost: 14,
        packetsReceived: 246,
        jitterMs: 10,
        roundTripTimeMs: 40,
      );
      expect(d.tier, AdaptiveQualityTier.constrained);

      now = now.add(const Duration(seconds: 10));
      d = abr.evaluate(
        packetsLost: 14,
        packetsReceived: 746,
        jitterMs: 8,
        roundTripTimeMs: 35,
      );
      expect(d.tier, AdaptiveQualityTier.medium);
      expect(d.changed, isTrue);

      now = now.add(const Duration(seconds: 10));
      d = abr.evaluate(
        packetsLost: 14,
        packetsReceived: 1246,
        jitterMs: 8,
        roundTripTimeMs: 35,
      );
      expect(d.tier, AdaptiveQualityTier.excellent);
      expect(d.targetBitrateBps, 24000);
      expect(d.changed, isTrue);
    });
  });

  group('LocalVadSilenceGate & PcmChunkCoalescer', () {
    test('suppresses silence, flushes pre-roll on onset, and holds hangover', () {
      var now = DateTime.utc(2026, 12, 24, 9, 0, 0);
      final gate = LocalVadSilenceGate(
        profile: WebSocketAudioProfile.balanced,
        clock: () => now,
      );
      final silent = _pcmChunk(0, 1600); // 100 ms @ 16 kHz = 3200 bytes
      final speech = _pcmChunk(6000, 1600);

      // 4 silent chunks: all suppressed, pre-roll ring holds last 3.
      for (var i = 0; i < 4; i++) {
        final d = gate.processChunk(silent, now: now);
        expect(d.chunksToSend, isEmpty);
        expect(d.suppressedPcmBytes, 3200);
        expect(d.isSpeechActive, isFalse);
        now = now.add(const Duration(milliseconds: 100));
      }

      // Speech onset: emits 3 pre-roll frames + current frame (4 total).
      final onset = gate.processChunk(speech, now: now);
      expect(onset.chunksToSend.length, 4);
      expect(onset.isSpeechActive, isTrue);
      expect(gate.speechOnsets, 1);

      // Pause for 500 ms (within 900 ms hangover): frames keep flowing.
      now = now.add(const Duration(milliseconds: 500));
      final tail = gate.processChunk(silent, now: now);
      expect(tail.chunksToSend.length, 1);
      expect(tail.suppressedPcmBytes, 0);
      expect(tail.isSpeechActive, isTrue);

      // Beyond 900 ms hangover: returns to silence suppression.
      now = now.add(const Duration(milliseconds: 500));
      final afterHangover = gate.processChunk(silent, now: now);
      expect(afterHangover.chunksToSend, isEmpty);
      expect(afterHangover.suppressedPcmBytes, 3200);
      expect(afterHangover.isSpeechActive, isFalse);
    });

    test('coalescer passes through at 1 and batches cleanly at 2', () {
      final pass = PcmChunkCoalescer(coalesceFrames: 1);
      final a = _pcmChunk(100, 1600);
      final b = _pcmChunk(200, 1600);
      expect(pass.add(a), same(a));

      final batch = PcmChunkCoalescer(coalesceFrames: 2);
      expect(batch.add(a), isNull);
      final combined = batch.add(b);
      expect(combined, isNotNull);
      expect(combined!.length, a.length + b.length);

      expect(batch.add(a), isNull);
      final flushed = batch.flush();
      expect(flushed, same(a));
      expect(batch.flush(), isNull);
    });
  });

  group('BandwidthMeter breakdown & AudioEchoGuard zero-drop helper', () {
    test('tracks audio vs control bytes and silence savings ratio', () {
      final meter = BandwidthMeter(isEstimated: true);
      meter.recordSent(4465); // 100 ms WS audio chunk sent
      meter.recordControlSent(200);
      meter.recordControlReceived(350);
      meter.recordSavedSilence(3200); // 100 ms silence avoided

      final snap = meter.current;
      expect(snap.audioBytesSent, 4465);
      expect(snap.controlBytesSent, 200);
      expect(snap.controlBytesReceived, 350);
      expect(snap.totalControlBytes, 550);
      expect(snap.savedSilenceBytes, 3200);
      expect(snap.savedSilenceWireBytes, greaterThan(4000));
      expect(snap.uplinkSavingsPercent, greaterThan(45));
      expect(BandwidthMeter.formatPerMinute(500000), '500.0 KB/min');
      expect(BandwidthMeter.formatPerMinute(2000000), '2.00 MB/min');
    });

    test('shouldSuppressOutgoing matches echo guard gating state', () {
      final guard = AudioEchoGuard();
      expect(
        guard.shouldSuppressOutgoing(enabled: true, modelSpeaking: false),
        isFalse,
      );
      expect(
        guard.shouldSuppressOutgoing(enabled: false, modelSpeaking: true),
        isFalse,
      );
      expect(
        guard.shouldSuppressOutgoing(enabled: true, modelSpeaking: true),
        isTrue,
      );
      guard.reset();
      expect(guard.isGated, isFalse);
    });
  });

  group('UserSettings dataProfile persistence', () {
    test('defaults to balanced and persists changes', () async {
      final store = InMemorySecureStore();
      final settings = UserSettings(secureStore: store);
      await settings.load();
      expect(settings.dataProfile, NetworkDataProfile.balanced);

      await settings.setDataProfile(NetworkDataProfile.dataSaver);
      final reloaded = UserSettings(secureStore: store);
      await reloaded.load();
      expect(reloaded.dataProfile, NetworkDataProfile.dataSaver);
    });
  });
}
