import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/network_profile.dart';
import 'package:jumia/services/ws_audio_optimizer.dart';
import 'package:jumia/services/ws_binary_frame_codec.dart';

Uint8List _pcmChunk(int bytes, int sampleValue) {
  final data = ByteData(bytes);
  for (var i = 0; i + 1 < bytes; i += 2) {
    data.setInt16(i, sampleValue, Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  group('WsBinaryFrameCodec', () {
    test('round-trips Opus frame with compact 14-byte header and flags', () {
      final payload = Uint8List.fromList([0x48, 0x12, 0xFF, 0x09, 0xAA]);
      final frame = WsBinaryFrame(
        codec: WsBinaryAudioCodec.opusMono,
        sessionId: 0xDEADBEEF,
        sequence: 65535,
        timestampMs: 123456789,
        durationMs: 40,
        flags: WsBinaryFrameFlags.fec | WsBinaryFrameFlags.speechOnset,
        payload: payload,
      );

      final wire = WsBinaryFrameCodec.encode(frame);
      expect(wire.length, kWsBinaryHeaderBytes + payload.length);

      final decoded = WsBinaryFrameCodec.tryDecode(wire);
      expect(decoded, isNotNull);
      expect(decoded!.codec, WsBinaryAudioCodec.opusMono);
      expect(decoded.sessionId, 0xDEADBEEF);
      expect(decoded.sequence, 65535);
      expect(decoded.timestampMs, 123456789);
      expect(decoded.durationMs, 40);
      expect(decoded.hasFec, isTrue);
      expect(decoded.isSpeechOnset, isTrue);
      expect(decoded.isDtx, isFalse);
      expect(decoded.isEndOfStream, isFalse);
      expect(decoded.shouldSkipDeflate, isTrue);
      expect(decoded.payload, payload);
      // Zero-copy slice shares the backing memory starting right after header.
      expect(decoded.payload.offsetInBytes, kWsBinaryHeaderBytes);
      wire[kWsBinaryHeaderBytes] = 0x55;
      expect(decoded.payload[0], 0x55);
    });

    test('rejects truncated, invalid-version, and unknown-codec frames', () {
      expect(WsBinaryFrameCodec.tryDecode(Uint8List(8)), isNull);

      final badVersion = Uint8List(kWsBinaryHeaderBytes);
      badVersion[0] = 0x80; // version 2
      badVersion[1] = 1;
      expect(WsBinaryFrameCodec.tryDecode(badVersion), isNull);

      final badCodec = Uint8List(kWsBinaryHeaderBytes);
      badCodec[0] = 0x40; // version 1
      badCodec[1] = 99;
      expect(WsBinaryFrameCodec.tryDecode(badCodec), isNull);
    });

    test('handles empty endOfStream control frame and skipDeflate rule', () {
      final eos = WsBinaryFrame(
        codec: WsBinaryAudioCodec.pcm16kMono,
        sessionId: 42,
        sequence: 7,
        timestampMs: 900,
        durationMs: 0,
        flags: WsBinaryFrameFlags.endOfStream,
        payload: Uint8List(0),
      );
      final decoded = WsBinaryFrameCodec.tryDecode(
        WsBinaryFrameCodec.encode(eos),
      );
      expect(decoded, isNotNull);
      expect(decoded!.isEndOfStream, isTrue);
      expect(decoded.payload, isEmpty);
      expect(decoded.shouldSkipDeflate, isTrue);
    });
  });

  group('WsSequenceTracker', () {
    test('detects wraparound, gaps, duplicates, and out-of-order frames', () {
      final tracker = WsSequenceTracker();
      expect(tracker.accept(65534).status, WsSequenceStatus.inOrder);
      expect(tracker.accept(65535).status, WsSequenceStatus.inOrder);
      expect(tracker.accept(0).status, WsSequenceStatus.inOrder);

      final dup = tracker.accept(0);
      expect(dup.status, WsSequenceStatus.duplicate);

      final gap = tracker.accept(4);
      expect(gap.status, WsSequenceStatus.gapDetected);
      expect(gap.missingPackets, 3);

      final ooo = tracker.accept(2);
      expect(ooo.status, WsSequenceStatus.outOfOrder);

      expect(tracker.missingCount, 3);
      expect(tracker.duplicateCount, 1);
      expect(tracker.outOfOrderCount, 1);
    });
  });

  group('LocalVadSilenceGate Next-Gen transitions', () {
    test('emits isOnset once and endedUtterance once after hangover', () {
      var now = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final gate = LocalVadSilenceGate(
        profile: WebSocketAudioProfile.balanced,
        clock: () => now,
      );
      final silence = _pcmChunk(3200, 10);
      final speech = _pcmChunk(3200, 4000);

      // Initial silence: never ends utterance.
      var d = gate.processChunk(silence);
      expect(d.endedUtterance, isFalse);
      expect(d.isOnset, isFalse);

      // Speech onset + 2 active frames.
      now = now.add(const Duration(milliseconds: 100));
      d = gate.processChunk(speech);
      expect(d.isOnset, isTrue);
      expect(d.endedUtterance, isFalse);

      now = now.add(const Duration(milliseconds: 100));
      d = gate.processChunk(speech);
      expect(d.isOnset, isFalse);

      // Hangover tail (900 ms) keeps audio flowing without ending utterance.
      for (var i = 0; i < 8; i++) {
        now = now.add(const Duration(milliseconds: 100));
        d = gate.processChunk(silence);
        expect(d.isSpeechActive, isTrue);
        expect(d.endedUtterance, isFalse);
      }

      // Crossing hangover emits endedUtterance exactly once.
      now = now.add(const Duration(milliseconds: 200));
      d = gate.processChunk(silence);
      expect(d.isSpeechActive, isFalse);
      expect(d.endedUtterance, isTrue);
      expect(gate.endedUtterances, 1);

      // Continued silence never re-emits endedUtterance.
      now = now.add(const Duration(milliseconds: 100));
      d = gate.processChunk(silence);
      expect(d.endedUtterance, isFalse);
      expect(gate.endedUtterances, 1);
    });

    test('ignores single-frame noise spike for endedUtterance', () {
      var now = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final gate = LocalVadSilenceGate(
        profile: WebSocketAudioProfile.dataSaver,
        clock: () => now,
      );
      final silence = _pcmChunk(3200, 10);
      final click = _pcmChunk(3200, 4000);

      gate.processChunk(click);
      now = now.add(const Duration(milliseconds: 1000));
      final d = gate.processChunk(silence);
      expect(d.isSpeechActive, isFalse);
      expect(d.endedUtterance, isFalse);
      expect(gate.endedUtterances, 0);
    });
  });
}
