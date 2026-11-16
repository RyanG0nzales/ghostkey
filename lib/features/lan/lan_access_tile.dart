import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import 'lan_server.dart';

/// Settings tile that lets the user start and stop LAN Access.
///
/// When running, displays the HTTPS URL and certificate fingerprint so the
/// user can verify them in the browser (TOFU).
class LanAccessTile extends ConsumerWidget {
  const LanAccessTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(lanServerProvider);
    final session = ref.watch(vaultSessionProvider);
    final isRunning = state.status == LanServerStatus.running;
    final isStarting = state.status == LanServerStatus.starting;
    final vaultLocked = session == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Main control tile ────────────────────────────────────────────
        ListTile(
          leading: Icon(
            isRunning ? Icons.wifi : Icons.wifi_off_outlined,
            color: isRunning
                ? Theme.of(context).colorScheme.primary
                : null,
          ),
          title: const Text('LAN Access'),
          subtitle: Text(
            isRunning
                ? 'Browser access active on local network'
                : vaultLocked
                    ? 'Unlock vault to enable LAN Access'
                    : 'Access your vault from a laptop browser',
            style: AppTheme.mono(
              size: 11,
              color: Theme.of(context).textTheme.bodySmall?.color,
              letterSpacing: 1.2,
            ),
          ),
          trailing: isStarting
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                )
              : Switch(
                  value: isRunning,
                  onChanged: vaultLocked
                      ? null
                      : (v) async {
                          if (v) {
                            await ref
                                .read(lanServerProvider.notifier)
                                .start();
                          } else {
                            await ref
                                .read(lanServerProvider.notifier)
                                .stop();
                          }
                        },
                ),
        ),

        // ── Error banner ─────────────────────────────────────────────────
        if (state.status == LanServerStatus.error)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 13,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.error ?? 'Unknown error',
                    style: AppTheme.mono(
                      size: 11,
                      color: Theme.of(context).colorScheme.error,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // ── Running: URL + fingerprint ────────────────────────────────────
        if (isRunning) ...[
          _InfoRow(
            label: 'address',
            value: state.httpsUrl,
            onTap: () => _copyToClipboard(context, state.httpsUrl),
            trailing: Icons.copy_outlined,
          ),
          if (state.fingerprint != null)
            _InfoRow(
              label: 'cert sha-256',
              value: state.fingerprint!,
              onTap: () =>
                  _copyToClipboard(context, state.fingerprint!),
              trailing: Icons.copy_outlined,
            ),

          // ── Security notice ───────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .error
                    .withValues(alpha: 0.07),
                border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .error
                      .withValues(alpha: 0.28),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.security_outlined,
                        size: 13,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'verify certificate before unlocking',
                        style: AppTheme.mono(
                          size: 11,
                          color: Theme.of(context).colorScheme.error,
                          letterSpacing: 0.8,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Open ${state.httpsUrl} in your browser. '
                    'Click the padlock → Certificate → SHA-256 fingerprint '
                    'and confirm it matches the value shown above. '
                    'Only enter your master password after verifying.',
                    style: AppTheme.mono(
                      size: 10,
                      color: Theme.of(context).colorScheme.error,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'LAN only · read-only · session expires in 15 min',
                    style: AppTheme.mono(
                      size: 10,
                      color: Theme.of(context)
                          .colorScheme
                          .error
                          .withValues(alpha: 0.7),
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  static void _copyToClipboard(BuildContext context, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '— copied',
          style: AppTheme.mono(size: 12),
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.onTap,
    required this.trailing,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final IconData trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).dividerColor,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      style: AppTheme.mono(
                        size: 10,
                        color: Theme.of(context).colorScheme.primary,
                        letterSpacing: 2.0,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      style: AppTheme.mono(
                        size: 11,
                        color: Theme.of(context).textTheme.bodyLarge?.color,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                trailing,
                size: 14,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
