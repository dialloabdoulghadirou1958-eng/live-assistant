import 'package:web_socket_channel/web_socket_channel.dart';

Future<WebSocketChannel> connect(
  Uri uri,
  Map<String, dynamic> headers,
) async {
  // Browser WebSocket controls extensions and handshake headers itself.
  final channel = WebSocketChannel.connect(uri);
  await channel.ready;
  return channel;
}
