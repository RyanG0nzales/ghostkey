import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/models/vault_entry.dart';
import '../../widgets/chrome.dart';

class EntryDetailScreen extends ConsumerStatefulWidget {
  const EntryDetailScreen({super.key, required this.entryId});

  final String? entryId;

  @override
  ConsumerState<EntryDetailScreen> createState() => _EntryDetailScreenState();
}

class _EntryDetailScreenState extends ConsumerState<EntryDetailScreen> {
  final _title = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _url = TextEditingController();
  final _notes = TextEditingController();
  String _category = 'Other';
  bool _reveal = false;
  bool _busy = false;
  bool _loaded = false;
  int? _breachCount;
  bool _checkingBreach = false;
  VaultEntry? _existing;

  bool get _isNew => widget.entryId == null;

  @override
  void initState() {
    super.initState();
    if (!_isNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    } else {
      _loaded = true;
    }
  }

  Future<void> _load() async {
    final all = await ref.read(entriesProvider.future);
    final found = all
        .where((e) => e.id == widget.entryId)
        .cast<VaultEntry?>()
        .firstOrNull;
    if (found == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    _existing = found;
    _title.text = found.title;
    _username.text = found.username;
    _password.text = found.password;
    _url.text = found.url;
    _notes.text = found.notes;
    _category = found.category;
    if (mounted) setState(() => _loaded = true);
  }

  @override
  void dispose() {
    _title.dispose();
    _username.dispose();
    _password.dispose();
    _url.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _password.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('— title and password are required',
              style: AppTheme.mono(
                  size: 12, color: Theme.of(context).colorScheme.onSurface)),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final session = ref.read(vaultSessionProvider);
      if (session == null) return;
      final entry = (_existing ??
              VaultEntry(
                title: _title.text.trim(),
                username: _username.text.trim(),
                password: _password.text,
              ))
          .copyWith(
        title: _title.text.trim(),
        username: _username.text.trim(),
        password: _password.text,
        url: _url.text.trim(),
        notes: _notes.text,
        category: _category,
      );
      await session.repository.upsert(entry);
      ref.invalidate(entriesProvider);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (_existing == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('delete this entry?'),
        content: Text(
          'This cannot be undone. The encrypted blob will be erased from the vault.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final session = ref.read(vaultSessionProvider);
    if (session == null) return;
    await session.repository.delete(_existing!.id);
    ref.invalidate(entriesProvider);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _checkBreach() async {
    if (_password.text.isEmpty) return;
    setState(() => _checkingBreach = true);
    final count = await ref
        .read(breachCheckServiceProvider)
        .countBreaches(_password.text);
    if (mounted) {
      setState(() {
        _breachCount = count;
        _checkingBreach = false;
      });
    }
  }

  Future<void> _openGenerator() async {
    final result = await context.push<String>('/generator');
    if (result != null && result.isNotEmpty) {
      setState(() => _password.text = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return Scaffold(
        body: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'NEW · ENTRY' : 'EDIT · ENTRY',
            style: AppTheme.mono(
              size: 12,
              color: Theme.of(context).colorScheme.onSurface,
              letterSpacing: 3.0,
            )),
        actions: [
          if (!_isNew)
            IconButton(
              tooltip: 'delete',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const SectionLabel('identity'),
            _Field(
              label: 'title',
              controller: _title,
              autofocus: _isNew,
            ),
            const SizedBox(height: 12),
            _Field(
              label: 'username · email',
              controller: _username,
            ),
            const Asterism(),
            const SectionLabel('credential'),
            TextField(
              controller: _password,
              obscureText: !_reveal,
              style: AppTheme.mono(
                size: 16,
                color: Theme.of(context).colorScheme.onSurface,
                letterSpacing: 1.4,
              ),
              decoration: InputDecoration(
                labelText: 'PASSWORD',
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: _reveal ? 'hide' : 'reveal',
                      icon: Icon(
                          _reveal
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 18),
                      onPressed: () => setState(() => _reveal = !_reveal),
                    ),
                    IconButton(
                      tooltip: 'generate',
                      icon: const Icon(Icons.shuffle, size: 18),
                      onPressed: _openGenerator,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _checkingBreach ? null : _checkBreach,
              icon: _checkingBreach
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: Theme.of(context).textTheme.bodySmall?.color,
                      ),
                    )
                  : Icon(
                      _breachCount == null
                          ? Icons.health_and_safety_outlined
                          : (_breachCount == 0
                              ? Icons.verified_outlined
                              : Icons.warning_amber_rounded),
                      size: 18,
                      color: _breachCount == 0
                          ? Theme.of(context).colorScheme.primary
                          : (_breachCount != null && _breachCount! > 0
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).textTheme.bodySmall?.color),
                    ),
              label: Text(
                _breachCount == null
                    ? 'CHECK · HAVE I BEEN PWNED'
                    : _breachCount == 0
                        ? 'NOT FOUND IN BREACHES'
                        : 'SEEN $_breachCount × · CHANGE THIS',
              ),
            ),
            const Asterism(),
            const SectionLabel('classification'),
            _Field(label: 'url', controller: _url, keyboardType: TextInputType.url),
            const SizedBox(height: 12),
            _CategorySelect(
              value: _category,
              onChanged: (v) => setState(() => _category = v),
            ),
            const SizedBox(height: 16),
            const SectionLabel('annotations'),
            TextField(
              controller: _notes,
              maxLines: 5,
              style: Theme.of(context).textTheme.bodyMedium,
              decoration: const InputDecoration(
                labelText: 'NOTES',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : Text(_isNew ? 'COMMIT TO VAULT' : 'SAVE CHANGES'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.autofocus = false,
    this.keyboardType,
  });

  final String label;
  final TextEditingController controller;
  final bool autofocus;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: keyboardType,
      style: AppTheme.mono(
        size: 14,
        color: Theme.of(context).colorScheme.onSurface,
        letterSpacing: 0.4,
      ),
      decoration: InputDecoration(labelText: label.toUpperCase()),
    );
  }
}

class _CategorySelect extends StatelessWidget {
  const _CategorySelect({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in kDefaultCategories)
          GestureDetector(
            onTap: () => onChanged(c),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: c == value ? Theme.of(context).colorScheme.primary : Colors.transparent,
                border: Border.all(
                  color: c == value
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).dividerColor,
                ),
              ),
              child: Text(
                c.toLowerCase(),
                style: AppTheme.mono(
                  size: 11,
                  letterSpacing: 1.6,
                  color: c == value
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).textTheme.bodySmall?.color,
                  weight: c == value ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
