import 'package:flutter/services.dart';

/// Wraps and unwraps the vault key using a **hardware-backed, biometric-gated**
/// asymmetric key:
///   - Android: an RSA key in the Android Keystore created with
///     `setUserAuthenticationRequired(true)`.
///   - iOS: an EC key in the Secure Enclave with a `.biometryCurrentSet`
///     access control.
///
/// The design is the same on both platforms: encryption uses the *public* key
/// and needs no biometric, so arming biometrics during a normal unlock is
/// seamless. Decryption uses the *private* key, which the OS will only release
/// to a live, successful biometric (Face ID / fingerprint) bound to the
/// current enrollment.
///
/// Crucially, this means the wrapped blob persisted in secure storage is
/// useless on its own: unlike the previous design (which stored the raw vault
/// key behind a Dart-side `local_auth` check), an attacker who can read secure
/// storage on a rooted/jailbroken device still cannot recover the vault key
/// without producing a live biometric on the device. The biometric prompt is
/// now a cryptographic requirement, not a UI gate.
///
/// All operations go through the existing `ghostkey/security` method channel.
class BiometricKeyWrapper {
  const BiometricKeyWrapper();

  static const MethodChannel _channel = MethodChannel('ghostkey/security');

  /// True when the device has a usable, hardware-backed biometric key facility.
  Future<bool> isAvailable() async {
    try {
      final ok = await _channel.invokeMethod<bool>('biometricKeyAvailable');
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Encrypts [keyBytes] with the hardware public key. No biometric prompt.
  /// Returns a base64 blob safe to store in secure storage.
  Future<String> wrap(Uint8List keyBytes) async {
    final wrapped = await _channel.invokeMethod<String>('wrapKey', {
      'key': keyBytes,
    });
    if (wrapped == null) {
      throw const BiometricKeyException('wrap returned null');
    }
    return wrapped;
  }

  /// Decrypts a blob produced by [wrap] using the hardware private key. This
  /// triggers the platform biometric prompt; throws [BiometricKeyException] if
  /// the user cancels/fails or the key was invalidated.
  Future<Uint8List> unwrap(String wrapped) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('unwrapKey', {
        'wrapped': wrapped,
      });
      if (bytes == null) {
        throw const BiometricKeyException('unwrap returned null');
      }
      return bytes;
    } on PlatformException catch (e) {
      throw BiometricKeyException(
        e.message ?? 'biometric unwrap failed',
        invalidated: e.code == 'key_invalidated',
      );
    }
  }

  /// Destroys the hardware key. Any previously wrapped blob becomes
  /// permanently unrecoverable.
  Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clearBiometricKey');
    } on PlatformException {
      // Best effort — nothing to recover if the key is already gone.
    } on MissingPluginException {
      // Channel not present (e.g. unit test host) — nothing to clear.
    }
  }
}

class BiometricKeyException implements Exception {
  const BiometricKeyException(this.message, {this.invalidated = false});

  final String message;

  /// True when the failure is because the hardware key was invalidated (e.g.
  /// the user added/removed a fingerprint). The caller should clear the
  /// wrapped key and require a password unlock to re-arm.
  final bool invalidated;

  @override
  String toString() => 'BiometricKeyException($message)';
}
