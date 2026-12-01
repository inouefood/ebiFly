#!/usr/bin/env python3
"""Writes the HTML pages for the search-result video's layers (transparent PNGs) and renders them with snap.swift.

The shrimp, obstacles, clouds and the logo come from the same SVG symbols as the app and the header (art.py),
rendered big enough for a 3840x2560 frame. video.swift moves them around.

    python3 Design/search_video/sprites.py   ->  Design/build/search_video/sprites/*.png
"""
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DESIGN = HERE.parent
sys.path.insert(0, str(DESIGN))
import art  # noqa: E402

OUT = DESIGN / "build" / "search_video" / "sprites"
INK = art.INK
VW, VH = 3840, 2560
R = 4  # sprite pixels per design unit for the shrimp
COPY_SCALE = 2.25  # logo block size relative to the header's CSS sizes (the header uses 2 * .66 at this size)
COPY_CENTER = (1920, 1130)


def page(body, w, h, extra_css=""):
    fonts = (DESIGN / "fonts").as_uri()
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>
@font-face {{ font-family: Dela; src: url('{fonts}/DelaGothicOne-Regular.ttf'); }}
@font-face {{ font-family: ZenBlack; src: url('{fonts}/ZenMaruGothic-Black.ttf'); }}
html, body {{ margin: 0; width: {w}px; height: {h}px; overflow: hidden; background: transparent; }}
svg {{ display: block; }}
{extra_css}
</style></head><body>{art.symbols_block()}{body}</body></html>"""


def shrimp_sprite(n, tail):
    # head up: art.shrimp_group draws the head down (+y), so turn it around
    y1 = (n - 1) * 56 + 56
    x0, y0, vw, vh = -62, -(y1 + 6), 124, y1 + 6 + 116
    body = (f'<svg viewBox="{x0} {y0} {vw} {vh}" width="{vw * R}" height="{vh * R}">'
            f'<g transform="rotate(180)" style="--crust:#efa53a;--crumb:#c06f1c">{art.shrimp_group(n, tail)}</g></svg>')
    meta = {  # in sprite pixels from the top-left
        "head": [-x0 * R, (-(n - 1) * 56 - y0) * R],
        "tail": [-x0 * R, (104 - y0) * R],
        "unit": R,
    }
    return page(body, vw * R, vh * R), vw * R, vh * R, meta


def symbol_sprite(key, px_w):
    x0, y0, w, h = (float(v) for v in art.S[key][0].split())
    px_h = round(px_w * h / w)
    body = f'<svg viewBox="0 0 {w} {h}" width="{px_w}" height="{px_h}"><use href="#{key}" width="{w}" height="{h}"/></svg>'
    return page(body, px_w, px_h), px_w, px_h, {}


def copy_layer():
    cx, cy = COPY_CENTER
    css = f""".copy {{ position: absolute; left: {cx}px; top: {cy}px; width: 1100px; text-align: center;
  transform: translate(-50%, -50%) scale({COPY_SCALE}); transform-origin: 50% 50%; }}
.tag {{ display: inline-block; transform: rotate(-4deg); padding: 10px 44px; border-radius: 20px; background: #ec5a3c; color: #fff;
  font-family: Dela; font-size: 64px; margin-right: 440px; border: 9px solid {INK}; box-shadow: 9px 9px 0 {INK}; }}
.logo {{ font-family: Dela; font-size: 200px; line-height: 1.1; white-space: nowrap; color: #f6c445; margin-top: 18px;
  -webkit-text-stroke: 22px {INK}; paint-order: stroke fill; text-shadow: 16px 16px 0 {INK}; letter-spacing: .01em; }}
.sub {{ display: inline-block; margin-top: 40px; padding: 14px 52px; border-radius: 999px; background: {INK}; color: #fff;
  font-family: ZenBlack; font-size: 54px; letter-spacing: .04em; }}"""
    body = """<div class="copy"><div class="tag">とべ！</div><div class="logo">えびフライ</div>
<div class="sub">エビフライを空まで飛ばせ！</div></div>"""
    return page(body, VW, VH, css), VW, VH, {}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    layers = {
        "copy": copy_layer(),
        "shrimp5-normal": shrimp_sprite(5, "normal"),
        "shrimp4-crown": shrimp_sprite(4, "crown"),
        "shrimp4-heart": shrimp_sprite(4, "heart"),
        "shrimp3-normal": shrimp_sprite(3, "normal"),
        "bird": symbol_sprite("bird", 640),
        "plane": symbol_sprite("plane", 1100),
        "star": symbol_sprite("star", 240),
        "oil-drop": symbol_sprite("oil-drop", 160),
        "cloud": symbol_sprite("cloud", 1400),
        "moon": symbol_sprite("moon", 520),
    }
    jobs, meta = [], {}
    for name, (html, w, h, m) in layers.items():
        path = OUT / f"{name}.html"
        path.write_text(html)
        jobs.append(f"{path}\t{OUT / f'{name}.png'}\t{w}\t{h}")
        meta[name] = {"size": [w, h], **m}
    (OUT / "jobs.txt").write_text("\n".join(jobs) + "\n")
    (OUT / "sprites.json").write_text(json.dumps(meta, indent=1))
    subprocess.run(["swift", str(HERE / "snap.swift"), str(OUT / "jobs.txt")], check=True)


if __name__ == "__main__":
    main()
