import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Derives a 256-bit AES key from the user's master password using Argon2id.
///
/// Argon2id is the modern, memory-hard KDF recommended by OWASP for password
/// storage. We pin parameters in code so a stored vault is portable across
/// versions; bumping params requires a re-key migration.
///
/// The derived key never touches disk in plaintext — it lives only in memory
/// while the vault is unlocked.
class KeyDerivation {
  const KeyDerivation();

  // Argon2id parameters. We deliberately sit *above* the OWASP floor
  // (m=19 MiB,t=2 or m=46 MiB,t=1) because the vault is the prime offline
  // brute-force target and the in-app BruteforceGuard does nothing for an
  // attacker working on a copied vault file — all of that resistance lives
  // here. Memory-hardness is the dominant cost factor for Argon2id, so we
  // raise memory first, then iterations.
  //
  // NOTE: the `cryptography` package runs Argon2id in pure Dart. These values
  // target ~1–2s on a mid-tier phone; if you swap in `cryptography_flutter`
  // for a native-backed implementation you can raise them further. Changing
  // any of these invalidates existing vaults (the derived key changes) and
  // requires a re-key migration — safe to do pre-release only.
  static const int _memoryKb = 47 * 1024;
  static const int _iterations = 3;
  static const int _parallelism = 1;
  static const int _keyLengthBytes = 32;
  static const int saltLengthBytes = 16;

  Future<SecretKey> deriveKey({
    required String masterPassword,
    required Uint8List salt,
  }) async {
    // Use a real check, not `assert` — asserts are stripped from release
    // builds, and a wrong-length salt must never silently derive a key.
    if (salt.length != saltLengthBytes) {
      throw ArgumentError('salt must be $saltLengthBytes bytes, got ${salt.length}');
    }
    final algorithm = Argon2id(
      memory: _memoryKb,
      parallelism: _parallelism,
      iterations: _iterations,
      hashLength: _keyLengthBytes,
    );
    return algorithm.deriveKeyFromPassword(
      password: masterPassword,
      nonce: salt,
    );
  }
}
