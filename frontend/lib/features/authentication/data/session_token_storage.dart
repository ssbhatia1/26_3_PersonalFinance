import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SessionTokenStorage {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

class SecureSessionTokenStorage implements SessionTokenStorage {
  static const _tokenKey = 'app_session_token';
  final FlutterSecureStorage _storage;

  const SecureSessionTokenStorage({
    this._storage = const FlutterSecureStorage(),
  });

  @override
  Future<String?> read() => _storage.read(key: _tokenKey);

  @override
  Future<void> write(String token) =>
      _storage.write(key: _tokenKey, value: token);

  @override
  Future<void> delete() => _storage.delete(key: _tokenKey);
}
