import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/network_profile.dart';
import 'package:jumia/services/ws_audio_optimizer.dart';
import 'package:jumia/services/ws_transport_connector.dart';

Uint8List _sinePcm(int samples, {required double freqHz, required double amp}) {
  final data = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    final s = (math.sin(2 * math.pi * freqHz * i / 16000) * amp * 32767)
        .round()
        .clamp(-32768, 32767);
    data.setInt16(i * 2, s, Endian.little);
  }
  return data.buffer.asUint8List();
}

Uint8List _impulsePcm(int samples, {required int peak}) {
  final data = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    final v = i == 200 || i == 201 ? peak : 600;
    data.setInt16(i * 2, v.clamp(-32768, 32767), Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  group('computePcmStats', () {
    test('distinguishes low-frequency hum from speech-range oscillation', () {
      final hum = _sinePcm(1600, freqHz: 60, amp: 0.04); // ZCR ~ 0.0075
      final voice = _sinePcm(1600, freqHz: 600, amp: 0.05); // ZCR ~ 0.075

      final humStats = computePcmStats(hum);
      final voiceStats = computePcmStats(voice);

      expect(humStats.rms, greaterThan(0.02));
      expect(humStats.zeroCrossingRate, lessThan(0.015));
      expect(voiceStats.zeroCrossingRate, greaterThan(0.05));
    });

    test('computes high crest factor on isolated knock impulse', () {
      final knock = _impulsePcm(1600, peak: 26000);
      final stats = computePcmStats(knock);
      expect(stats.crestFactor, greaterThan(9.0));
      expect(stats.zeroCrossingRate, lessThan(0.02));
    });
  });

  group('LocalVadSilenceGate ZCR filter & Extreme Economy', () {
    test('rejects low-frequency hum while passing speech immediately', () {
      final gate = LocalVadSilenceGate(
        profile: WebSocketAudioProfile.extremeEconomy,
        clock: () => DateTime.utc(2026, 12, 24, 10, 0, 0),
      );
      final hum = _sinePcm(1600, freqHz: 60, amp: 0.036); // rms ~0.025, zcr ~0.007
      final speech = _sinePcm(1600, freqHz: 600, amp: 0.07); // rms ~0.049

      final dHum = gate.processChunk(hum);
      expect(dHum.isSpeechActive, isFalse);
      expect(dHum.suppressedPcmBytes, hum.length);
      expect(gate.rejectedNoiseFrames, 1);

      final dSpeech = gate.processChunk(speech);
      expect(dSpeech.isSpeechActive, isTrue);
      expect(dSpeech.isOnset, isTrue);
      expect(dSpeech.chunksToSend, isNotEmpty);
    });

    test('extremeEconomy enforces documented speech floor and DTX', () {
      final opus = NetworkDataProfile.extremeEconomy.opusConfig;
      final ws = NetworkDataProfile.extremeEconomy.webSocketConfig;

      expect(opus.maxAverageBitrateBps, 12000);
      expect(opus.minBitrateBps, 12000);
      expect(opus.ptimeMs, 60);
      expect(opus.useDtx, isTrue);
      expect(opus.stereo, isFalse);

      expect(ws.enableZeroCrossingFilter, isTrue);
      expect(ws.hangoverDuration, const Duration(milliseconds: 550));
      expect(ws.compressionPolicy, WsCompressionPolicy.off);
    });
  });

  group('buildWsTransportConnector', () {
    test('reports explicit off policy and negotiated extensions on loopback', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? serverReceivedExt;
      server.listen((req) async {
        serverReceivedExt = req.headers.value('sec-websocket-extensions');
        final ws = await WebSocketTransformer.upgrade(
          req,
          compression: CompressionOptions.compressionOff,
        );
        await ws.close();
      });
      addTearDown(server.close);

      String? capturedReq;
      String? capturedAcc;
      final connector = buildWsTransportConnector(
        policyProvider: () => WsCompressionPolicy.off,
        onNegotiated: ({required requested, required accepted}) {
          capturedReq = requested;
          capturedAcc = accepted;
        },
      );

      final channel = await connector(
        Uri.parse('ws://127.0.0.1:${server.port}/ws'),
        const {},
      );
      await channel.sink.close();

      expect(serverReceivedExt, isNull);
      expect(capturedReq, '');
      expect(capturedAcc, '');
    });
  });
}
