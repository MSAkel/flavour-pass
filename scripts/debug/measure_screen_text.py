"""Counts the drawn height of the smallest text in screen tour shots.

    python scripts/debug/measure_screen_text.py <shot dir> [--top=8] [--csv=out.csv]

`screen_tour.tscn` writes a PNG and a JSON per screen. The JSON lists every visible one-line text
control with its font size and its rect in screenshot pixels. For Labels and LineEdits (Buttons and
RichTextLabels can hold art or icons, so they are listed by font size only) this crops the rect,
takes the most common colour as the background and counts the rows that hold text pixels:
`ink` is the drawn height from the highest ascender to the lowest descender, the Xbox "body height".
`x` is the height of the shortest glyph column run, roughly the lowercase height Valve's 9 px rule
reads. Needs Pillow.
"""

from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from pathlib import Path

from PIL import Image

INK_DISTANCE = 90  # colour distance from the background that counts as text (0-441)


def _distance(a: tuple, b: tuple) -> float:
    return sum((int(x) - int(y)) ** 2 for x, y in zip(a[:3], b[:3])) ** 0.5


def measure(image: Image.Image, rect: list[float]) -> tuple[int, int] | None:
    x, y, w, h = (int(round(v)) for v in rect)
    x0, y0 = max(x, 0), max(y, 0)
    x1, y1 = min(x + w, image.width), min(y + h, image.height)
    if x1 - x0 < 3 or y1 - y0 < 3:
        return None
    crop = image.crop((x0, y0, x1, y1)).convert("RGB")
    pixels = crop.load()
    data = crop.get_flattened_data() if hasattr(crop, "get_flattened_data") else crop.getdata()
    background = Counter(data).most_common(1)[0][0]
    ink_rows: list[int] = []
    column_runs: list[int] = []
    for cx in range(crop.width):
        run = 0
        for cy in range(crop.height):
            if _distance(pixels[cx, cy], background) > INK_DISTANCE:
                run += 1
            elif run:
                column_runs.append(run)
                run = 0
        if run:
            column_runs.append(run)
    for cy in range(crop.height):
        if any(_distance(pixels[cx, cy], background) > INK_DISTANCE for cx in range(crop.width)):
            ink_rows.append(cy)
    if not ink_rows:
        return None
    ink = ink_rows[-1] - ink_rows[0] + 1
    # Tallest common short run: the x-height of lowercase stems, ignoring 1-2 px dots and bars.
    runs = sorted(r for r in column_runs if r >= 3)
    x_height = Counter(runs).most_common(1)[0][0] if runs else 0
    return ink, x_height


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("shots", type=Path)
    parser.add_argument("--top", type=int, default=6)
    parser.add_argument("--csv", type=Path)
    args = parser.parse_args()
    rows: list[list] = []
    overall: list[tuple] = []
    for dump in sorted(args.shots.glob("*.json")):
        png = dump.with_suffix(".png")
        if not png.exists():
            continue
        image = Image.open(png)
        entries = json.loads(dump.read_text(encoding="utf-8"))
        entries.sort(key=lambda e: e["screen_px"])
        print(f"\n{dump.stem}")
        shown = 0
        for entry in entries:
            measurable = entry["lines"] == 1 and "/" in entry["path"] and not any(
                k in entry["path"] for k in ("Button", "Rich"))
            result = measure(image, entry["rect"]) if measurable else None
            ink, x_height = result if result else ("-", "-")
            if shown < args.top:
                print(f"  {entry['screen_px']:5.1f}px font {entry['font_size']:>3}  ink {ink!s:>3}  x {x_height!s:>3}  "
                      f"{entry['text'][:28]!r:32} {entry['path'][-60:]}")
                shown += 1
            rows.append([dump.stem, entry["font_size"], round(entry["screen_px"], 1), ink, x_height,
                         entry["text"][:40], entry["path"]])
            if result:
                overall.append((ink, x_height, entry["screen_px"], dump.stem, entry["text"][:30], entry["path"]))
    if overall:
        # Occluded or clipped controls measure short, so take the most common height per shot and size.
        groups: dict[tuple, list] = {}
        for ink, x_height, px, shot, text, path in overall:
            groups.setdefault((shot, round(px, 1)), []).append((ink, x_height, text, path))
        summary = []
        for (shot, px), items in groups.items():
            ink = Counter(i[0] for i in items).most_common(1)[0][0]
            x_height = Counter(i[1] for i in items if i[1]).most_common(1)
            summary.append((px, ink, x_height[0][0] if x_height else 0, shot, items[0][2], len(items)))
        summary.sort()
        print("\nSmallest text per shot and size (font px at screen, typical ink and x height in pixels):")
        for px, ink, x_height, shot, text, count in summary[:12]:
            print(f"  {px:5.1f}px  ink {ink:>2}  x {x_height:>2}  n={count:<3} {shot:24} e.g. {text!r}")
    if args.csv:
        import csv

        with args.csv.open("w", newline="", encoding="utf-8") as handle:
            writer = csv.writer(handle)
            writer.writerow(["shot", "font_size", "screen_px", "ink_px", "x_px", "text", "path"])
            writer.writerows(rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())
