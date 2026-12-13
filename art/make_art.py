#!/usr/bin/env python3
"""Draws the Configurable Hunger icon, poster and Workshop preview.

The emblem is a plate with a dial on it (the hunger rate, turned down toward slow), in
front of a crossed fork and knife. Writes the SVG sources next to this script, then
renders the PNGs the game and the Workshop use with rsvg-convert:

  Contents/mods/ConfigurableHunger/42/icon.png    64x64, mod list (drawn about 28 px tall)
  Contents/mods/ConfigurableHunger/42/poster.png  512x512, the mod's page in the Mods menu
  preview.png                                     512x512, the Steam Workshop page
  art/icon.png                                    256x256, for the README (not shipped)

Run from anywhere: python3 art/make_art.py
"""
import math
import os
import subprocess

ART = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(ART)
MOD = os.path.join(REPO, "Contents", "mods", "ConfigurableHunger", "42")

OUTLINE = "#141716"
CENTER = (128, 134)


def polar(r, degrees):
    """A point on a circle around the plate's center; 0 degrees is right, 90 is down."""
    a = math.radians(degrees)
    return CENTER[0] + r * math.cos(a), CENTER[1] + r * math.sin(a)


def arc(r, start, end):
    """An SVG arc path, clockwise from start to end degrees."""
    x1, y1 = polar(r, start)
    x2, y2 = polar(r, end)
    large = 1 if end - start > 180 else 0
    return f"M {x1:.2f},{y1:.2f} A {r},{r} 0 {large},1 {x2:.2f},{y2:.2f}"


def fork(fill):
    """A fork, upright, centered on x=128: tines at the top, handle at the bottom."""
    tines = "".join(f'<rect x="{x}" y="8" width="7" height="58" rx="3.5" fill="{fill}"/>'
                    for x in (107, 117, 132, 142))
    return f"""{tines}
      <path fill="{fill}" d="M 107,52 L 149,52 L 149,62 C 149,80 140,90 136,98 L 120,98
        C 116,90 107,80 107,62 Z"/>
      <rect x="119" y="92" width="18" height="150" rx="9" fill="{fill}"/>"""


def knife_blade(fill):
    return f'<path fill="{fill}" d="M 119,112 L 119,40 C 119,20 128,8 140,4 L 140,112 Z"/>'


def knife_handle(fill):
    return f'<rect x="117" y="108" width="24" height="134" rx="10" fill="{fill}"/>'


def outlined(shapes, width=10):
    # Each tool is drawn twice: a thick dark outline under, the fill over, so the parts
    # that overlap share one outline.
    return f'<g stroke="{OUTLINE}" stroke-width="{width}" stroke-linejoin="round">{shapes}</g>'


def fork_layers():
    return outlined(fork(OUTLINE)) + fork("url(#steel)")


def knife_layers():
    rivets = "".join(f'<circle cx="129" cy="{y}" r="3.5" fill="#d9dedc"/>' for y in (150, 196))
    return (outlined(knife_blade(OUTLINE) + knife_handle(OUTLINE))
            + knife_blade("url(#steel)")
            + '<path d="M 136,14 C 132,30 132,70 132,108" stroke="#f4f7f6" stroke-opacity="0.6" '
              'stroke-width="3" fill="none"/>'
            + knife_handle("url(#wood)") + rivets)


# The dial runs clockwise from slow (green, lower left) to fast (red, lower right).
DIAL_START, DIAL_END = 150, 390
DIAL_NEEDLE = 186


def dial():
    r, width = 46, 15
    span = (DIAL_END - DIAL_START) / 3
    colors = ("url(#slow)", "#e7c34a", "#d9542f")
    bands = "".join(
        f'<path d="{arc(r, DIAL_START + i * span + (1.5 if i else 0), DIAL_START + (i + 1) * span - (1.5 if i < 2 else 0))}" '
        f'stroke="{c}" stroke-width="{width}" fill="none"/>'
        for i, c in enumerate(colors))
    under = (f'<path d="{arc(r, DIAL_START, DIAL_END)}" stroke="{OUTLINE}" stroke-width="{width + 7}" '
             f'stroke-linecap="round" fill="none"/>')
    ends = "".join(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{width / 2}" fill="{c}"/>'
                   for (x, y), c in ((polar(r, DIAL_START), "#4f9a2a"), (polar(r, DIAL_END), "#d9542f")))
    tip = polar(50, DIAL_NEEDLE)
    left = polar(9, DIAL_NEEDLE - 90)
    right = polar(9, DIAL_NEEDLE + 90)
    tail = polar(14, DIAL_NEEDLE + 180)
    needle = (f'M {tip[0]:.2f},{tip[1]:.2f} L {left[0]:.2f},{left[1]:.2f} '
              f'L {tail[0]:.2f},{tail[1]:.2f} L {right[0]:.2f},{right[1]:.2f} Z')
    cx, cy = CENTER
    return f"""{under}{bands}{ends}
    <path d="{needle}" fill="#f3efe2" stroke="{OUTLINE}" stroke-width="5" stroke-linejoin="round"/>
    <circle cx="{cx}" cy="{cy}" r="11" fill="url(#hub)" stroke="{OUTLINE}" stroke-width="5"/>"""


