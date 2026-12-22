/// Returns whether the remote WebSocket peer actually negotiated
/// RFC 7692 permessage-deflate.
///
/// Offering compression in the client handshake is not enough: compression
/// is active only when the server includes this extension in the successful
/// WebSocket handshake. Matching is case-insensitive and ignores extension
/// parameters such as window bits and context-takeover flags.
bool hasPerMessageDeflate(String? negotiatedExtensions) {
  if (negotiatedExtensions == null || negotiatedExtensions.trim().isEmpty) {
    return false;
  }

  return negotiatedExtensions.split(',').any((extension) {
    final name = extension.split(';').first.trim().toLowerCase();
    return name == 'permessage-deflate';
  });
}
