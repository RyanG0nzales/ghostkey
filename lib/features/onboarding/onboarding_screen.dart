import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/crypto/vault_cipher.dart';
import '../../data/repositories/vault_repository.dart';
import '../../widgets/chrome.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? _validate() {
    if (_password.text.length < 12) {
      return 'minimum 12 characters — twelve weak characters beat eight strong ones.';
    }
    if (_password.text != _confirm.text) {
      return 'the two passwords do not match.';
    }
    return null;
  }

  Future<void> _create() async {
    final err = _validate();
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = ref.read(secureStoreProvider);
      final kdf = ref.read(keyDerivationProvider);
      final salt = await store.readOrCreateSalt();
      final key = await kdf.deriveKey(
        masterPassword: _password.text,
        salt: salt,
      );
      final cipher = VaultCipher(key);
      final verifier = await cipher.encryptString('GHOSTKEY_OK_v1');
      await store.writeVerifier(verifier);
      await ref.read(bruteforceGuardProvider).reset();
      final box = await VaultRepository.openBox();
      ref.read(vaultSessionProvider.notifier).state = VaultSession(
        cipher: cipher,
        repository: VaultRepository(cipher, box),
      );
      if (mounted) context.go(AppRoutes.vault);
    } catch (_) {
      setState(() => _error = 'could not initialize the vault.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AmbientBackground(
        child: SafeArea(
          // Scroll-safe: on short screens (or when the keyboard is up) the
          // content scrolls instead of overflowing; on tall screens the
          // minHeight + IntrinsicHeight keep the Spacer working so the button
          // stays pinned to the bottom.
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
                        const SizedBox(height: 28),
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                'assets/images/app_icon.png',
                                width: 48,
                                height: 48,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'GHOSTKEY',
                              style: AppTheme.mono(
                                size: 13,
                                color: Theme.of(context).colorScheme.onSurface,
                                letterSpacing: 4.0,
                                weight: FontWeight.w500,
                              ),
                            ),
                            const Spacer(),
                            const MetaLine('init · 01/03'),
                          ],
                        ),
                        const SizedBox(height: 56),
                        RichText(
                          text: TextSpan(
                            style: _headlineStyle(context),
                            children: const [
                              TextSpan(text: 'a vault\nthat answers\nto '),
                              TextSpan(
                                text: 'no one',
                                style: TextStyle(
                                  fontStyle: FontStyle.italic,
                                  color: AppPalette.phosphor,
                                ),
                              ),
                              TextSpan(text: '.'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Choose a master password. We never store it. If you forget '
                          'it, the data is mathematically gone — that is the point.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const Asterism(),
                        _LabelledField(
                          label: 'master password',
                          controller: _password,
                          autofocus: true,
                        ),
                        const SizedBox(height: 14),
                        _LabelledField(label: 'confirm', controller: _confirm),
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            '— $_error',
                            style: AppTheme.mono(
                              size: 12,
                              color: AppPalette.ember,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                        const Spacer(),
                        FilledButton(
                          onPressed: _busy ? null : _create,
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
                              : const Text('SEAL VAULT'),
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: MetaLine(
                            'argon2id · aes-256-gcm · on-device only',
                          ),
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

/// Local helper — pulls the display headline style out so we can apply rich
/// formatting (italic phosphor accent on the punchline word).
TextStyle _headlineStyle(BuildContext context) {
  return Theme.of(
    context,
  ).textTheme.displayMedium!.copyWith(fontSize: 56, height: 1.0);
}

class _LabelledField extends StatelessWidget {
  const _LabelledField({
    required this.label,
    required this.controller,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: true,
      autofocus: autofocus,
      style: AppTheme.mono(
        size: 16,
        color: Theme.of(context).colorScheme.onSurface,
        letterSpacing: 1.5,
      ),
      decoration: InputDecoration(labelText: label.toUpperCase()),
    );
  }
}
