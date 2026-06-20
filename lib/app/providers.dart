import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/crypto/key_derivation.dart';
import '../core/crypto/secure_key_store.dart';
import '../core/crypto/vault_cipher.dart';
import '../core/security/biometric_key_wrapper.dart';
import '../core/security/biometric_service.dart';
import '../core/security/bruteforce_guard.dart';
import '../core/security/clipboard_guard.dart';
import '../core/security/developer_mode_detector.dart';
import '../core/security/root_detection.dart';
import '../data/models/vault_entry.dart';
import '../data/repositories/vault_repository.dart';
import '../data/services/breach_check_service.dart';
import '../data/services/password_generator.dart';

// ----- singletons -----
final secureStoreProvider = Provider<SecureKeyStore>((_) => SecureKeyStore());
final keyDerivationProvider = Provider<KeyDerivation>(
  (_) => const KeyDerivation(),
);
final biometricServiceProvider = Provider<BiometricService>(
  (_) => BiometricService(),
);
final biometricKeyWrapperProvider = Provider<BiometricKeyWrapper>(
  (_) => const BiometricKeyWrapper(),
);
final rootDetectionProvider = Provider<RootDetection>(
  (_) => const RootDetection(),
);
final clipboardGuardProvider = Provider<ClipboardGuard>(
  (_) => ClipboardGuard(),
);
final bruteforceGuardProvider = Provider<BruteforceGuard>(
  (_) => BruteforceGuard(),
);
final developerModeDetectorProvider = Provider<DeveloperModeDetector>(
  (_) => const DeveloperModeDetector(),
);
final passwordGeneratorProvider = Provider<PasswordGenerator>(
  (_) => PasswordGenerator(),
);
final breachCheckServiceProvider = Provider<BreachCheckService>(
  (_) => BreachCheckService(),
);

// ----- session -----
/// Holds the unlocked vault key + cipher in memory only. When the user locks
/// the app (or auto-lock fires), this becomes null and all derived state
/// drops with it.
class VaultSession {
  VaultSession({required this.cipher, required this.repository});
  final VaultCipher cipher;
  final VaultRepository repository;
}

final vaultSessionProvider = StateProvider<VaultSession?>((_) => null);

/// True after onboarding has produced a salt + verifier.
final hasVaultProvider = FutureProvider<bool>((ref) async {
  final store = ref.read(secureStoreProvider);
  return store.hasVault();
});

// ----- entries -----
/// Live list of decrypted entries. Re-reads on `ref.invalidate(entriesProvider)`.
final entriesProvider = FutureProvider<List<VaultEntry>>((ref) async {
  final session = ref.watch(vaultSessionProvider);
  if (session == null) return const [];
  return session.repository.readAll();
});

/// Search query for the vault list. Empty string = no filter.
final searchQueryProvider = StateProvider<String>((_) => '');

/// Active category filter. Null = all.
final categoryFilterProvider = StateProvider<String?>((_) => null);

/// Filtered + searched view of [entriesProvider].
final filteredEntriesProvider = Provider<AsyncValue<List<VaultEntry>>>((ref) {
  final all = ref.watch(entriesProvider);
  final q = ref.watch(searchQueryProvider).trim().toLowerCase();
  final cat = ref.watch(categoryFilterProvider);
  return all.whenData((entries) {
    Iterable<VaultEntry> out = entries;
    if (cat != null) {
      out = out.where((e) => e.category == cat);
    }
    if (q.isNotEmpty) {
      out = out.where((e) {
        final hay = '${e.title} ${e.url} ${e.username}'.toLowerCase();
        return _fuzzyMatch(hay, q);
      });
    }
    return out.toList();
  });
});

/// Cheap subsequence-based fuzzy match: every char of needle must appear in
/// haystack in order. Good enough for "fb" → "Facebook".
bool _fuzzyMatch(String haystack, String needle) {
  var i = 0;
  for (final c in needle.split('')) {
    final found = haystack.indexOf(c, i);
    if (found < 0) return false;
    i = found + 1;
  }
  return true;
}

