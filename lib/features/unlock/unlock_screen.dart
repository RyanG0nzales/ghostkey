import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/crypto/vault_cipher.dart';
import '../../core/security/biometric_key_wrapper.dart';
import '../../core/security/bruteforce_guard.dart';
import '../../core/security/developer_mode_detector.dart';
import '../../data/repositories/vault_repository.dart';
import '../../widgets/brand_mark.dart';
import '../../widgets/chrome.dart';

class UnlockScreen extends ConsumerStatefulWidget {
  const UnlockScreen({super.key});

  @override
  ConsumerState<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends ConsumerState<UnlockScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _rooted = false;
  bool _biometricsAvailable = false;
  DeveloperModeState _devMode = const DeveloperModeState.safe();
  BruteforceState _bf = const BruteforceState(failures: 0, lockedUntil: null);
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onReady());
  }

  Future<void> _onReady() async {
    final rooted = await ref.read(rootDetectionProvider).isCompromised();
    final dev = await ref.read(developerModeDetectorProvider).read();
    final bf = await ref.read(bruteforceGuardProvider).read();
    final bioAvail = await ref.read(biometricServiceProvider).isAvailable();
    final bioOn = ref.read(settingsProvider).biometricsEnabled;
    final wrapped = await ref
        .read(secureStoreProvider)
        .readBiometricWrappedKey();
    if (!mounted) return;
    setState(() {
      _rooted = rooted;
      _devMode = dev;
      _bf = bf;
      _biometricsAvailable = bioAvail && bioOn && wrapped != null;
    });
    _ensureCountdownTimer();
    if (_biometricsAvailable && !_bf.isLocked) {
      _unlockWithBiometric();
    }
  }

  void _ensureCountdownTimer() {
    _tick?.cancel();
    if (!_bf.isLocked) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (!_bf.isLocked) {
        t.cancel();
        _refreshBruteforceState();
        return;
      }
      setState(() {});
    });
  }

  Future<void> _refreshBruteforceState() async {
    final bf = await ref.read(bruteforceGuardProvider).read();
    if (!mounted) return;
    setState(() => _bf = bf);
  }

  Future<void> _unlockWithPassword() async {
    if (_password.text.isEmpty || _bf.isLocked) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = ref.read(secureStoreProvider);
      final salt = await store.readSalt();
      final verifier = await store.readVerifier();
      if (salt == null || verifier == null) {
        throw StateError('Vault metadata missing');
      }
      final key = await ref
          .read(keyDerivationProvider)
          .deriveKey(masterPassword: _password.text, salt: salt);
      final cipher = VaultCipher(key);
      final ok = await cipher.decryptString(verifier);
      if (ok != 'GHOSTKEY_OK_v1') throw StateError('verifier mismatch');
      await ref.read(bruteforceGuardProvider).reset();
      final box = await VaultRepository.openBox();
      ref.read(vaultSessionProvider.notifier).state = VaultSession(
        cipher: cipher,
        repository: VaultRepository(cipher, box),
      );
      // Arm biometric unlock by wrapping the key under the hardware key. This
      // uses the public key (no prompt) and must NOT be able to fail an
      // otherwise-correct password unlock, so it's isolated in its own guard.
      final settings = ref.read(settingsProvider);
      if (settings.biometricsEnabled) {
        try {
          final wrapper = ref.read(biometricKeyWrapperProvider);
          await store.writeBiometricWrappedKey(
            await exportKeyForBiometric(wrapper, key),
          );
        } catch (_) {
          // Hardware key unavailable on this device — leave biometrics
          // un-armed rather than blocking the unlock.
          await store.clearBiometricWrappedKey();
        }
      }
      if (mounted) context.go(AppRoutes.vault);
    } catch (_) {
      final next = await ref.read(bruteforceGuardProvider).recordFailure();
      if (!mounted) return;
      setState(() {
        _bf = next;
        _password.clear();
        _error = next.isLocked
            ? null
            : 'incorrect master password. ${_attemptsLeftHint(next)}';
      });
      _ensureCountdownTimer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlockWithBiometric() async {
    if (_bf.isLocked) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = ref.read(secureStoreProvider);
      final wrapped = await store.readBiometricWrappedKey();
      if (wrapped == null) throw StateError('No wrapped key');
      // Unwrapping the key IS the biometric gate: the OS only releases the
      // hardware private key after a successful biometric, so there's no
      // separate local_auth prompt to bypass.
      final wrapper = ref.read(biometricKeyWrapperProvider);
      final key = await importKeyFromBiometric(wrapper, wrapped);
      final cipher = VaultCipher(key);
      final verifier = await store.readVerifier();
      if (verifier == null) throw StateError('Verifier missing');
      final probe = await cipher.decryptString(verifier);
      if (probe != 'GHOSTKEY_OK_v1') throw StateError('verifier mismatch');
      await ref.read(bruteforceGuardProvider).reset();
      final box = await VaultRepository.openBox();
      ref.read(vaultSessionProvider.notifier).state = VaultSession(
        cipher: cipher,
        repository: VaultRepository(cipher, box),
      );
      if (mounted) context.go(AppRoutes.vault);
    } on BiometricKeyException catch (e) {
      // If the hardware key was invalidated (e.g. fingerprints changed), drop
      // the now-unusable wrapped key so the user re-arms via password.
      if (e.invalidated) {
        await ref.read(secureStoreProvider).clearBiometricWrappedKey();
        if (mounted) setState(() => _biometricsAvailable = false);
      }
      if (mounted) setState(() => _error = 'biometric unlock failed.');
    } catch (_) {
      if (mounted) setState(() => _error = 'biometric unlock failed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _attemptsLeftHint(BruteforceState state) {
    final f = state.failures;
    final nextAt = f < 3
        ? 3
        : f < 5
        ? 5
        : f < 7
        ? 7
        : f < 10
        ? 10
        : f < 15
        ? 15
        : null;
    if (nextAt == null) return '';
    final left = nextAt - f;
    return left <= 0
        ? ''
        : '$left attempt${left == 1 ? '' : 's'} until lockout.';
  }

  @override
  void dispose() {
    _tick?.cancel();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locked = _bf.isLocked;
    return Scaffold(
      body: AmbientBackground(
        child: SafeArea(
          // Scroll-safe: short screens / on-screen keyboard scroll instead of
          // overflowing; tall screens keep the Spacer so the buttons stay
          // pinned to the bottom.
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            const BrandMark(size: 36, containmentRing: false),
                            const SizedBox(width: 12),
                            Text(
                              'GHOSTKEY',
                              style: AppTheme.mono(
                                size: 12,
                                color: Theme.of(context).colorScheme.onSurface,
                                letterSpacing: 4.0,
                              ),
                            ),
                            const Spacer(),
                          ],
                        ),
                        const SizedBox(height: 56),
                        if (locked) _LockoutHero(state: _bf) else _UnlockHero(),
                        const SizedBox(height: 24),
                        if (_rooted)
                          _WarningRow(
                            text:
                                'rooted device — other apps may inspect ghostkey memory.',
                          ),
                        if (_devMode.anyEnabled)
                          _WarningRow(
                            text: _devMode.adbEnabled
                                ? 'usb debugging is on — disable adb before unlocking.'
                                : 'developer options are on — consider turning them off.',
                          ),
                        const Asterism(),
                        TextField(
                          controller: _password,
                          obscureText: true,
                          autofocus: !locked,
                          enabled: !locked,
                          onSubmitted: (_) => _unlockWithPassword(),
                          style: AppTheme.mono(
                            size: 16,
                            color: Theme.of(context).colorScheme.onSurface,
                            letterSpacing: 1.5,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'MASTER PASSWORD',
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            '— $_error',
                            style: AppTheme.mono(
                              size: 12,
                              color: Theme.of(context).colorScheme.error,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                        const Spacer(),
                        if (_biometricsAvailable)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: OutlinedButton.icon(
                              onPressed: (_busy || locked)
                                  ? null
                                  : _unlockWithBiometric,
                              icon: const Icon(Icons.fingerprint, size: 20),
                              label: const Text('USE BIOMETRICS'),
                            ),
                          ),
                        FilledButton(
                          onPressed: (_busy || locked)
                              ? null
                              : _unlockWithPassword,
                          child: _busy
                              ? SizedBox(
                                  height: 22,
                                  width: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimary,
                                  ),
                                )
                              : Text(locked ? 'LOCKED OUT' : 'ACCESS VAULT'),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UnlockHero extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final headline = Theme.of(
      context,
    ).textTheme.displayMedium!.copyWith(fontSize: 56, height: 1.0);

    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 800),
      tween: Tween(begin: 0.0, end: 1.0),
      curve: Curves.easeOut,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - value)),
            child: child,
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            text: TextSpan(
              style: headline,
              children: [
                const TextSpan(text: 'ghosts leave\nno '),
                WidgetSpan(
                  child: ShaderMask(
                    shaderCallback: (bounds) => LinearGradient(
                      colors: [
                        Theme.of(context).colorScheme.primary,
                        Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.3),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ).createShader(bounds),
                    child: Text(
                      'trace',
                      style: headline.copyWith(
                        fontStyle: FontStyle.italic,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const TextSpan(text: '.'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Your secrets are encrypted with industrial-grade silence. '
            'No backdoors, no master keys, no recovery.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(height: 1.5, letterSpacing: 0.2),
          ),
        ],
      ),
    );
  }
}

class _LockoutHero extends StatelessWidget {
  const _LockoutHero({required this.state});
  final BruteforceState state;

  @override
  Widget build(BuildContext context) {
    final remaining = state.remaining;
    final headline = Theme.of(context).textTheme.displayMedium!.copyWith(
      fontSize: 44,
      height: 1.0,
      fontStyle: FontStyle.italic,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('lockout in effect.', style: headline),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            border: Border.all(
              color: Theme.of(context).colorScheme.error.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  _format(remaining),
                  style: AppTheme.mono(
                    size: 44,
                    weight: FontWeight.w300,
                    color: Theme.of(context).colorScheme.error,
                    letterSpacing: 2,
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MetaLine('failures', color: AppPalette.textMuted),
                  const SizedBox(height: 4),
                  Text(
                    state.failures.toString().padLeft(2, '0'),
                    style: AppTheme.mono(
                      size: 24,
                      color: Theme.of(context).colorScheme.onSurface,
                      letterSpacing: 1.5,
                      weight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _format(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    if (d.inHours >= 1) {
      return '${d.inHours}h ${two(d.inMinutes % 60)}m';
    }
    if (d.inMinutes >= 1) {
      return '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
    }
    return '00:${two(d.inSeconds)}';
  }
}

class _WarningRow extends StatelessWidget {
  const _WarningRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.warning_amber_rounded,
              color: Theme.of(context).colorScheme.error,
              size: 14,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTheme.mono(
                size: 11,
                color: Theme.of(context).colorScheme.error,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
