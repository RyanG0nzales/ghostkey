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
import '../features/lan/lan_cert_store.dart';
import '../features/lan/lan_server.dart';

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


// ----- LAN Access -----

final _lanCertStoreProvider = Provider<LanCertStore>((_) => LanCertStore());

/// Manages the lifecycle of the LAN HTTPS server.
///
/// Listens to [vaultSessionProvider]:
///  - When the session becomes null (vault locked, auto-lock, app backgrounded)
///    the LAN session token is immediately invalidated. The HTTPS server keeps
///    running so the browser shows the unlock form without a connection error.
///  - When the session becomes non-null again (vault re-unlocked on the phone)
///    the repository reference is updated so the browser can re-authenticate.
final lanServerProvider =
    StateNotifierProvider<LanServerNotifier, LanServerState>(
  (ref) {
    final notifier = LanServerNotifier(
      ref,
      bruteforceGuard: ref.read(bruteforceGuardProvider),
      certStore: ref.read(_lanCertStoreProvider),
    );
    ref.listen<VaultSession?>(vaultSessionProvider, (_, session) {
      if (session == null) {
        notifier._onVaultLocked();
      } else {
        notifier._onVaultUnlocked(session);
      }
    });
    return notifier;
  },
);

class LanServerNotifier extends StateNotifier<LanServerState> {
  LanServerNotifier(
    this._ref, {
    required BruteforceGuard bruteforceGuard,
    required LanCertStore certStore,
  }) : super(const LanServerState.stopped()) {
    _server = LanServer(
      bruteforceGuard: bruteforceGuard,
      certStore: certStore,
      onVerifyPassword: _verifyPassword,
    );
  }

  final Ref _ref;
  late final LanServer _server;

  /// Starts the HTTPS server. The vault must be unlocked first.
  Future<void> start() async {
    final session = _ref.read(vaultSessionProvider);
    if (session == null) {
      state = const LanServerState(
        status: LanServerStatus.error,
        error: 'Vault must be unlocked before starting LAN Access.',
      );
      return;
    }
    state = const LanServerState(status: LanServerStatus.starting);
    final nextState = await _server.start(session.repository);
    state = nextState;
  }

  Future<void> stop() async {
    await _server.stop();
    state = const LanServerState.stopped();
  }

  /// Verifies [password] using the same Argon2id + verifier mechanism as the
  /// app's own unlock flow. Called by [LanServer] during /api/unlock.
  /// The password value is never logged.
  Future<bool> _verifyPassword(String password) async {
    final store = _ref.read(secureStoreProvider);
    final salt = await store.readSalt();
    final verifier = await store.readVerifier();
    if (salt == null || verifier == null) return false;
    try {
      final key = await _ref
          .read(keyDerivationProvider)
          .deriveKey(masterPassword: password, salt: salt);
      final cipher = VaultCipher(key);
      final result = await cipher.decryptString(verifier);
      return result == 'GHOSTKEY_OK_v1';
    } catch (_) {
      return false;
    }
  }

  /// Called when the vault locks. Invalidates the LAN session immediately;
  /// the HTTPS server keeps running so the browser can re-authenticate.
  void _onVaultLocked() {
    _server.onVaultLocked();
    if (state.status == LanServerStatus.running) {
      // Re-emit same running state so the UI knows a session is now required.
      state = LanServerState(
        status: LanServerStatus.running,
        address: state.address,
        port: state.port,
        fingerprint: state.fingerprint,
      );
    }
  }

  /// Called when the vault is re-unlocked. Updates the repository reference
  /// so the browser can authenticate and read entries again.
  void _onVaultUnlocked(VaultSession session) {
    _server.onVaultUnlocked(session.repository);
  }
}
