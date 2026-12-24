// ignore: depend_on_referenced_packages
import 'package:web_socket_channel/web_socket_channel.dart';

import 'ws_transport_connector.dart';

WsChannelConnector createConnector({
  required WsCompressionPolicy Function() policyProvider,
  WsNegotiationCallback? onNegotiated,
}) {
  return (Uri uri, Map<String, dynamic> headers) async {
    // Browsers manage permessage-deflate internally and do not expose the
    // negotiated Sec-WebSocket-Extensions header to JS/Wasm.
    final channel = WebSocketChannel.connect(uri);
    await channel.ready;
    onNegotiated?.call(requested: 'browser-managed', accepted: 'non exposé');
    return channel;
  };
}
