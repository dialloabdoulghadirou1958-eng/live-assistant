// ignore: depend_on_referenced_packages
import 'package:web_socket_channel/web_socket_channel.dart';

import 'ws_protocol_sanitizer.dart';
import 'ws_transport_connector_stub.dart'
    if (dart.library.io) 'ws_transport_connector_io.dart'
    if (dart.library.js_interop) 'ws_transport_connector_web.dart'
    as impl;

/// Structural match for `gemini_live`'s `WebSocketConnector` signature (not
/// re-exported from `package:gemini_live/gemini_live.dart`).
typedef WsChannelConnector =
    Future<WebSocketChannel> Function(Uri uri, Map<String, dynamic> headers);

/// Explicit RFC 7692 (`permessage-deflate`) negotiation policy for WebSocket.
enum WsCompressionPolicy {
  /// Explicitly disable `permessage-deflate` (`CompressionOptions.compressionOff`).
  /// Recommended on direct Gemini `BidiGenerateContent` connections because live
  /// Upgrade probes confirmed Google does not negotiate it, saving handshake
  /// bytes and avoiding idle zlib context allocations.
  off,

  /// Low-memory RFC 7692 mode (`clientNoContextTakeover: true`,
  /// `clientMaxWindowBits: 12`) for custom proxies that support compression.
  lowMemoryDeflate,

  /// Dart `CompressionOptions.compressionDefault` (32 KB sliding window).
  defaultDeflate,
}

extension WsCompressionPolicyX on WsCompressionPolicy {
  String get label => switch (this) {
    WsCompressionPolicy.off => 'Désactivée (direct Google)',
    WsCompressionPolicy.lowMemoryDeflate => 'RFC 7692 légère (4 KiB)',
    WsCompressionPolicy.defaultDeflate => 'RFC 7692 défaut (32 KiB)',
  };

  String get requestedExtensionHeader => switch (this) {
    WsCompressionPolicy.off => '',
    WsCompressionPolicy.lowMemoryDeflate =>
      'permessage-deflate; client_no_context_takeover; client_max_window_bits=12',
    WsCompressionPolicy.defaultDeflate =>
      'permessage-deflate; client_max_window_bits',
  };
}

/// Callback reporting the exact requested vs accepted `Sec-WebSocket-Extensions`
/// negotiated on a real WebSocket Upgrade handshake.
typedef WsNegotiationCallback =
    void Function({required String requested, required String accepted});

/// Builds a platform-aware [WsChannelConnector] for `gemini_live`'s
/// `LiveService` so compression policy, protocol normalization, and
/// negotiated extensions are explicitly controlled across Web and mobile.
WsChannelConnector buildWsTransportConnector({
  required WsCompressionPolicy Function() policyProvider,
  WsNegotiationCallback? onNegotiated,
}) {
  final rawConnector = impl.createConnector(
    policyProvider: policyProvider,
    onNegotiated: onNegotiated,
  );
  return (Uri uri, Map<String, dynamic> headers) async {
    final channel = await rawConnector(uri, headers);
    return SanitizingWebSocketChannel(channel);
  };
}
