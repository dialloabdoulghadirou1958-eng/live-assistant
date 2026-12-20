import 'package:flutter_test/flutter_test.dart';

import 'package:jumia/services/secure_store.dart';

/// In-memory fake used ONLY for tests; the real app always uses
/// FlutterSecureStore (Android Keystore / EncryptedSharedPreferences).
class InMemorySecureStore implements SecureStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}
