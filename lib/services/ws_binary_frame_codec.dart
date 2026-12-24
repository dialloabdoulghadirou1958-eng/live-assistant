import 'dart:typed_data';

/// Fixed header length in bytes for the optional Flutter ↔ Backend binary
/// WebSocket gateway framing format (NEVER sent directly to Gemini's
/// `BidiGenerateContent` endpoint, which mandates JSON + Base64 PCM).
///
/// Layout (big-endian, 14 bytes total):
/// - Byte 0     : `(version << 6) | flags` (2-bit version `1`, 6-bit flags)
/// - Byte 1     : codec ID (`1`=PCM 16 kHz, `2`=PCM 24 kHz, `3`=Opus)
/// - Bytes 2..5 : `sessionId` (`uint32`)
/// - Bytes 6..7 : `sequence` (`uint16`, wraps modulo 65536)
/// - Bytes 8..11: `timestampMs` (`uint32`)
/// - Bytes 12..13: `durationMs` (`uint16`, typical 20/40/60/100 ms)
const int kWsBinaryFrameVersion = 1;
const int kWsBinaryHeaderBytes = 14;

/// Audio codec identifier carried in byte 1 of a gateway binary frame.
enum WsBinaryAudioCodec {
  pcm16kMono(1),
  pcm24kMono(2),
  opusMono(3);

  const WsBinaryAudioCodec(this.wireId);
  final int wireId;

  static WsBinaryAudioCodec? fromWireId(int id) => switch (id) {
    1 => WsBinaryAudioCodec.pcm16kMono,
    2 => WsBinaryAudioCodec.pcm24kMono,
    3 => WsBinaryAudioCodec.opusMono,
    _ => null,
  };
}

/// Bitmask flags stored in the low 6 bits of byte 0.
abstract final class WsBinaryFrameFlags {
  /// Payload is a discontinuous-transmission (comfort noise / silence) frame.
  static const int dtx = 1 << 0;

  /// Payload contains in-band forward error correction data (Opus).
  static const int fec = 1 << 1;

  /// Marks the start of a user speech utterance (triggers immediate playback/
  /// forwarding without waiting for batch accumulation).
  static const int speechOnset = 1 << 2;

  /// Signals the end of an utterance (gateway equivalent of `audioStreamEnd`).
  static const int endOfStream = 1 << 3;

  /// Reserved bit for future gateway extensions (must stay 0 in v1).
  static const int mask6Bit = 0x3F;
}

/// Decoded gateway binary audio frame.
class WsBinaryFrame {
  const WsBinaryFrame({
    required this.codec,
    required this.sessionId,
    required this.sequence,
    required this.timestampMs,
    required this.durationMs,
    required this.payload,
    this.flags = 0,
  });

  final WsBinaryAudioCodec codec;
  final int sessionId;
  final int sequence;
  final int timestampMs;
  final int durationMs;
  final int flags;

  /// Raw encoded audio payload (`Uint8List.sublistView` on decode for zero-copy).
  final Uint8List payload;

  bool get isDtx => (flags & WsBinaryFrameFlags.dtx) != 0;
  bool get hasFec => (flags & WsBinaryFrameFlags.fec) != 0;
  bool get isSpeechOnset => (flags & WsBinaryFrameFlags.speechOnset) != 0;
  bool get isEndOfStream => (flags & WsBinaryFrameFlags.endOfStream) != 0;

  /// Returns whether RFC 7692 `permessage-deflate` should be skipped for this
  /// frame. Opus payloads are already entropy-coded and expand under DEFLATE.
  bool get shouldSkipDeflate =>
      codec == WsBinaryAudioCodec.opusMono || payload.length < 64;
}