def plate():
    cx, cy = CENTER
    return f"""
    <circle cx="{cx}" cy="{cy}" r="84" fill="url(#plateRim)" stroke="{OUTLINE}" stroke-width="10"/>
    <circle cx="{cx}" cy="{cy}" r="64" fill="url(#plateWell)" stroke="#a49d88" stroke-width="3"/>
    <path d="{arc(76, 200, 290)}" stroke="#ffffff" stroke-opacity="0.7" stroke-width="5"
          stroke-linecap="round" fill="none"/>"""


def emblem():
    """The 256x256 emblem: a crossed fork and knife behind a plate with a dial."""
    return f"""
    <g transform="rotate(-42 128 128)">{fork_layers()}</g>
    <g transform="rotate(42 128 128)">{knife_layers()}</g>
    {plate()}
    {dial()}"""


DEFS = """
  <defs>
    <linearGradient id="steel" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#e3e8e6"/><stop offset="0.55" stop-color="#aab4b1"/>
      <stop offset="1" stop-color="#7c8784"/>
    </linearGradient>
    <linearGradient id="wood" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#9b5f33"/><stop offset="1" stop-color="#5f3518"/>
    </linearGradient>
    <linearGradient id="plateRim" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#fbf7ea"/><stop offset="1" stop-color="#c9c1a7"/>
    </linearGradient>
    <radialGradient id="plateWell" cx="0.45" cy="0.4" r="0.7">
      <stop offset="0" stop-color="#f3eedd"/><stop offset="1" stop-color="#d4ccb2"/>
    </radialGradient>
    <linearGradient id="slow" x1="0" y1="1" x2="0" y2="0">
      <stop offset="0" stop-color="#4f9a2a"/><stop offset="1" stop-color="#8fd650"/>
    </linearGradient>
    <radialGradient id="hub" cx="0.4" cy="0.35" r="0.7">
      <stop offset="0" stop-color="#f2be4c"/><stop offset="1" stop-color="#b8741d"/>
    </radialGradient>
    <radialGradient id="bg" cx="0.5" cy="0.45" r="0.7">
      <stop offset="0" stop-color="#3b4636"/><stop offset="1" stop-color="#121611"/>
    </radialGradient>
    <linearGradient id="bar" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#8fd650"/><stop offset="1" stop-color="#4f9a2a"/>
    </linearGradient>
  </defs>"""


def icon_svg():
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">{DEFS}
  <rect x="4" y="4" width="248" height="248" rx="40" fill="url(#bg)" stroke="#0b0d0b" stroke-width="6"/>
  <g transform="translate(128 128) scale(0.9) translate(-128 -128)">{emblem()}</g>
</svg>
"""


def poster_svg():
    font = "font-family=\"Open Sans Condensed\" font-weight=\"800\""

    def title(text, y, size, spacing):
        common = f'x="256" y="{y}" text-anchor="middle" {font} font-size="{size}" letter-spacing="{spacing}"'
        return (f'<text {common} fill="#000" fill-opacity="0.55" transform="translate(0 4)">{text}</text>'
                f'<text {common} fill="#ece6d2">{text}</text>')

    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">{DEFS}
  <rect width="512" height="512" fill="url(#bg)"/>
  {title("CONFIGURABLE", 66, 42, 6)}
  {title("HUNGER", 136, 78, 6)}
  <g transform="translate(256 300) scale(1.18) translate(-128 -134)">{emblem()}</g>
  <text x="256" y="484" text-anchor="middle" {font} font-size="22" letter-spacing="4"
        fill="#bdb7a2">HUNGER RATE 1% – 1000% · OR OFF</text>
</svg>
"""


def render(svg_name, svg, png_path, size):
    svg_path = os.path.join(ART, svg_name)
    with open(svg_path, "w") as f:
        f.write(svg)
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", png_path, svg_path],
                   check=True)
    print(f"{os.path.relpath(png_path, REPO)}: {size}x{size}, {os.path.getsize(png_path)} bytes")


if __name__ == "__main__":
    render("icon.svg", icon_svg(), os.path.join(MOD, "icon.png"), 64)
    render("poster.svg", poster_svg(), os.path.join(MOD, "poster.png"), 512)
    render("poster.svg", poster_svg(), os.path.join(REPO, "preview.png"), 512)
    render("icon.svg", icon_svg(), os.path.join(ART, "icon.png"), 256)
