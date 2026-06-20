import 'package:flutter/material.dart';

import '../app/theme.dart';

/// Atmospheric "chrome" widgets shared across screens — the visual furniture
/// that gives the app its phantom-protocol feel.

/// `―――― ⁂ ――――` — an asterism flanked by hairlines. Used to break sections
/// without the heaviness of a full divider.
class Asterism extends StatelessWidget {
  const Asterism({super.key, this.symbol = '⁂'});

  final String symbol;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        children: [
          const Expanded(child: _Hairline()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              symbol,
              style: AppTheme.mono(
                size: 14,
                color: Theme.of(context).textTheme.bodySmall?.color,
                letterSpacing: 0,
              ),
            ),
          ),
          const Expanded(child: _Hairline()),
        ],
      ),
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();
  @override
  Widget build(BuildContext context) =>
      Container(height: 1, color: Theme.of(context).dividerColor);
}

/// A single line of monospace metadata, like a teletype tag:
///   `vault · 04 entries · last seen 22:14`
class MetaLine extends StatelessWidget {
  const MetaLine(
    this.text, {
    super.key,
    this.color,
    this.size = 11,
  });

  final String text;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: AppTheme.mono(
        size: size,
        color: color ?? Theme.of(context).textTheme.bodySmall?.color,
        letterSpacing: 1.8,
      ),
    );
  }
}

/// A small all-caps label rendered above a section in monospace. Replaces
/// the more typical "Section Title" headers.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
      child: Row(
        children: [
          Text(
            text.toUpperCase(),
            style: AppTheme.mono(
              size: 11,
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 2.4,
              weight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(child: _Hairline()),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            DefaultTextStyle.merge(
              style: AppTheme.mono(
                size: 11,
                color: Theme.of(context).textTheme.bodySmall?.color,
                letterSpacing: 1.8,
              ),
              child: trailing!,
            ),
          ],
        ],
      ),
    );
  }
}

/// A faint diagonal scan-line texture overlaid on a screen. Pure CSS-style
/// atmosphere — does not intercept input.
class ScanlineOverlay extends StatelessWidget {
  const ScanlineOverlay({super.key, this.opacity = 0.04});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1);
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: CustomPaint(
          painter: _ScanlinePainter(color: color),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ScanlinePainter extends CustomPainter {
  _ScanlinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.5;
    for (double y = 0; y < size.height; y += 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ScanlinePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// A vignette + faint phosphor flare in the upper-left corner — gives every
/// dark screen a sense of depth and direction.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.6, -0.9),
                radius: 1.2,
                colors: [
                  Color(0x33D9FF65), //  ~20% phosphor
                  Color(0x000A0B0E),
                ],
                stops: [0.0, 0.55],
              ),
            ),
          ),
        ),
        Positioned.fill(child: child),
        const Positioned.fill(child: ScanlineOverlay()),
      ],
    );
  }
}
