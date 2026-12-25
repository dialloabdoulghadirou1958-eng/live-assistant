import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

// ignore: depend_on_referenced_packages
import 'package:web_socket_channel/web_socket_channel.dart';

/// Strips duplicate camelCase/snake_case alias keys that `gemini_live`
/// `LiveClientRealtimeInput.toJson()` emits in the same JSON object
/// (`audioStreamEnd` + `audio_stream_end`, `mediaChunks` + `media_chunks`,
/// `activityStart` + `activity_start`, `activityEnd` + `activity_end`).
///
/// Google's `BidiGenerateContent` Protobuf-JSON parser rejects duplicate fields
/// mapping to the same proto attribute (commonly close code `1007`).
///
/// Steady-state audio chunks bypass JSON parsing entirely via a fast substring
/// check, adding negligible overhead per frame.
String normalizeOutgoingLiveJson(String raw) {
  if (!raw.contains('audio_stream_end') &&
      !raw.contains('media_chunks') &&
      !raw.contains('activity_start') &&
      !raw.contains('activity_end')) {
    return raw;
  }
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return raw;
    final realtimeInput = decoded['realtimeInput'];
    if (realtimeInput is! Map<String, dynamic>) return raw;

    var mutated = false;
    const aliasPairs = <String, String>{
      'audioStreamEnd': 'audio_stream_end',
      'mediaChunks': 'media_chunks',
      'activityStart': 'activity_start',
      'activityEnd': 'activity_end',
    };
    aliasPairs.forEach((camel, snake) {
      if (realtimeInput.containsKey(camel) && realtimeInput.containsKey(snake)) {
        realtimeInput.remove(snake);
        mutated = true;
      }
    });
    return mutated ? jsonEncode(decoded) : raw;
  } on FormatException {
    return raw;
  }
}

/// Concatenates ordered PCM buffers into a single contiguous [Uint8List].
/// Returns the original buffer directly when only one non-empty chunk exists.
Uint8List? coalescePcmChunks(List<Uint8List> chunks) {
  if (chunks.isEmpty) return null;
  var totalBytes = 0;
  Uint8List? single;
  var nonEmptyCount = 0;
  for (final chunk in chunks) {
    if (chunk.isEmpty) continue;
    totalBytes += chunk.length;
    single = chunk;
    nonEmptyCount++;
  }
  if (totalBytes == 0) return null;
  if (nonEmptyCount == 1) return single;

  final merged = Uint8List(totalBytes);
  var offset = 0;
  for (final chunk in chunks) {
    if (chunk.isEmpty) continue;
    merged.setRange(offset, offset + chunk.length, chunk);
    offset += chunk.length;
  }
  return merged;
}

/// Lightweight [WebSocketChannel] wrapper that normalizes outgoing Live API
/// JSON frames before handing them to the underlying transport sink.
class SanitizingWebSocketChannel implements WebSocketChannel {
  SanitizingWebSocketChannel(this._inner)
    : _sink = _SanitizingWebSocketSink(_inner.sink);

  final WebSocketChannel _inner;
  final _SanitizingWebSocketSink _sink;

  @override
  Future<void> get ready => _inner.ready;

  @override
  int? get closeCode => _inner.closeCode;

  @override
  String? get closeReason => _inner.closeReason;

  @override
  String? get protocol => _inner.protocol;

  @override
  WebSocketSink get sink => _sink;

  @override
  Stream get stream => _inner.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SanitizingWebSocketSink implements WebSocketSink {
  _SanitizingWebSocketSink(this._inner);

  final WebSocketSink _inner;

  @override
  void add(dynamic data) {
    if (data is String) {
      _inner.add(normalizeOutgoingLiveJson(data));
    } else {
      _inner.add(data);
    }
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    _inner.addError(error, stackTrace);
  }

  @override
  Future addStream(Stream stream) {
    return _inner.addStream(
      stream.map(
        (event) => event is String ? normalizeOutgoingLiveJson(event) : event,
      ),
    );
  }

  @override
  Future close([int? closeCode, String? closeReason]) {
    return _inner.close(closeCode, closeReason);
  }

  @override
  Future get done => _inner.done;
}
