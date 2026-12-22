import 'package:flutter_test/flutter_test.dart';
import 'package:jumia/services/websocket_compression.dart';

void main() {
  group('hasPerMessageDeflate', () {
    test('returns false when no extension was negotiated', () {
      expect(hasPerMessageDeflate(null), isFalse);
      expect(hasPerMessageDeflate(''), isFalse);
      expect(hasPerMessageDeflate('   '), isFalse);
      expect(hasPerMessageDeflate('x-webkit-deflate-frame'), isFalse);
    });

    test('recognizes the extension name case-insensitively', () {
      expect(hasPerMessageDeflate('permessage-deflate'), isTrue);
      expect(hasPerMessageDeflate('PerMessage-Deflate'), isTrue);
    });

    test('ignores RFC 7692 parameters', () {
      expect(
        hasPerMessageDeflate(
          'permessage-deflate; server_no_context_takeover; '
          'client_max_window_bits=15',
        ),
        isTrue,
      );
    });

    test('finds the extension in a comma-separated extension list', () {
      expect(
        hasPerMessageDeflate(
          'x-example; value=1, permessage-deflate; server_max_window_bits=12',
        ),
        isTrue,
      );
    });
  });
}