// ----- settings -----
class AppSettings {
  const AppSettings({
    required this.autoLockSeconds,
    required this.biometricsEnabled,
    required this.themeMode,
    required this.developerName,
  });

  final int autoLockSeconds;
  final bool biometricsEnabled;
  final ThemeMode themeMode;
  final String developerName;

  AppSettings copyWith({
    int? autoLockSeconds,
    bool? biometricsEnabled,
    ThemeMode? themeMode,
    String? developerName,
  }) {
    return AppSettings(
      autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
      biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
      themeMode: themeMode ?? this.themeMode,
      developerName: developerName ?? this.developerName,
    );
  }
}

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._store, this._biometricKey)
    : super(
        const AppSettings(
          autoLockSeconds: 60,
          biometricsEnabled: false,
          themeMode: ThemeMode.system,
          developerName: 'Ryan Gonzales',
        ),
      ) {
    _load();
  }

  final SecureKeyStore _store;
  final BiometricKeyWrapper _biometricKey;

  Future<void> _load() async {
    final auto = await _store.readAutoLockSeconds();
    final bio = await _store.readBiometricsEnabled();
    final tm = _parseTheme(await _store.readThemeMode());
    final name = await _store.readDeveloperName();
    state = state.copyWith(
      autoLockSeconds: auto,
      biometricsEnabled: bio,
      themeMode: tm,
      // Fall back to the constructor default when nothing is stored, instead
      // of silently overriding whatever setDeveloperName() previously wrote.
      developerName: (name == null || name.isEmpty) ? null : name,
    );
  }

  Future<void> setAutoLockSeconds(int s) async {
    await _store.writeAutoLockSeconds(s);
    state = state.copyWith(autoLockSeconds: s);
  }

  Future<void> setBiometricsEnabled(bool v) async {
    await _store.writeBiometricsEnabled(v);
    if (!v) {
      await _store.clearBiometricWrappedKey();
      // Destroy the hardware key too, so no biometric-gated key material is
      // left behind once the feature is off.
      await _biometricKey.clear();
    }
    state = state.copyWith(biometricsEnabled: v);
  }

  Future<void> setThemeMode(ThemeMode m) async {
    await _store.writeThemeMode(m.name);
    state = state.copyWith(themeMode: m);
  }

  Future<void> setDeveloperName(String name) async {
    await _store.writeDeveloperName(name);
    state = state.copyWith(developerName: name);
  }

  ThemeMode _parseTheme(String? s) {
    switch (s) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }
}

final settingsProvider = StateNotifierProvider<SettingsController, AppSettings>(
  (ref) => SettingsController(
    ref.read(secureStoreProvider),
    ref.read(biometricKeyWrapperProvider),
  ),
);

// ----- helpers exposed to controllers -----
/// Wraps a [SecretKey] for biometric unlock. The raw key bytes are encrypted
/// under a hardware-backed key (Android Keystore RSA / iOS Secure Enclave EC)
/// whose private half is gated by the device biometric. Encryption uses the
/// public half, so this needs no biometric prompt and can run silently during
/// a normal password unlock. The returned blob is only useful to someone who
/// can produce a live biometric on this device.
Future<String> exportKeyForBiometric(
  BiometricKeyWrapper wrapper,
  SecretKey key,
) async {
  final bytes = await key.extractBytes();
  return wrapper.wrap(Uint8List.fromList(bytes));
}

/// Unwraps a blob produced by [exportKeyForBiometric]. Triggers the platform
/// biometric prompt; throws [BiometricKeyException] on cancel/failure or if the
/// hardware key was invalidated by a biometric-enrollment change.
Future<SecretKey> importKeyFromBiometric(
  BiometricKeyWrapper wrapper,
  String wrapped,
) async {
  final bytes = await wrapper.unwrap(wrapped);
  return SecretKey(bytes);
}
