import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstract secure key-value store so the app logic can be unit-tested
/// without touching the real keychain / keystore.
abstract class SecureStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Production implementation backed by flutter_secure_storage.
class FlutterSecureStore implements SecureStore {
  FlutterSecureStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _iOptions = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock,
  );

  @override
  Future<String?> read(String key) => _storage.read(
    key: key,
    aOptions: const AndroidOptions(),
    iOptions: _iOptions,
  );

  @override
  Future<void> write(String key, String value) => _storage.write(
    key: key,
    value: value,
    aOptions: const AndroidOptions(),
    iOptions: _iOptions,
  );

  @override
  Future<void> delete(String key) => _storage.delete(
    key: key,
    aOptions: const AndroidOptions(),
    iOptions: _iOptions,
  );
}
