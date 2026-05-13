#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["Pillow>=10"]
# ///
"""
Render an Icon Composer (.icon) bundle into a traditional AppIcon.appiconset.

This is a fallback for environments where Xcode's native .icon pipeline isn't
available — we read the icon.json gradient + image-layer description, render
a 1024x1024 master, then generate every macOS app-icon size and emit a
Contents.json that Xcode's actool can compile.

Usage:
    ./scripts/build-icon.py path/to/source.icon path/to/AppIcon.appiconset
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw


# All sizes needed by macOS app icons (size_pt, scale).
MACOS_SIZES: list[tuple[int, int]] = [
    (16, 1), (16, 2),
    (32, 1), (32, 2),
    (128, 1), (128, 2),
    (256, 1), (256, 2),
    (512, 1), (512, 2),
]


def parse_color(spec: str) -> tuple[int, int, int, int]:
    """Parse 'display-p3:r,g,b,a' or '#RRGGBB[AA]' into 8-bit RGBA."""
    if spec.startswith("#"):
        h = spec.lstrip("#")
        if len(h) == 6:
            r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
            return (r, g, b, 255)
        if len(h) == 8:
            r, g, b, a = (int(h[i:i + 2], 16) for i in range(0, 8, 2))
            return (r, g, b, a)
    if spec.startswith("display-p3:"):
        parts = [float(x) for x in spec.split(":", 1)[1].split(",")]
        # Approximate display-p3 → sRGB by clamping (close enough for app icons).
        r, g, b, a = parts[0], parts[1], parts[2], parts[3] if len(parts) > 3 else 1.0
        return (
            max(0, min(255, round(r * 255))),
            max(0, min(255, round(g * 255))),
            max(0, min(255, round(b * 255))),
            max(0, min(255, round(a * 255))),
        )
    raise ValueError(f"Unknown color spec: {spec}")


def render_master(spec: dict, assets_dir: Path, size: int = 1024) -> Image.Image:
    """Render the icon at `size`×`size`, returning a fully composited RGBA image."""
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # 1. Background — linear gradient.
    fill = spec.get("fill", {})
    if "linear-gradient" in fill:
        colors = [parse_color(c) for c in fill["linear-gradient"]]
        orient = fill.get("orientation", {})
        start = orient.get("start", {"x": 0.5, "y": 0})
        stop = orient.get("stop", {"x": 0.5, "y": 1})
        gradient = make_gradient(size, colors, start, stop)
        canvas.alpha_composite(gradient)
    elif "solid" in fill:
        bg = Image.new("RGBA", (size, size), parse_color(fill["solid"]))
        canvas.alpha_composite(bg)

    # 2. Layer groups.
    for group in spec.get("groups", []):
        translucency = group.get("translucency", {}).get("value", 1.0)
        for layer in group.get("layers", []):
            img_name = layer.get("image-name")
            if not img_name:
                continue
            src = assets_dir / img_name
            if not src.exists():
                print(f"[warn] missing asset: {src}", file=sys.stderr)
                continue
            img = Image.open(src).convert("RGBA")

            # Apply tint if a solid fill is specified on the layer.
            layer_fill = layer.get("fill", {})
            if "solid" in layer_fill:
                tint = parse_color(layer_fill["solid"])
                img = apply_tint(img, tint)

            # Read the default position-specialization.
            specs = layer.get("position-specializations", [])
            default = next(
                (s for s in specs if "appearance" not in s),
                specs[0] if specs else {},
            )
            value = default.get("value", {})
            scale = value.get("scale", 1.0)
            tx, ty = value.get("translation-in-points", [0, 0])

            # Scale image. The icon.json sizes assume a 1024pt canvas, so we
            # remap to whatever `size` we're rendering at.
            base_scale = size / 1024.0
            new_w = max(1, int(img.width * scale * base_scale))
            new_h = max(1, int(img.height * scale * base_scale))
            img = img.resize((new_w, new_h), Image.LANCZOS)

            # Center + translation. Translation is in 1024pt units.
            cx, cy = size / 2, size / 2
            ox = int(cx + tx * base_scale - new_w / 2)
            oy = int(cy - ty * base_scale - new_h / 2)

            # Apply translucency.
            if translucency < 1.0:
                alpha = img.split()[-1].point(lambda a: int(a * translucency))
                img.putalpha(alpha)

            canvas.alpha_composite(img, dest=(ox, oy))

    return canvas


def make_gradient(
    size: int,
    colors: list[tuple[int, int, int, int]],
    start: dict,
    stop: dict,
) -> Image.Image:
    """Linear gradient with 2 stops."""
    img = Image.new("RGBA", (size, size), colors[0])
    sx, sy = start["x"] * size, start["y"] * size
    ex, ey = stop["x"] * size, stop["y"] * size
    dx, dy = ex - sx, ey - sy
    length_sq = dx * dx + dy * dy or 1
    pixels = img.load()
    c0, c1 = colors[0], colors[-1]
    for y in range(size):
        for x in range(size):
            t = ((x - sx) * dx + (y - sy) * dy) / length_sq
            t = max(0.0, min(1.0, t))
            pixels[x, y] = (
                round(c0[0] + (c1[0] - c0[0]) * t),
                round(c0[1] + (c1[1] - c0[1]) * t),
                round(c0[2] + (c1[2] - c0[2]) * t),
                255,
            )
    return img


def apply_tint(img: Image.Image, tint: tuple[int, int, int, int]) -> Image.Image:
    """Replace RGB channels with tint, preserving alpha."""
    r, g, b, _ = tint
    out = Image.new("RGBA", img.size, (r, g, b, 0))
    out.putalpha(img.split()[-1])
    return out


def round_corners(img: Image.Image, radius_ratio: float = 0.225) -> Image.Image:
    """Apply a rounded square mask (macOS "squircle" approximation)."""
    size = img.size[0]
    radius = int(size * radius_ratio)
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    out = img.copy()
    out.putalpha(Image.eval(mask, lambda v: v))
    # combine with existing alpha
    base_a = img.split()[-1]
    new_a = Image.eval(Image.merge("LA", (base_a, mask)).split()[1], lambda v: v)
    out.putalpha(Image.eval(new_a, lambda v: v))
    return out


def emit_appiconset(master: Image.Image, dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    images = []
    for size_pt, scale in MACOS_SIZES:
        px = size_pt * scale
        icon = master.resize((px, px), Image.LANCZOS)
        filename = f"icon_{size_pt}x{size_pt}@{scale}x.png"
        icon.save(dest / filename, "PNG")
        images.append({
            "size": f"{size_pt}x{size_pt}",
            "scale": f"{scale}x",
            "idiom": "mac",
            "filename": filename,
        })
    contents = {
        "images": images,
        "info": {"author": "xcode", "version": 1},
    }
    (dest / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
    print(f"✓ Wrote {len(images)} icon files + Contents.json to {dest}")


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 1

    icon_path = Path(sys.argv[1])
    out_path = Path(sys.argv[2])

    spec = json.loads((icon_path / "icon.json").read_text())
    assets_dir = icon_path / "Assets"

    master = render_master(spec, assets_dir, size=1024)
    master = round_corners(master)
    emit_appiconset(master, out_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
