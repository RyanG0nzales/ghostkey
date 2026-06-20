import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persistent brute-force protection for the unlock flow.
///
/// State (failure count + lockout deadline) lives in `flutter_secure_storage`
/// so it survives an app kill or reboot — otherwise an attacker could just
/// force-stop the app between attempts.
///
/// Lockouts grow exponentially:
///   <  3 failures → no lockout
///   3–4         → 30 s
///   5–6         → 2 min
///   7–9         → 15 min
///   10–14       → 1 hour
///   15+         → 24 hours
///
/// We never auto-wipe the vault — that's a foot-gun. The user can wipe
/// manually from Settings.
class BruteforceGuard {
  BruteforceGuard({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  static const _kFailures = 'gk.bf.failures.v1';
  static const _kLockedUntil = 'gk.bf.locked_until.v1';

  Future<BruteforceState> read() async {
    final fStr = await _storage.read(key: _kFailures);
    final uStr = await _storage.read(key: _kLockedUntil);
    final failures = int.tryParse(fStr ?? '') ?? 0;
    final until = uStr == null ? null : DateTime.tryParse(uStr);
    return BruteforceState(failures: failures, lockedUntil: until);
  }

  /// Records a failed unlock attempt and returns the new state (with the
  /// lockout deadline applied).
  Future<BruteforceState> recordFailure() async {
    final current = await read();
    final failures = current.failures + 1;
    final lockout = _lockoutFor(failures);
    final until =
        lockout == null ? null : DateTime.now().add(lockout);
    await _storage.write(key: _kFailures, value: failures.toString());
    if (until != null) {
      await _storage.write(
          key: _kLockedUntil, value: until.toIso8601String());
    } else {
      await _storage.delete(key: _kLockedUntil);
    }
    return BruteforceState(failures: failures, lockedUntil: until);
  }

  /// Called on a successful unlock — clears all rate-limit state.
  Future<void> reset() async {
    await _storage.delete(key: _kFailures);
    await _storage.delete(key: _kLockedUntil);
  }

  Duration? _lockoutFor(int failures) {
    if (failures < 3) return null;
    if (failures < 5) return const Duration(seconds: 30);
    if (failures < 7) return const Duration(minutes: 2);
    if (failures < 10) return const Duration(minutes: 15);
    if (failures < 15) return const Duration(hours: 1);
    return const Duration(hours: 24);
  }
}

class BruteforceState {
  const BruteforceState({required this.failures, required this.lockedUntil});

  final int failures;
  final DateTime? lockedUntil;

  bool get isLocked {
    final until = lockedUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  Duration get remaining {
    final until = lockedUntil;
    if (until == null) return Duration.zero;
    final left = until.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }
}
