import 'package:flutter/material.dart';

import '../app/theme.dart';

/// The GhostKey glyph, drawn directly with Flutter's painting APIs so it
/// stays crisp at any size and matches any tint without shipping multiple
/// PNG variants.
///
/// Geometry is defined in a 100x100 design grid and scaled to whatever
/// [size] the caller asks for.
class BrandMark extends StatelessWidget {
  const BrandMark({
    super.key,
    this.size = 64,
    this.color = AppPalette.phosphor,
    this.containmentRing = true,
    this.eyeColor,
  });

  final double size;
  final Color color;

  /// The faint outer "containment field" ring. Off for tight UI uses
  /// (app bar, list rows) and on for hero placements.
  final bool containmentRing;

  /// Color used for the eye-slit cutouts. Defaults to the surrounding
  /// background — pass an explicit value when painting onto a non-ink
  /// surface (e.g. the lockout banner).
  final Color? eyeColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _BrandMarkPainter(
          color: color,
          ringEnabled: containmentRing,
          eyeColor: eyeColor ??
              Theme.of(context).scaffoldBackgroundColor,
        ),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  _BrandMarkPainter({
    required this.color,
    required this.ringEnabled,
    required this.eyeColor,
  });

  final Color color;
  final bool ringEnabled;
  final Color eyeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final cx = size.width / 2;
    final cy = size.height / 2;
    // 100-unit design grid scaled to s.
    double u(double v) => v * s / 100;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Containment ring — faint outer circle.
    if (ringEnabled) {
      final ring = Paint()
        ..color = color.withValues(alpha: 0.15)
        ..style = PaintingStyle.stroke
        ..strokeWidth = u(0.6);
      canvas.drawCircle(Offset(cx, cy), u(46), ring);
    }

    // Geometry (in design-grid units).
    const headRadius = 16.6;
    const headCy = 36.3;
    const bodyHalfWidth = headRadius;
    const bodyBottom = 67.6;
    final feetRadius = headRadius / 3;

    // Head (circle).
    canvas.drawCircle(
      Offset(cx, cy - 50 * s / 100 + u(headCy)),
      u(headRadius),
      paint,
    );

    // Body (rectangle from head center down to bodyBottom).
    final body = Rect.fromLTRB(
      cx - u(bodyHalfWidth),
      cy - u(50) + u(headCy),
      cx + u(bodyHalfWidth),
      cy - u(50) + u(bodyBottom),
    );
    canvas.drawRect(body, paint);

    // Three round feet, edge-to-edge across the body.
    final feetY = cy - u(50) + u(bodyBottom);
    final foots = <double>[-2 * feetRadius, 0, 2 * feetRadius];
    for (final fx in foots) {
      canvas.drawCircle(Offset(cx + u(fx), feetY), u(feetRadius), paint);
    }

    // Inverted scallops between feet — bottom edge sits ON the body bottom
    // line so they only cut into the body, never the feet.
    final scallop = Paint()
      ..color = eyeColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final scallopR = feetRadius * 0.78;
    final between = <double>[-feetRadius, feetRadius];
    for (final bx in between) {
      canvas.drawOval(
        Rect.fromLTRB(
          cx + u(bx) - u(scallopR),
          feetY - u(2 * scallopR),
          cx + u(bx) + u(scallopR),
          feetY,
        ),
        scallop,
      );
    }

    // Eye-slits — rounded bars cut from the head.
    final eye = Paint()
      ..color = eyeColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    const eyeW = 2.2;
    const eyeH = 6.3;
    const eyeOffsetX = 4.9;
    final eyeCy = cy - u(50) + u(headCy);
    for (final sign in const [-1, 1]) {
      final ox = cx + sign * u(eyeOffsetX);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(ox, eyeCy),
          width: u(eyeW),
          height: u(eyeH),
        ),
        Radius.circular(u(eyeW / 2)),
      );
      canvas.drawRRect(rect, eye);
    }
  }

  @override
  bool shouldRepaint(_BrandMarkPainter old) =>
      old.color != color ||
      old.ringEnabled != ringEnabled ||
      old.eyeColor != eyeColor;
}
