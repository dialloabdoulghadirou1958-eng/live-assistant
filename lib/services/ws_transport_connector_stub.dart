// ignore: depend_on_referenced_packages
import 'package:web_socket_channel/web_socket_channel.dart';

import 'ws_transport_connector.dart';

WsChannelConnector createConnector({
  required WsCompressionPolicy Function() policyProvider,
  WsNegotiationCallback? onNegotiated,
}) {
  return (Uri uri, Map<String, dynamic> headers) async =>
      WebSocketChannel.connect(uri);
}