/// Compact binary WebSocket frame encoder/decoder for an optional backend
/// gateway speaking binary PCM or Opus over RFC 6455 opcode `0x2`.
///
/// Strictly **not** used on direct connections to Gemini Live
/// `BidiGenerateContent` (which requires JSON text frames + Base64 PCM).
abstract final class WsBinaryFrameCodec {
  /// Encodes [frame] into a single newly allocated buffer (14-byte header +
  /// payload). Throws [ArgumentError] on out-of-range header fields.
  static Uint8List encode(WsBinaryFrame frame) {
    if (frame.durationMs < 0 || frame.durationMs > 0xFFFF) {
      throw ArgumentError.value(frame.durationMs, 'durationMs');
    }
    final out = Uint8List(kWsBinaryHeaderBytes + frame.payload.length);
    final header = ByteData.sublistView(out, 0, kWsBinaryHeaderBytes);
    final versionAndFlags =
        ((kWsBinaryFrameVersion & 0x03) << 6) |
        (frame.flags & WsBinaryFrameFlags.mask6Bit);
    header.setUint8(0, versionAndFlags);
    header.setUint8(1, frame.codec.wireId);
    header.setUint32(2, frame.sessionId & 0xFFFFFFFF, Endian.big);
    header.setUint16(6, frame.sequence & 0xFFFF, Endian.big);
    header.setUint32(8, frame.timestampMs & 0xFFFFFFFF, Endian.big);
    header.setUint16(12, frame.durationMs & 0xFFFF, Endian.big);
    if (frame.payload.isNotEmpty) {
      out.setRange(kWsBinaryHeaderBytes, out.length, frame.payload);
    }
    return out;
  }

  /// Decodes a binary WebSocket message into a [WsBinaryFrame] with zero-copy
  /// payload slicing. Returns `null` if the header is truncated, has an
  /// unsupported version, or carries an unknown codec ID.
  static WsBinaryFrame? tryDecode(Uint8List bytes) {
    if (bytes.length < kWsBinaryHeaderBytes) return null;
    final header = ByteData.sublistView(bytes, 0, kWsBinaryHeaderBytes);
    final byte0 = header.getUint8(0);
    final version = (byte0 >> 6) & 0x03;
    if (version != kWsBinaryFrameVersion) return null;
    final flags = byte0 & WsBinaryFrameFlags.mask6Bit;
    final codec = WsBinaryAudioCodec.fromWireId(header.getUint8(1));
    if (codec == null) return null;
    final sessionId = header.getUint32(2, Endian.big);
    final sequence = header.getUint16(6, Endian.big);
    final timestampMs = header.getUint32(8, Endian.big);
    final durationMs = header.getUint16(12, Endian.big);
    final payload = bytes.length == kWsBinaryHeaderBytes
        ? Uint8List(0)
        : Uint8List.sublistView(bytes, kWsBinaryHeaderBytes);
    return WsBinaryFrame(
      codec: codec,
      sessionId: sessionId,
      sequence: sequence,
      timestampMs: timestampMs,
      durationMs: durationMs,
      flags: flags,
      payload: payload,
    );
  }
}

/// Outcome returned by [WsSequenceTracker.accept].
enum WsSequenceStatus { inOrder, gapDetected, duplicate, outOfOrder }

/// Result of checking an incoming frame sequence number (16-bit wraparound).
class WsSequenceCheck {
  const WsSequenceCheck({required this.status, this.missingPackets = 0});

  final WsSequenceStatus status;
  final int missingPackets;
}

/// Lightweight RFC 6455 gateway sequence tracker for loss/reorder detection
/// and synchronization metrics across 16-bit sequence wraparound.
class WsSequenceTracker {
  int? _lastSeq;
  int _missingCount = 0;
  int _duplicateCount = 0;
  int _outOfOrderCount = 0;

  int get missingCount => _missingCount;
  int get duplicateCount => _duplicateCount;
  int get outOfOrderCount => _outOfOrderCount;

  WsSequenceCheck accept(int rawSequence) {
    final seq = rawSequence & 0xFFFF;
    final prev = _lastSeq;
    if (prev == null) {
      _lastSeq = seq;
      return const WsSequenceCheck(status: WsSequenceStatus.inOrder);
    }
    final delta = (seq - prev) & 0xFFFF;
    if (delta == 0) {
      _duplicateCount++;
      return const WsSequenceCheck(status: WsSequenceStatus.duplicate);
    }
    if (delta == 1) {
      _lastSeq = seq;
      return const WsSequenceCheck(status: WsSequenceStatus.inOrder);
    }
    if (delta < 0x8000) {
      final missing = delta - 1;
      _missingCount += missing;
      _lastSeq = seq;
      return WsSequenceCheck(
        status: WsSequenceStatus.gapDetected,
        missingPackets: missing,
      );
    }
    _outOfOrderCount++;
    return const WsSequenceCheck(status: WsSequenceStatus.outOfOrder);
  }

  void reset() {
    _lastSeq = null;
    _missingCount = 0;
    _duplicateCount = 0;
    _outOfOrderCount = 0;
  }
}
