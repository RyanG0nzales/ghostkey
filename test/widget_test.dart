import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostkey/core/crypto/key_derivation.dart';
import 'package:ghostkey/core/crypto/vault_cipher.dart';
import 'package:ghostkey/data/services/password_generator.dart';

void main() {
  test('AES-GCM round-trips through VaultCipher', () async {
    final salt = Uint8List(16); // deterministic for test
    final key = await const KeyDerivation()
        .deriveKey(masterPassword: 'correct horse battery staple', salt: salt);
    final cipher = VaultCipher(key);
    final blob = await cipher.encryptString('hello vault');
    expect(await cipher.decryptString(blob), 'hello vault');
  });

  test('Password generator includes every requested class', () {
    final gen = PasswordGenerator();
    for (var i = 0; i < 50; i++) {
      final pw = gen.generate(const PasswordGeneratorOptions(length: 16));
      expect(RegExp(r'[A-Z]').hasMatch(pw), isTrue);
      expect(RegExp(r'[a-z]').hasMatch(pw), isTrue);
      expect(RegExp(r'[0-9]').hasMatch(pw), isTrue);
      expect(pw.length, 16);
    }
  });
}
