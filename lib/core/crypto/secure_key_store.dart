import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'key_derivation.dart';

/// Keys, salts, and biometric-wrapped key material live in the OS keystore
/// (Android Keystore / iOS Keychain) — never in shared prefs or app files.
class SecureKeyStore {
  SecureKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  static const _kSalt = 'gk.salt.v1';
  static const _kVerifier = 'gk.verifier.v1'; // ciphertext that proves the key
  static const _kBiometricWrappedKey = 'gk.biokey.v1';
  static const _kAutoLockSeconds = 'gk.autolock.v1';
  static const _kBiometricsEnabled = 'gk.bio.enabled.v1';
  static const _kThemeMode = 'gk.theme.v1';
  static const _kDeveloperName = 'gk.devname.v1';

  Future<bool> hasVault() async => (await _storage.read(key: _kSalt)) != null;

  Future<Uint8List> readOrCreateSalt() async {
    final existing = await _storage.read(key: _kSalt);
    if (existing != null) return base64Decode(existing);
    final salt = _randomBytes(KeyDerivation.saltLengthBytes);
    await _storage.write(key: _kSalt, value: base64Encode(salt));
    return salt;
  }

  Future<Uint8List?> readSalt() async {
    final s = await _storage.read(key: _kSalt);
    return s == null ? null : base64Decode(s);
  }

  Future<void> writeSalt(Uint8List salt) =>
      _storage.write(key: _kSalt, value: base64Encode(salt));

  Future<void> writeVerifier(String verifier) =>
      _storage.write(key: _kVerifier, value: verifier);

  Future<String?> readVerifier() => _storage.read(key: _kVerifier);

  Future<void> writeBiometricWrappedKey(String wrapped) =>
      _storage.write(key: _kBiometricWrappedKey, value: wrapped);

  Future<String?> readBiometricWrappedKey() =>
      _storage.read(key: _kBiometricWrappedKey);

  Future<void> clearBiometricWrappedKey() =>
      _storage.delete(key: _kBiometricWrappedKey);

  Future<int> readAutoLockSeconds() async {
    final raw = await _storage.read(key: _kAutoLockSeconds);
    return int.tryParse(raw ?? '') ?? 60;
  }

  Future<void> writeAutoLockSeconds(int seconds) =>
      _storage.write(key: _kAutoLockSeconds, value: seconds.toString());

  Future<bool> readBiometricsEnabled() async =>
      (await _storage.read(key: _kBiometricsEnabled)) == '1';

  Future<void> writeBiometricsEnabled(bool enabled) => _storage.write(
        key: _kBiometricsEnabled,
        value: enabled ? '1' : '0',
      );

  Future<String?> readThemeMode() => _storage.read(key: _kThemeMode);

  Future<void> writeThemeMode(String mode) =>
      _storage.write(key: _kThemeMode, value: mode);

  Future<String?> readDeveloperName() => _storage.read(key: _kDeveloperName);

  Future<void> writeDeveloperName(String name) =>
      _storage.write(key: _kDeveloperName, value: name);

  Future<void> wipeEverything() => _storage.deleteAll();

  Uint8List _randomBytes(int n) {
    final r = Random.secure();
    final out = Uint8List(n);
    for (var i = 0; i < n; i++) {
      out[i] = r.nextInt(256);
    }
    return out;
  }
}
