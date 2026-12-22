import 'package:web_socket_channel/web_socket_channel.dart';

import 'live_websocket_connector_stub.dart'
    if (dart.library.io) 'live_websocket_connector_io.dart'
    if (dart.library.html) 'live_websocket_connector_web.dart' as platform;

/// Connects Live API WebSockets using the best transport available on platform.
///
/// Native Dart I/O explicitly negotiates RFC 7692 permessage-deflate (lossless)
/// and uses WebSocket Ping/Pong to detect dead mobile connections. The browser
/// implementation uses the browser's native WebSocket stack.
Future<WebSocketChannel> connectLiveWebSocket(
  Uri uri,
  Map<String, dynamic> headers,
) => platform.connect(uri, headers);
