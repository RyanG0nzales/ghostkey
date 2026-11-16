import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:cryptography/cryptography.dart';

/// AES-256-GCM authenticated encryption.
///
/// Each ciphertext blob is encoded as:
///   [version:1 byte][nonce:12 bytes][ciphertext+tag:variable]
/// The version byte lets us swap algorithms later without breaking old vaults.
class VaultCipher {
  VaultCipher(this._key);

  static const int _version = 1;
  static const int _nonceLength = 12;

  final SecretKey _key;
  final AesGcm _algorithm = AesGcm.with256bits();
  final Random _random = Random.secure();

  /// Encrypts a UTF-8 string and returns a base64 blob safe for DB storage.
  Future<String> encryptString(String plaintext) async {
    final nonce = _randomNonce();
    final secretBox = await _algorithm.encrypt(
      utf8.encode(plaintext),
      secretKey: _key,
      nonce: nonce,
    );
    final out = BytesBuilder()
      ..addByte(_version)
      ..add(nonce)
      ..add(secretBox.cipherText)
      ..add(secretBox.mac.bytes);
    return base64Encode(out.toBytes());
  }

  /// Decrypts a blob produced by [encryptString]. Throws on tampering.
  Future<String> decryptString(String blob) async {
    final raw = base64Decode(blob);
    if (raw.isEmpty || raw[0] != _version) {
      throw const FormatException('Unsupported ciphertext version');
    }
    final macLength = _algorithm.macAlgorithm.macLength;
    final headerLength = 1 + _nonceLength;
    if (raw.length < headerLength + macLength) {
      throw const FormatException('Ciphertext too short');
    }
    final nonce = raw.sublist(1, headerLength);
    final cipherText = raw.sublist(headerLength, raw.length - macLength);
    final mac = Mac(raw.sublist(raw.length - macLength));
    final secretBox = SecretBox(cipherText, nonce: nonce, mac: mac);
    final clear = await _algorithm.decrypt(secretBox, secretKey: _key);
    return utf8.decode(clear);
  }

  Uint8List _randomNonce() {
    final out = Uint8List(_nonceLength);
    for (var i = 0; i < _nonceLength; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }

  /// Computes HMAC-SHA256(vault_key, "GHOSTKEY_LAN_v1" || [challenge]) and
  /// returns the 32-byte MAC.
  ///
  /// Used by the LAN server's challenge-response authentication. The vault key
  /// is extracted transiently and zeroed after use; it is never returned to
  /// the caller. The [challenge] must be a fresh 32-byte random value issued
  /// by the server for this single handshake.
  ///
  /// NOTE: a captured (challenge, proof) pair allows offline Argon2id-based
  /// dictionary attacks. The defence is Argon2id's cost parameters, not this
  /// protocol. Use a strong master password.
  Future<List<int>> computeLanHmac(Uint8List challenge) async {
    final rawKeyBytes = await _key.extractBytes();
    final keyBytes = Uint8List.fromList(rawKeyBytes);
    try {
      const context = 'GHOSTKEY_LAN_v1';
      final data = Uint8List.fromList([...utf8.encode(context), ...challenge]);
      final mac = pkg_crypto.Hmac(pkg_crypto.sha256, keyBytes).convert(data);
      return mac.bytes;
    } finally {
      // Zero our mutable copy in memory as a defence-in-depth measure.
      keyBytes.fillRange(0, keyBytes.length, 0);
    }
  }
}
