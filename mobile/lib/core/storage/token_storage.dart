import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Tokens {
  const Tokens({required this.access, required this.refresh, required this.userId});

  final String access;
  final String refresh;
  final int userId;

  factory Tokens.fromJson(Map<String, dynamic> json) => Tokens(
        access: json['access_token'] as String,
        refresh: json['refresh_token'] as String,
        userId: json['user_id'] as int,
      );
}

/// Tokens live in the Keychain / Android Keystore, never in plain preferences.
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  final FlutterSecureStorage _storage;
  Tokens? _cache;

  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';
  static const _kUser = 'user_id';

  Future<Tokens?> read() async {
    if (_cache != null) return _cache;
    final access = await _storage.read(key: _kAccess);
    final refresh = await _storage.read(key: _kRefresh);
    final user = await _storage.read(key: _kUser);
    if (access == null || refresh == null || user == null) return null;
    return _cache = Tokens(access: access, refresh: refresh, userId: int.parse(user));
  }

  Future<void> save(Tokens tokens) async {
    _cache = tokens;
    await _storage.write(key: _kAccess, value: tokens.access);
    await _storage.write(key: _kRefresh, value: tokens.refresh);
    await _storage.write(key: _kUser, value: tokens.userId.toString());
  }

  Future<void> clear() async {
    _cache = null;
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
    await _storage.delete(key: _kUser);
  }
}
