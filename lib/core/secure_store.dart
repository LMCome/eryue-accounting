import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class SecureStore {
  SecureStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;

  static const _kServerUrl = 'eryue_server_url';
  static const _kAccessToken = 'eryue_access_token';
  static const _kRefreshToken = 'eryue_refresh_token';
  static const _kDeviceId = 'eryue_device_id';
  static const _kUsername = 'eryue_username';

  Future<String?> get serverUrl => _storage.read(key: _kServerUrl);
  Future<String?> get accessToken => _storage.read(key: _kAccessToken);
  Future<String?> get refreshToken => _storage.read(key: _kRefreshToken);
  Future<String?> get username => _storage.read(key: _kUsername);

  Future<void> saveSession({
    required String serverUrl,
    required String accessToken,
    required String refreshToken,
    required String username,
  }) async {
    await _storage.write(key: _kServerUrl, value: serverUrl);
    await _storage.write(key: _kAccessToken, value: accessToken);
    await _storage.write(key: _kRefreshToken, value: refreshToken);
    await _storage.write(key: _kUsername, value: username);
  }

  Future<void> saveTokens({required String accessToken, required String refreshToken}) async {
    await _storage.write(key: _kAccessToken, value: accessToken);
    await _storage.write(key: _kRefreshToken, value: refreshToken);
  }

  Future<void> clearTokens() async {
    await _storage.delete(key: _kAccessToken);
    await _storage.delete(key: _kRefreshToken);
  }

  Future<String> getOrCreateDeviceId() async {
    final existing = await _storage.read(key: _kDeviceId);
    if (existing != null && existing.isNotEmpty) return existing;
    final id = const Uuid().v4();
    await _storage.write(key: _kDeviceId, value: id);
    return id;
  }
}
