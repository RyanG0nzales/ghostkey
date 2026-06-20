import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/services/password_generator.dart';
import '../../widgets/chrome.dart';

class GeneratorScreen extends ConsumerStatefulWidget {
  const GeneratorScreen({super.key});

  @override
  ConsumerState<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends ConsumerState<GeneratorScreen>
    with SingleTickerProviderStateMixin {
  PasswordGeneratorOptions _opts = const PasswordGeneratorOptions();
  String _current = '';
  late final AnimationController _reveal;

  @override
  void initState() {
    super.initState();
    _reveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _regenerate();
  }

  void _regenerate() {
    try {
      final pw = ref.read(passwordGeneratorProvider).generate(_opts);
      setState(() => _current = pw);
      _reveal.forward(from: 0);
    } catch (_) {
      setState(() => _current = '');
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  /// Strength is a coarse-grained 0..4: more classes + longer = stronger.
  int _strength() {
    var classes = 0;
    if (_opts.includeUppercase) classes++;
    if (_opts.includeLowercase) classes++;
    if (_opts.includeNumbers) classes++;
    if (_opts.includeSymbols) classes++;
    final base = classes;
    if (_opts.length >= 16) return min(base + 1, 4);
    if (_opts.length >= 12) return base;
    return max(base - 1, 0);
  }

  @override
  Widget build(BuildContext context) {
    final strength = _strength();
    return Scaffold(
      appBar: AppBar(
        title: Text('GENERATOR',
            style: AppTheme.mono(
              size: 12,
              color: Theme.of(context).colorScheme.onSurface,
              letterSpacing: 3.0,
            )),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionLabel('output'),
              _PasswordPlate(
                value: _current,
                animation: _reveal,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _regenerate,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('REGENERATE'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _current.isEmpty
                          ? null
                          : () async {
                              await ref
                                  .read(clipboardGuardProvider)
                                  .copyEphemeral(_current);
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
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      label: const Text('COPY'),
                    ),
                  ),
                ],
              ),
              const Asterism(),
              SectionLabel(
                'parameters',
                trailing: _StrengthBars(strength: strength),
              ),
              _LengthRow(
                length: _opts.length,
                onChanged: (v) {
                  setState(() => _opts = _opts.copyWith(length: v));
                  _regenerate();
                },
              ),
              const SizedBox(height: 12),
              _ToggleTile(
                label: 'uppercase  A–Z',
                value: _opts.includeUppercase,
                onChanged: (v) {
                  setState(() => _opts = _opts.copyWith(includeUppercase: v));
                  _regenerate();
                },
              ),
              _ToggleTile(
                label: 'lowercase  a–z',
                value: _opts.includeLowercase,
                onChanged: (v) {
                  setState(() => _opts = _opts.copyWith(includeLowercase: v));
                  _regenerate();
                },
              ),
              _ToggleTile(
                label: 'numbers    0–9',
                value: _opts.includeNumbers,
                onChanged: (v) {
                  setState(() => _opts = _opts.copyWith(includeNumbers: v));
                  _regenerate();
                },
              ),
              _ToggleTile(
                label: r'symbols    !@#$',
                value: _opts.includeSymbols,
                onChanged: (v) {
                  setState(() => _opts = _opts.copyWith(includeSymbols: v));
                  _regenerate();
                },
              ),
              const Spacer(),
              FilledButton(
                onPressed: _current.isEmpty
                    ? null
                    : () => context.pop(_current),
                child: const Text('USE THIS PASSWORD'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The big phosphor plate where the freshly-generated password lives.
/// On regenerate, characters reveal left-to-right with a quick fade.
class _PasswordPlate extends StatelessWidget {
  const _PasswordPlate({required this.value, required this.animation});

  final String value;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        // Scale font size dynamically so very long passwords still fit.
        final len = value.length;
        final size = len <= 16
            ? 22.0
            : len <= 24
                ? 18.0
                : len <= 32
                    ? 16.0
                    : 14.0;
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                children: [
                  for (var i = 0; i < value.length; i++)
                    Opacity(
                      opacity:
                          (t * value.length - i).clamp(0.0, 1.0).toDouble(),
                      child: Text(
                        value[i],
                        style: AppTheme.mono(
                          size: size,
                          color: Theme.of(context).colorScheme.primary,
                          letterSpacing: 1.4,
                          weight: FontWeight.w400,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              MetaLine('${value.length} chars · entropy summoned'),
            ],
          ),
        );
      },
    );
  }
}

class _LengthRow extends StatelessWidget {
  const _LengthRow({required this.length, required this.onChanged});

  final int length;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text('LENGTH',
            style: AppTheme.mono(
              size: 11,
              color: Theme.of(context).textTheme.bodySmall?.color,
              letterSpacing: 2.0,
            )),
        Expanded(
          child: Slider(
            value: length.toDouble(),
            min: 8,
            max: 64,
            divisions: 56,
            label: '$length',
            onChanged: (v) => onChanged(v.round()),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            length.toString().padLeft(2, '0'),
            textAlign: TextAlign.end,
            style: AppTheme.mono(
              size: 16,
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 1.5,
              weight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _ToggleTile extends StatelessWidget {
  const _ToggleTile({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label.toUpperCase(),
                style: AppTheme.mono(
                  size: 12,
                  color: Theme.of(context).colorScheme.onSurface,
                  letterSpacing: 1.6,
                ),
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class _StrengthBars extends StatelessWidget {
  const _StrengthBars({required this.strength});
  final int strength; // 0..4

  @override
  Widget build(BuildContext context) {
    final colors = [
      Theme.of(context).colorScheme.error,
      Theme.of(context).colorScheme.error,
      Theme.of(context).colorScheme.secondary,
      Theme.of(context).colorScheme.primary,
      Theme.of(context).colorScheme.primary,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(left: 3),
            child: Container(
              width: 12,
              height: 4,
              color: i < strength
                   ? colors[strength.clamp(0, 4)]
                   : Theme.of(context).dividerColor,
            ),
          ),
      ],
    );
  }
}
