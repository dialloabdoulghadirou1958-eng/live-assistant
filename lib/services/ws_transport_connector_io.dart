import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:web_socket_channel/io.dart';

import 'ws_transport_connector.dart';

WsChannelConnector createConnector({
  required WsCompressionPolicy Function() policyProvider,
  WsNegotiationCallback? onNegotiated,
}) {
  return (Uri uri, Map<String, dynamic> headers) async {
    final policy = policyProvider();
    final compression = switch (policy) {
      WsCompressionPolicy.off => CompressionOptions.compressionOff,
      WsCompressionPolicy.lowMemoryDeflate => const CompressionOptions(
        enabled: true,
        clientNoContextTakeover: true,
        clientMaxWindowBits: 12,
      ),
      WsCompressionPolicy.defaultDeflate =>
        CompressionOptions.compressionDefault,
    };
    final ws = await WebSocket.connect(
      uri.toString(),
      headers: headers,
      compression: compression,
    );
    onNegotiated?.call(
      requested: policy.requestedExtensionHeader,
      accepted: ws.extensions,
    );
    return IOWebSocketChannel(ws);
  };
}
