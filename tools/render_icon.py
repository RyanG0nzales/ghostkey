"""
Renders the GhostKey launcher icon using Pillow drawing primitives.

Outputs:
  assets/icon/icon.png             — 1024x1024, full-bleed, dark bg (iOS + legacy Android)
  assets/icon/icon_foreground.png  — 1024x1024, transparent bg, mark only (Android adaptive)
  assets/icon/icon_round.png       — 1024x1024, dark circular bg (Android round)

Design: a phosphor-green keyhole/ghost glyph on near-black ink. The bow on top
reads as both a key's bow and a ghost's head; two eye-slits inside; the body
ends in three scalloped feet that double as key teeth.

Drawn at 4× supersampled, downsampled with LANCZOS for crisp anti-aliasing.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

# ---------- palette ----------
INK = (10, 11, 14, 255)             # #0A0B0E — vault background
INK_HI = (21, 23, 29, 255)          # #15171D — soft vignette center
PHOSPHOR = (217, 255, 101, 255)     # #D9FF65 — electric ectoplasm
PHOSPHOR_HALO = (217, 255, 101, 38)  # 15% — outer containment ring

# ---------- geometry ----------
SCALE = 4              # supersampling factor
OUT = 1024             # final resolution
SIZE = OUT * SCALE     # working canvas size
CENTER = SIZE // 2

# Mark sizing (in working canvas units). Mark must fit within ~66% safe zone
# for Android adaptive foregrounds: inner box ~672/1024 -> 672*SCALE.
HEAD_RADIUS = int(170 * SCALE)
HEAD_CY = int(372 * SCALE)
BODY_TOP = HEAD_CY                # body fuses with head
BODY_BOTTOM = int(692 * SCALE)
BODY_HALF_WIDTH = HEAD_RADIUS     # body matches head width — clean silhouette
FEET_RADIUS = HEAD_RADIUS // 3    # 3 feet span exactly the body width
FEET_Y = BODY_BOTTOM              # feet centers sit on body bottom edge
RING_RADIUS = int(430 * SCALE)
RING_WIDTH = int(3 * SCALE)
EYE_W = int(22 * SCALE)
EYE_H = int(64 * SCALE)
EYE_OFFSET_X = int(50 * SCALE)
EYE_CY = int(372 * SCALE)


def draw_mark(draw: ImageDraw.ImageDraw, color=PHOSPHOR) -> None:
    """Draw the ghost/key glyph in `color` onto `draw`."""
    # head (circle)
    draw.ellipse(
        [
            (CENTER - HEAD_RADIUS, HEAD_CY - HEAD_RADIUS),
            (CENTER + HEAD_RADIUS, HEAD_CY + HEAD_RADIUS),
        ],
        fill=color,
    )
    # body (rectangle that fuses head -> feet)
    draw.rectangle(
        [
            (CENTER - BODY_HALF_WIDTH, BODY_TOP),
            (CENTER + BODY_HALF_WIDTH, BODY_BOTTOM),
        ],
        fill=color,
    )
    # three round feet, edge-to-edge, spanning the body width
    foot_xs = [
        CENTER - 2 * FEET_RADIUS,
        CENTER,
        CENTER + 2 * FEET_RADIUS,
    ]
    for fx in foot_xs:
        draw.ellipse(
            [
                (fx - FEET_RADIUS, FEET_Y - FEET_RADIUS),
                (fx + FEET_RADIUS, FEET_Y + FEET_RADIUS),
            ],
            fill=color,
        )


def carve_negatives(draw: ImageDraw.ImageDraw, bg_color) -> None:
    """Carve eye-slits + the inverted scallops between feet, in bg color."""
    # eye-slits (rounded rects)
    for sign in (-1, 1):
        x0 = CENTER + sign * EYE_OFFSET_X - EYE_W // 2
        x1 = x0 + EYE_W
        draw.rounded_rectangle(
            [(x0, EYE_CY - EYE_H // 2), (x1, EYE_CY + EYE_H // 2)],
            radius=EYE_W // 2,
            fill=bg_color,
        )
    # inverted scallops between feet — bottom edge sits on the body bottom
    # line so they ONLY carve into the body, never into the feet themselves.
    scallop_r = int(FEET_RADIUS * 0.78)
    between = [CENTER - 2 * FEET_RADIUS // 2, CENTER + 2 * FEET_RADIUS // 2]
    # i.e. between adjacent feet centers — one between feet 1&2, one between 2&3
    between = [
        CENTER - FEET_RADIUS,  # midway between feet[0] (-2r) and feet[1] (0)
        CENTER + FEET_RADIUS,  # midway between feet[1] (0) and feet[2] (+2r)
    ]
    for bx in between:
        draw.ellipse(
            [
                (bx - scallop_r, FEET_Y - 2 * scallop_r),
                (bx + scallop_r, FEET_Y),
            ],
            fill=bg_color,
        )


def make_background(rounded: bool, *, circle: bool = False) -> Image.Image:
    """Dark canvas with a soft radial vignette toward the center."""
    img = Image.new("RGBA", (SIZE, SIZE), INK)
    # Build a radial vignette by blurring a small bright circle.
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    g_radius = int(SIZE * 0.36)
    g.ellipse(
        [
            (CENTER - g_radius, CENTER - g_radius),
            (CENTER + g_radius, CENTER + g_radius),
        ],
        fill=INK_HI + (0,) if False else INK_HI,
    )
    glow = glow.filter(ImageFilter.GaussianBlur(SIZE * 0.18))
    img = Image.alpha_composite(img, glow)

    if circle:
        # Crop to circle for Android round icons.
        mask = Image.new("L", (SIZE, SIZE), 0)
        ImageDraw.Draw(mask).ellipse([(0, 0), (SIZE, SIZE)], fill=255)
        out = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        out.paste(img, (0, 0), mask)
        img = out
    elif rounded:
        # Slight rounded square — Apple/Android both apply their own masks
        # so this is just for the standalone PNG preview.
        mask = Image.new("L", (SIZE, SIZE), 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            [(0, 0), (SIZE, SIZE)], radius=int(SIZE * 0.22), fill=255
        )
        out = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        out.paste(img, (0, 0), mask)
        img = out
    return img


def draw_containment_ring(draw: ImageDraw.ImageDraw) -> None:
    """Faint phosphor ring — the 'containment field' around the glyph."""
    draw.ellipse(
        [
            (CENTER - RING_RADIUS, CENTER - RING_RADIUS),
            (CENTER + RING_RADIUS, CENTER + RING_RADIUS),
        ],
        outline=PHOSPHOR_HALO,
        width=RING_WIDTH,
    )


def render_icon(*, with_background: bool, circle: bool = False) -> Image.Image:
    """Render the full launcher icon at supersampled resolution."""
    if with_background:
        canvas = make_background(rounded=True, circle=circle)
        # We need a separate compositing layer for the mark + carved negatives,
        # because carving must use the actual canvas background, not just bg
        # color (vignette would mismatch). Approach: draw mark onto canvas;
        # then carve negatives by drawing INK over them. The vignette is
        # subtle enough that this looks correct.
        d = ImageDraw.Draw(canvas)
        draw_containment_ring(d)
        draw_mark(d, color=PHOSPHOR)
        carve_negatives(d, bg_color=INK)
        return canvas

    # Foreground-only (transparent bg) for adaptive icons.
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)
    # No containment ring on the foreground — Android masks may clip oddly.
    draw_mark(d, color=PHOSPHOR)
    # Carve negatives with full transparency so the OS background shows through.
    carve_negatives(d, bg_color=(0, 0, 0, 0))
    return canvas


def downsample(img: Image.Image) -> Image.Image:
    return img.resize((OUT, OUT), Image.LANCZOS)


def main() -> None:
    here = Path(__file__).resolve().parent.parent
    out = here / "assets" / "icon"
    out.mkdir(parents=True, exist_ok=True)

    full = downsample(render_icon(with_background=True))
    full.save(out / "icon.png")

    fg = downsample(render_icon(with_background=False))
    fg.save(out / "icon_foreground.png")

    rnd = downsample(render_icon(with_background=True, circle=True))
    rnd.save(out / "icon_round.png")

    print(f"wrote {out / 'icon.png'} ({full.size})")
    print(f"wrote {out / 'icon_foreground.png'} ({fg.size})")
    print(f"wrote {out / 'icon_round.png'} ({rnd.size})")


if __name__ == "__main__":
    main()
