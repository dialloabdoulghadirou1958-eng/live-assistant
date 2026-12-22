import 'package:web_socket_channel/web_socket_channel.dart';

Future<WebSocketChannel> connect(Uri uri, Map<String, dynamic> headers) {
  throw UnsupportedError('Live WebSocket transport is unavailable on this platform.');
}
