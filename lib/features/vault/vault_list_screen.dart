import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../data/models/vault_entry.dart';
import '../../widgets/brand_mark.dart';
import '../../widgets/chrome.dart';

class VaultListScreen extends ConsumerWidget {
  const VaultListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filtered = ref.watch(filteredEntriesProvider);
    final allCount = ref.watch(entriesProvider).maybeWhen(
          data: (e) => e.length,
          orElse: () => 0,
        );
    final query = ref.watch(searchQueryProvider);
    final selectedCategory = ref.watch(categoryFilterProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.entryNew),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('NEW ENTRY'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              count: allCount,
              onLock: () =>
                  ref.read(vaultSessionProvider.notifier).state = null,
              onGenerator: () => context.push(AppRoutes.generator),
              onSettings: () => context.push(AppRoutes.settings),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: TextField(
                onChanged: (v) =>
                    ref.read(searchQueryProvider.notifier).state = v,
                style: AppTheme.mono(
                  size: 14,
                  color: Theme.of(context).colorScheme.onSurface,
                  letterSpacing: 0.6,
                ),
                decoration: InputDecoration(
                  hintText: 'search · title · url',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            ref.read(searchQueryProvider.notifier).state = '';
                          },
                        ),
                ),
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _CategoryChip(
                    label: 'all',
                    selected: selectedCategory == null,
                    onTap: () =>
                        ref.read(categoryFilterProvider.notifier).state = null,
                  ),
                  for (final c in kDefaultCategories)
                    _CategoryChip(
                      label: c.toLowerCase(),
                      selected: selectedCategory == c,
                      onTap: () => ref
                          .read(categoryFilterProvider.notifier)
                          .state = selectedCategory == c ? null : c,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.when(
                data: (entries) => entries.isEmpty
                    ? const _EmptyState()
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => Container(
                          height: 1,
                          color: Theme.of(context).dividerColor,
                          margin: const EdgeInsets.symmetric(vertical: 2),
                        ),
                        itemBuilder: (_, i) => _EntryRow(
                          entry: entries[i],
                          index: i,
                        ),
                      ),
                error: (e, _) => Center(
                  child: Text('— $e',
                      style: AppTheme.mono(
                        size: 12,
                        color: Theme.of(context).colorScheme.error,
                      )),
                ),
                loading: () => Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.count,
    required this.onLock,
    required this.onGenerator,
    required this.onSettings,
  });

  final int count;
  final VoidCallback onLock;
  final VoidCallback onGenerator;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BrandMark(size: 30, containmentRing: false),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'GHOSTKEY',
                style: AppTheme.mono(
                  size: 11,
                  color: Theme.of(context).colorScheme.onSurface,
                  letterSpacing: 4.0,
                  weight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              MetaLine('${count.toString().padLeft(3, '0')} entries · sealed'),
            ],
          ),
          const Spacer(),
          IconButton(
            tooltip: 'generator',
            icon: const Icon(Icons.shuffle, size: 20),
            onPressed: onGenerator,
          ),
          IconButton(
            tooltip: 'settings',
            icon: const Icon(Icons.tune, size: 20),
            onPressed: onSettings,
          ),
          IconButton(
            tooltip: 'lock',
            icon: const Icon(Icons.lock_outline, size: 20),
            onPressed: onLock,
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? Theme.of(context).colorScheme.primary : Colors.transparent,
            border: Border.all(
              color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor,
            ),
          ),
          child: Text(
            label.toUpperCase(),
            style: AppTheme.mono(
              size: 11,
              color: selected ? Theme.of(context).colorScheme.onPrimary : Theme.of(context).textTheme.bodySmall?.color,
              letterSpacing: 1.6,
              weight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryRow extends ConsumerWidget {
  const _EntryRow({required this.entry, required this.index});

  final VaultEntry entry;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap: () => context.push('/vault/${entry.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: Text(
                index.toString().padLeft(2, '0'),
                style: AppTheme.mono(
                  size: 11,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title.isEmpty ? '(untitled)' : entry.title,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(
                        entry.category.toLowerCase(),
                        style: AppTheme.mono(
                          size: 10,
                          color: Theme.of(context).colorScheme.primary,
                          letterSpacing: 1.6,
                        ),
                      ),
                      if (entry.username.isNotEmpty) ...[
                        Text(' · ',
                            style: AppTheme.mono(
                              size: 10,
                              color: Theme.of(context).colorScheme.primary,
                            )),
                        Expanded(
                          child: Text(
                            entry.username,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.mono(
                              size: 10,
                              color: Theme.of(context).colorScheme.primary,
                              letterSpacing: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'copy password (auto-clears in 30s)',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () async {
                await ref.read(clipboardGuardProvider).copyEphemeral(
                      entry.password,
                      ttl: const Duration(seconds: 30),
                    );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '— copied · clears in 30s',
                        style: AppTheme.mono(
                          size: 12,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const BrandMark(size: 80),
          const SizedBox(height: 28),
          Text(
            'the vault is empty.',
            style: AppTheme.serifItalic(
              size: 26,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'No keys, no whispers, no ghosts. Tap below to commit your first credential.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
