import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/crypto/key_derivation.dart';
import '../../core/crypto/vault_cipher.dart';
import '../../data/services/import_export_service.dart';
import '../../widgets/chrome.dart' as chrome;
import '../lan/lan_access_tile.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const _autoLockChoices = <int>[15, 30, 60, 120, 300, 600];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final session = ref.watch(vaultSessionProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'SETTINGS',
          style: AppTheme.mono(
            size: 12,
            color: Theme.of(context).textTheme.bodyLarge?.color,
            letterSpacing: 3.0,
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          children: [
            const chrome.SectionLabel('vault'),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Auto-lock'),
              subtitle: Text(
                _describeSeconds(settings.autoLockSeconds),
                style: AppTheme.mono(
                  size: 11,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                  letterSpacing: 1.4,
                ),
              ),
              onTap: () async {
                final picked = await showModalBottomSheet<int>(
                  context: context,
                  builder: (_) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final s in _autoLockChoices)
                          ListTile(
                            title: Text(_describeSeconds(s)),
                            trailing: settings.autoLockSeconds == s
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () => Navigator.pop(context, s),
                          ),
                      ],
                    ),
                  ),
                );
                if (picked != null) {
                  await ref
                      .read(settingsProvider.notifier)
                      .setAutoLockSeconds(picked);
                }
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Unlock with biometrics'),
              subtitle: const Text(
                'Bound to this device. Lock once and unlock with your '
                'password to arm.',
              ),
              value: settings.biometricsEnabled,
              onChanged: (v) async {
                await ref
                    .read(settingsProvider.notifier)
                    .setBiometricsEnabled(v);
              },
            ),
            ListTile(
              leading: const Icon(Icons.password),
              title: const Text('Change master password'),
              enabled: session != null,
              onTap: session == null
                  ? null
                  : () => _showChangeMasterPassword(context, ref),
            ),
            const chrome.SectionLabel('backup'),
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Export encrypted vault'),
              subtitle: const Text(
                'Copies an AES-encrypted blob to your clipboard. Save it somewhere safe.',
              ),
              enabled: session != null,
              onTap: session == null
                  ? null
                  : () => _exportEncrypted(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Import encrypted export'),
              subtitle: const Text('Paste a blob exported from GhostKey.'),
              enabled: session != null,
              onTap: session == null
                  ? null
                  : () => _importEncrypted(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.table_chart_outlined),
              title: const Text('Import from CSV'),
              subtitle: const Text(
                'Map columns from a CSV exported by another manager.',
              ),
              enabled: session != null,
              onTap: session == null ? null : () => _importCsv(context, ref),
            ),
            const chrome.SectionLabel('lan access'),
            const LanAccessTile(),
            const chrome.SectionLabel('danger'),            ListTile(
              leading: Icon(
                Icons.delete_forever_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                'Wipe everything',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              subtitle: const Text(
                'Erases the vault and all keys from this device.',
              ),
              onTap: () => _wipe(context, ref),
            ),
            const chrome.SectionLabel('appearance'),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('Theme'),
              subtitle: Text(
                settings.themeMode.name.toUpperCase(),
                style: AppTheme.mono(
                  size: 11,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                  letterSpacing: 1.4,
                ),
              ),
              onTap: () async {
                final picked = await showModalBottomSheet<ThemeMode>(
                  context: context,
                  builder: (_) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final m in ThemeMode.values)
                          ListTile(
                            title: Text(m.name.toUpperCase()),
                            trailing: settings.themeMode == m
                                ? const Icon(Icons.check)
                                : null,
                            onTap: () => Navigator.pop(context, m),
                          ),
                      ],
                    ),
                  ),
                );
                if (picked != null) {
                  await ref
                      .read(settingsProvider.notifier)
                      .setThemeMode(picked);
                }
              },
            ),
            const chrome.SectionLabel('about'),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Developer'),
              subtitle: Text(
                settings.developerName,
                style: AppTheme.mono(
                  size: 11,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                  letterSpacing: 1.4,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Version'),
              subtitle: Text(
                '1.0.2',
                style: AppTheme.mono(
                  size: 11,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                  letterSpacing: 1.4,
                ),
              ),
            ),
            const chrome.SectionLabel('legal'),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Privacy Policy'),
              onTap: () => _showPrivacyPolicy(context),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Terms of Service'),
              onTap: () => _showTerms(context),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  String _describeSeconds(int s) {
    if (s < 60) return '$s seconds';
    final m = s ~/ 60;
    return '$m minute${m == 1 ? '' : 's'}';
  }

  Future<void> _exportEncrypted(BuildContext context, WidgetRef ref) async {
    final session = ref.read(vaultSessionProvider);
    if (session == null) return;
    final entries = await ref.read(entriesProvider.future);
    final svc = ImportExportService(session.cipher);
    final blob = await svc.exportEncrypted(entries);
    // Route through ClipboardGuard so the export blob is auto-cleared after a
    // timeout, consistent with how passwords are copied elsewhere. The blob is
    // ciphertext, but there's no reason to leave it on a shared/synced
    // clipboard indefinitely. Give it a longer window so the user has time to
    // paste it into wherever they're storing the backup.
    await ref
        .read(clipboardGuardProvider)
        .copyEphemeral(blob, ttl: const Duration(minutes: 2));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Encrypted export copied to clipboard (clears in 2 min).',
          ),
        ),
      );
    }
  }

  Future<void> _importEncrypted(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste encrypted export'),
        content: TextField(
          controller: controller,
          maxLines: 6,
          decoration: const InputDecoration(hintText: 'base64 blob…'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok != true || controller.text.trim().isEmpty) return;
    final session = ref.read(vaultSessionProvider);
    if (session == null) return;
    try {
      final svc = ImportExportService(session.cipher);
      final imported = await svc.importEncrypted(controller.text.trim());
      for (final e in imported) {
        await session.repository.upsert(e);
      }
      ref.invalidate(entriesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported ${imported.length} entries.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not decrypt — wrong vault key?')),
        );
      }
    }
  }

  Future<void> _importCsv(BuildContext context, WidgetRef ref) async {
    final csvCtrl = TextEditingController();
    final pasted = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste CSV contents'),
        content: TextField(
          controller: csvCtrl,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'title,username,password,url,notes,category…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, csvCtrl.text),
            child: const Text('Next'),
          ),
        ],
      ),
    );
    if (pasted == null || pasted.trim().isEmpty) return;
    if (!context.mounted) return;

    // Map columns. Default to a common ordering; the user can change.
    final mapping = <String, int>{
      'title': 0,
      'username': 1,
      'password': 2,
      'url': 3,
      'notes': 4,
      'category': 5,
    };
    final saved = await showDialog<Map<String, int>?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Map columns'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final field in mapping.keys.toList())
                  Row(
                    children: [
                      Expanded(child: Text(field)),
                      SizedBox(
                        width: 80,
                        child: TextFormField(
                          initialValue: '${mapping[field]}',
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'col #'),
                          onChanged: (v) {
                            final n = int.tryParse(v);
                            if (n != null) mapping[field] = n;
                          },
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, mapping),
              child: const Text('Import'),
            ),
          ],
        ),
      ),
    );
    if (saved == null) return;
    final session = ref.read(vaultSessionProvider);
    if (session == null) return;
    try {
      final svc = ImportExportService(session.cipher);
      final entries = svc.importCsv(pasted, saved);
      for (final e in entries) {
        await session.repository.upsert(e);
      }
      ref.invalidate(entriesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported ${entries.length} entries.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not import: $e')));
      }
    }
  }

  Future<void> _showChangeMasterPassword(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Change master password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: current,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: next,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirm,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm new password',
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (next.text.length < 12) {
                  setState(() => error = 'New password must be ≥ 12 chars.');
                  return;
                }
                if (next.text != confirm.text) {
                  setState(() => error = 'New passwords do not match.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final store = ref.read(secureStoreProvider);
    final kdf = ref.read(keyDerivationProvider);
    final session = ref.read(vaultSessionProvider);
    if (session == null) return;

    // Verify current password matches by re-deriving and decrypting verifier.
    final salt = await store.readSalt();
    final verifier = await store.readVerifier();
    if (salt == null || verifier == null) return;
    try {
      final probeKey = await kdf.deriveKey(
        masterPassword: current.text,
        salt: salt,
      );
      final probeOk = await VaultCipher(probeKey).decryptString(verifier);
      if (probeOk != 'GHOSTKEY_OK_v1') throw StateError('mismatch');
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Current password is incorrect.')),
        );
      }
      return;
    }

    // Rotate the salt, derive a new key, then re-encrypt every entry.
    // We rotate the salt explicitly (without wiping settings/biometric state)
    // by writing a fresh random salt over the existing one.
    final freshSalt = Uint8List.fromList(
      List<int>.generate(
        KeyDerivation.saltLengthBytes,
        (_) => Random.secure().nextInt(256),
      ),
    );
    await store.writeSalt(freshSalt);
    final newKey = await kdf.deriveKey(
      masterPassword: next.text,
      salt: freshSalt,
    );
    final newCipher = VaultCipher(newKey);
    await store.writeVerifier(await newCipher.encryptString('GHOSTKEY_OK_v1'));
    final newRepo = await session.repository.reencryptWith(newCipher);
    // Biometric wrapping (if any) is bound to the old key — invalidate it.
    await store.clearBiometricWrappedKey();
    ref.read(vaultSessionProvider.notifier).state = VaultSession(
      cipher: newCipher,
      repository: newRepo,
    );
    ref.invalidate(entriesProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Master password changed.')));
    }
  }

  Future<void> _wipe(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Wipe everything?'),
        content: const Text(
          'This deletes the vault, all keys, and all settings on this device. '
          'There is no undo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Wipe'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final session = ref.read(vaultSessionProvider);
    if (session != null) await session.repository.clear();
    await ref.read(secureStoreProvider).wipeEverything();
    // Also destroy the hardware-backed biometric key — wipeEverything() only
    // clears secure storage, not the Keystore/Secure Enclave key.
    await ref.read(biometricKeyWrapperProvider).clear();
    ref.read(vaultSessionProvider.notifier).state = null;
    if (context.mounted) context.go(AppRoutes.onboarding);
  }

  void _showPrivacyPolicy(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Privacy Policy'),
        content: const SingleChildScrollView(
          child: Text(
            'GhostKey: Privacy First Architecture\n\n'
            '1. Data Sovereignty: Your vault data, including all passwords, notes, and metadata, is encrypted using your Master Password. We do not have access to your encryption keys, and therefore cannot decrypt or view your data.\n\n'
            '2. Zero Knowledge: GhostKey is a zero-knowledge application. No data is ever transmitted to our servers. All encryption and decryption happen locally on your device.\n\n'
            '3. Offline by Design: GhostKey operates entirely offline. It does not require an internet connection for its core functionality, ensuring that your data remains isolated from the network.\n\n'
            '4. Security Audits: We use industry-standard cryptographic libraries (AES-256-GCM, Argon2id) to ensure the highest level of security. We encourage technical users to review our security protocols.\n\n'
            '5. Telemetry & Tracking: We do not collect any telemetry, usage statistics, or tracking data. Your privacy is absolute.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showTerms(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Terms of Service'),
        content: const SingleChildScrollView(
          child: Text(
            'Terms and Conditions for GhostKey\n\n'
            '1. Acceptance: By accessing or using GhostKey, you agree to be bound by these terms. If you do not agree, you must not use the application.\n\n'
            '2. License: We grant you a personal, non-exclusive, non-transferable license to use GhostKey for your own personal, non-commercial purposes.\n\n'
            '3. Master Password Responsibility: You are solely responsible for the safety and security of your Master Password. If you lose your Master Password, your data will be permanently inaccessible. We cannot recover it for you.\n\n'
            '4. No Liability: To the maximum extent permitted by law, GhostKey and its developers shall not be liable for any indirect, incidental, special, or consequential damages resulting from the use or inability to use the application.\n\n'
            '5. Modification: We reserve the right to modify these terms at any time. Continued use of the application constitutes acceptance of the new terms.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
