import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/pcm_frame_assembler.dart';

void main() {
  group('PcmFrameAssembler', () {
    test('combines short recorder chunks into exact 40 ms frames', () {
      final assembler = PcmFrameAssembler();
      final first = Uint8List(600)..fillRange(0, 600, 1);
      final second = Uint8List(680)..fillRange(0, 680, 2);

      expect(assembler.add(first), isEmpty);
      final frames = assembler.add(second);

      expect(frames, hasLength(1));
      expect(frames.single, hasLength(1280));
      expect(frames.single.sublist(0, 600), everyElement(1));
      expect(frames.single.sublist(600), everyElement(2));
      expect(assembler.pendingBytes, 0);
    });

    test('splits large recorder chunks without changing sample bytes', () {
      final assembler = PcmFrameAssembler();
      final data = Uint8List(2560);
      for (var i = 0; i < data.length; i++) {
        data[i] = i & 0xff;
      }

      final frames = assembler.add(data);

      expect(frames, hasLength(2));
      expect(frames[0], data.sublist(0, 1280));
      expect(frames[1], data.sublist(1280));
      expect(assembler.pendingBytes, 0);
    });

    test('flush pads only the final partial frame with silence', () {
      final assembler = PcmFrameAssembler();
      final data = Uint8List.fromList([1, 2, 3, 4, 5, 6]);

      expect(assembler.add(data), isEmpty);
      final finalFrame = assembler.flush();

      expect(finalFrame, hasLength(1280));
      expect(finalFrame!.sublist(0, data.length), data);
      expect(finalFrame.sublist(data.length), everyElement(0));
      expect(assembler.pendingBytes, 0);
      expect(assembler.flush(), isNull);
    });

    test('rejects frame sizes that cannot contain complete PCM16 samples', () {
      expect(() => PcmFrameAssembler(frameBytes: 0), throwsArgumentError);
      expect(() => PcmFrameAssembler(frameBytes: 3), throwsArgumentError);
    });
  });
}
