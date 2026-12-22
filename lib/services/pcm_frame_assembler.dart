import 'dart:typed_data';

/// Normalizes variable recorder output into 40 ms PCM16 mono frames.
///
/// Gemini Live's documented uplink format is raw 16-bit PCM at 16 kHz mono.
/// A 40 ms frame is therefore 1,280 bytes. This assembler only changes frame
/// boundaries; it never changes, quantizes, or compresses any audio sample.
class PcmFrameAssembler {
  PcmFrameAssembler({this.frameBytes = 1280})
    : _frame = Uint8List(frameBytes) {
    if (frameBytes <= 0 || frameBytes.isOdd) {
      throw ArgumentError.value(
        frameBytes,
        'frameBytes',
        'Must be a positive, even number of bytes.',
      );
    }
  }

  final int frameBytes;
  final Uint8List _frame;
  int _filledBytes = 0;

  int get pendingBytes => _filledBytes;

  /// Appends [chunk] and returns every complete frame in chronological order.
  List<Uint8List> add(Uint8List chunk) {
    if (chunk.isEmpty) return const [];

    final frames = <Uint8List>[];
    var sourceOffset = 0;

    while (sourceOffset < chunk.length) {
      final remainingFrameBytes = frameBytes - _filledBytes;
      final remainingChunkBytes = chunk.length - sourceOffset;
      final copyBytes = remainingFrameBytes < remainingChunkBytes
          ? remainingFrameBytes
          : remainingChunkBytes;

      _frame.setRange(
        _filledBytes,
        _filledBytes + copyBytes,
        chunk,
        sourceOffset,
      );
      _filledBytes += copyBytes;
      sourceOffset += copyBytes;

      if (_filledBytes == frameBytes) {
        frames.add(Uint8List.fromList(_frame));
        _filledBytes = 0;
      }
    }

    return frames;
  }

  /// Completes the final short frame with digital silence (zero PCM samples).
  ///
  /// No captured sample is altered. At most 39.975 ms of silence may be
  /// appended when the microphone stream is stopped.
  Uint8List? flush() {
    if (_filledBytes == 0) return null;
    final result = Uint8List(frameBytes);
    result.setRange(0, _filledBytes, _frame);
    _filledBytes = 0;
    return result;
  }

  void reset() {
    _filledBytes = 0;
  }
}
