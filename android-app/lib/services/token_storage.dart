import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction for storing server auth tokens outside plaintext SharedPreferences.
abstract class TokenStorage {
  Future<String?> readToken(String profileId);
  Future<void> writeToken(String profileId, String token);
  Future<void> deleteToken(String profileId);
}

/// Hardware-backed Android Keystore (RSA OAEP + AES-GCM) token store via `flutter_secure_storage`.
class SecureTokenStorage implements TokenStorage {
  static const _prefix = 'hlc_tok_';

  final FlutterSecureStorage _storage;

  const SecureTokenStorage({
    FlutterSecureStorage storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: true),
    ),
  }) : _storage = storage;

  String _key(String profileId) => '$_prefix$profileId';

  @override
  Future<String?> readToken(String profileId) async {
    try {
      return await _storage.read(key: _key(profileId));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeToken(String profileId, String token) async {
    await _storage.write(key: _key(profileId), value: token);
  }

  @override
  Future<void> deleteToken(String profileId) async {
    try {
      await _storage.delete(key: _key(profileId));
    } catch (_) {
      // Ignore delete failures on already-removed keys
    }
  }
}

/// Pure Dart in-memory token store for unit, widget, and golden preview tests.
class InMemoryTokenStorage implements TokenStorage {
  final Map<String, String> _tokens = {};

  InMemoryTokenStorage([Map<String, String>? initial]) {
    if (initial != null) {
      _tokens.addAll(initial);
    }
  }

  Map<String, String> get snapshot => Map<String, String>.unmodifiable(_tokens);

  @override
  Future<String?> readToken(String profileId) async => _tokens[profileId];

  @override
  Future<void> writeToken(String profileId, String token) async {
    _tokens[profileId] = token;
  }

  @override
  Future<void> deleteToken(String profileId) async {
    _tokens.remove(profileId);
  }
}
