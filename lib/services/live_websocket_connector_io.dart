import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'websocket_compression.dart';

Future<WebSocketChannel> connect(
  Uri uri,
  Map<String, dynamic> headers,
) async {
  final socket = await WebSocket.connect(
    uri.toString(),
    headers: headers,
    // RFC 7692 compresses each WebSocket message losslessly. The peer must
    // accept the extension in the handshake before bytes are compressed.
    compression: CompressionOptions.compressionDefault,
  ).timeout(const Duration(seconds: 20));

  // Detects broken mobile links through Ping/Pong. This is not a substitute
  // for Gemini session resumption and does not extend server session lifetime.
  socket.pingInterval = const Duration(seconds: 30);

  if (kDebugMode) {
    final extensions = socket.extensions;
    final compressionActive = hasPerMessageDeflate(extensions);
    debugPrint(
      'Gemini Live WebSocket compression: '
      '${compressionActive ? 'permessage-deflate active (lossless)' : 'not negotiated; PCM is sent uncompressed'}',
    );
  }

  return IOWebSocketChannel(socket);
}
