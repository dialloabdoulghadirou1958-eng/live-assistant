import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/ws_protocol_sanitizer.dart';
import 'package:jumia/services/ws_transport_connector.dart';

void main() {
  group('normalizeOutgoingLiveJson', () {
    test('strips duplicate snake_case alias keys in realtimeInput', () {
      final raw = jsonEncode({
        'realtimeInput': {'audioStreamEnd': true, 'audio_stream_end': true},
      });
      final decoded =
          jsonDecode(normalizeOutgoingLiveJson(raw)) as Map<String, dynamic>;
      final rt = decoded['realtimeInput'] as Map<String, dynamic>;
      expect(rt['audioStreamEnd'], isTrue);
      expect(rt.containsKey('audio_stream_end'), isFalse);

      final multi = jsonEncode({
        'realtimeInput': {
          'mediaChunks': [
            {'mimeType': 'audio/pcm;rate=16000', 'data': 'AAAA'},
          ],
          'media_chunks': [
            {'mimeType': 'audio/pcm;rate=16000', 'data': 'AAAA'},
          ],
          'activityStart': <String, dynamic>{},
          'activity_start': <String, dynamic>{},
          'activityEnd': <String, dynamic>{},
          'activity_end': <String, dynamic>{},
        },
      });
      final multiRt =
          (jsonDecode(normalizeOutgoingLiveJson(multi))
                  as Map<String, dynamic>)['realtimeInput']
              as Map<String, dynamic>;
      expect(multiRt.containsKey('mediaChunks'), isTrue);
      expect(multiRt.containsKey('media_chunks'), isFalse);
      expect(multiRt.containsKey('activityStart'), isTrue);
      expect(multiRt.containsKey('activity_start'), isFalse);
      expect(multiRt.containsKey('activityEnd'), isTrue);
      expect(multiRt.containsKey('activity_end'), isFalse);
    });

    test('passes steady-state audio and malformed strings untouched', () {
      const audioFrame =
          '{"realtimeInput":{"audio":{"mimeType":"audio/pcm;rate=16000","data":"AAAA"}}}';
      expect(identical(normalizeOutgoingLiveJson(audioFrame), audioFrame), isTrue);

      const broken = '{not valid json audio_stream_end';
      expect(normalizeOutgoingLiveJson(broken), broken);
    });

    test('preserves standalone snake_case key if camelCase is absent', () {
      final raw = jsonEncode({
        'realtimeInput': {'audio_stream_end': true},
      });
      expect(normalizeOutgoingLiveJson(raw), raw);
    });
  });

  group('coalescePcmChunks', () {
    test('returns null for empty list and original buffer for single chunk', () {
      expect(coalescePcmChunks(const []), isNull);
      expect(coalescePcmChunks([Uint8List(0)]), isNull);
      final single = Uint8List.fromList([1, 2, 3, 4]);
      expect(identical(coalescePcmChunks([single]), single), isTrue);
    });

    test('merges multiple onset pre-roll chunks contiguously in order', () {
      final merged = coalescePcmChunks([
        Uint8List.fromList([1, 2]),
        Uint8List(0),
        Uint8List.fromList([3, 4, 5]),
        Uint8List.fromList([6]),
      ]);
      expect(merged, Uint8List.fromList([1, 2, 3, 4, 5, 6]));
    });
  });

  group('buildWsTransportConnector protocol sanitization', () {
    test('normalizes duplicate audioStreamEnd keys over live loopback WS', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final received = <String>[];
      server.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(
          req,
          compression: CompressionOptions.compressionOff,
        );
        await for (final event in ws) {
          if (event is String) received.add(event);
        }
      });
      addTearDown(server.close);

      final connector = buildWsTransportConnector(
        policyProvider: () => WsCompressionPolicy.off,
      );
      final channel = await connector(
        Uri.parse('ws://127.0.0.1:${server.port}/ws'),
        const {},
      );
      channel.sink.add(
        jsonEncode({
          'realtimeInput': {'audioStreamEnd': true, 'audio_stream_end': true},
        }),
      );
      await channel.sink.close();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(received, hasLength(1));
      final payload =
          (jsonDecode(received.first) as Map<String, dynamic>)['realtimeInput']
              as Map<String, dynamic>;
      expect(payload['audioStreamEnd'], isTrue);
      expect(payload.containsKey('audio_stream_end'), isFalse);
    });
  });
}
