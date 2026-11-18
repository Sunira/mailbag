#!/usr/bin/env python3
"""Draws Mailbag's default pen pal portraits as SVGs in the asset catalog.

Five for women, five for men and five neutral ones (used for non-binary pen pals
and when no gender is set). Flat shapes in the app's palette: no gradients.

    python3 scripts/make-avatars.py
"""
import json
import os

ROOT = os.path.join(os.path.dirname(__file__), "..", "Mailbag", "Resources", "Assets.xcassets", "Avatars")

INK = "#1F2A44"
PAPER = "#F6F1E7"
CHEEK = "#E88C7D"

BACKGROUNDS = ["#DCE4F0", "#F1DDD8", "#DDE8DD", "#F3EAC9", "#E6DFEE"]
SKINS = ["#F5D6C0", "#E8B896", "#C98E67", "#8D5A3B", "#F1C9A5"]
HAIRS = {"dark": "#2B2118", "brown": "#6B4226", "blonde": "#C9973F", "red": "#A0452E", "black": "#1B1B22", "grey": "#B8B2A7"}
SHIRTS = ["#2F5DA8", "#C8453A", "#2E7A57", "#1F2A44", "#D9A441"]


def ears(skin):
    return (f'<ellipse cx="65" cy="98" rx="7" ry="10" fill="{skin}"/>'
            f'<ellipse cx="135" cy="98" rx="7" ry="10" fill="{skin}"/>')


def shoulders(shirt, skin):
    return (f'<rect x="88" y="118" width="24" height="32" rx="6" fill="{skin}"/>'
            f'<path d="M28 205 C28 162 58 144 100 144 C142 144 172 162 172 205 Z" fill="{shirt}"/>'
            f'<path d="M86 144 Q100 160 114 144 Z" fill="{skin}"/>')


def head(skin):
    return f'<ellipse cx="100" cy="94" rx="34" ry="38" fill="{skin}"/>'


def face(smile=True, glasses=False):
    out = (f'<circle cx="87" cy="96" r="3.6" fill="{INK}"/>'
           f'<circle cx="113" cy="96" r="3.6" fill="{INK}"/>'
           f'<circle cx="80" cy="108" r="6" fill="{CHEEK}" opacity="0.35"/>'
           f'<circle cx="120" cy="108" r="6" fill="{CHEEK}" opacity="0.35"/>')
    if smile:
        out += f'<path d="M91 112 Q100 120 109 112" stroke="{INK}" stroke-width="3" fill="none" stroke-linecap="round"/>'
    if glasses:
        out += (f'<circle cx="87" cy="96" r="10" stroke="{INK}" stroke-width="2.6" fill="none"/>'
                f'<circle cx="113" cy="96" r="10" stroke="{INK}" stroke-width="2.6" fill="none"/>'
                f'<path d="M97 95 Q100 92 103 95" stroke="{INK}" stroke-width="2.6" fill="none"/>')
    return out


# Each hairstyle returns (behind the head, in front of the head).
def long_hair(c):
    return (f'<path d="M60 92 C56 50 80 44 100 44 C120 44 144 50 140 92 L146 166 C128 176 72 176 54 166 Z" fill="{c}"/>',
            f'<path d="M64 90 C62 58 80 50 100 50 C122 50 138 60 136 90 C126 74 110 68 96 68 C82 70 70 78 64 90 Z" fill="{c}"/>')


def bob(c):
    return (f'<path d="M58 96 C54 54 80 46 100 46 C120 46 146 54 142 96 L144 128 C128 136 72 136 56 128 Z" fill="{c}"/>',
            f'<path d="M64 84 C64 58 82 50 100 50 C118 50 136 58 136 84 L120 80 L100 82 L80 80 Z" fill="{c}"/>')


def bun(c):
    return (f'<circle cx="100" cy="46" r="19" fill="{c}"/>',
            f'<path d="M64 88 C62 60 80 52 100 52 C120 52 138 60 136 88 C128 70 112 66 100 66 C88 66 72 70 64 88 Z" fill="{c}"/>')


def curly_long(c):
    puffs = [(64, 70), (74, 54), (92, 46), (110, 46), (127, 54), (137, 70), (58, 92), (142, 92),
             (58, 114), (142, 114), (62, 136), (138, 136), (70, 154), (130, 154)]
    behind = "".join(f'<circle cx="{x}" cy="{y}" r="15" fill="{c}"/>' for x, y in puffs)
    front = "".join(f'<circle cx="{x}" cy="{y}" r="11" fill="{c}"/>' for x, y in [(76, 66), (92, 60), (108, 60), (124, 66)])
    return behind, front


def two_puffs(c):
    behind = (f'<circle cx="58" cy="76" r="17" fill="{c}"/>'
              f'<circle cx="142" cy="76" r="17" fill="{c}"/>')
    front = f'<path d="M64 88 C62 60 80 52 100 52 C120 52 138 60 136 88 C124 76 76 76 64 88 Z" fill="{c}"/>'
    return behind, front


def crop(c):
    return ("", f'<path d="M65 84 C63 56 82 50 100 50 C118 50 137 56 135 84 C130 70 114 64 100 64 C86 64 70 70 65 84 Z" fill="{c}"/>')


def side_part(c):
    return ("", f'<path d="M64 88 C60 54 84 46 104 48 C126 50 140 62 136 86 C130 70 118 62 100 64 C90 70 76 78 64 88 Z" fill="{c}"/>')


def curly_short(c):
    puffs = [(70, 72), (80, 58), (94, 52), (108, 52), (121, 58), (131, 72)]
    return ("", "".join(f'<circle cx="{x}" cy="{y}" r="12" fill="{c}"/>' for x, y in puffs))


def beard(c):
    behind, front = crop(c)
    front += f'<path d="M66 100 C68 130 84 136 100 136 C116 136 132 130 134 100 C126 114 116 118 100 118 C84 118 74 114 66 100 Z" fill="{c}"/>'
    front += f'<path d="M90 114 Q100 110 110 114 Q100 119 90 114 Z" fill="{c}"/>'
    return behind, front


def receding(c):
    return ("", f'<path d="M64 98 C62 76 66 66 74 62 L76 84 Z" fill="{c}"/>'
                f'<path d="M136 98 C138 76 134 66 126 62 L124 84 Z" fill="{c}"/>')


def tousled(c):
    return ("", f'<path d="M64 88 C60 60 74 46 92 48 L96 40 L104 48 L114 42 L116 52 C132 54 140 68 136 88 '
                f'C128 74 118 70 110 72 L104 64 L98 72 C86 70 72 76 64 88 Z" fill="{c}"/>')


def beanie(c, hat="#2F5DA8"):
    return ("", f'<path d="M64 80 C64 52 82 42 100 42 C118 42 136 52 136 80 Z" fill="{hat}"/>'
                f'<rect x="60" y="74" width="80" height="14" rx="7" fill="{PAPER}"/>'
                f'<circle cx="100" cy="38" r="8" fill="{PAPER}"/>'
                f'<path d="M66 92 L70 86 L76 92 Z" fill="{c}"/><path d="M134 92 L130 86 L124 92 Z" fill="{c}"/>')


def buzz(c):
    return ("", f'<path d="M66 82 C66 58 82 54 100 54 C118 54 134 58 134 82 C126 72 114 68 100 68 C86 68 74 72 66 82 Z" fill="{c}" opacity="0.85"/>')


def chin_length(c):
    return (f'<path d="M60 94 C56 54 80 46 100 46 C120 46 144 54 140 94 L138 120 L124 118 L76 118 L62 120 Z" fill="{c}"/>',
            f'<path d="M64 90 C66 58 84 50 104 50 C124 52 138 62 136 82 C120 80 100 72 86 62 C80 72 72 82 64 90 Z" fill="{c}"/>')


def swoop(c):
    return ("", f'<path d="M64 90 C60 56 82 46 102 48 C124 50 140 60 136 80 C116 82 96 76 84 68 C78 76 70 84 64 90 Z" fill="{c}"/>')


# (name, hairstyle, hair colour, skin, background, shirt, glasses, smile)
AVATARS = {
    "woman": [
        (long_hair, "brown", 0, 1, 0, False, True),
        (bob, "dark", 2, 3, 1, False, True),
        (bun, "blonde", 4, 2, 2, True, True),
        (curly_long, "black", 3, 0, 4, False, True),
        (two_puffs, "red", 1, 4, 3, False, True),
    ],
    "man": [
        (crop, "dark", 1, 0, 1, False, True),
        (side_part, "blonde", 0, 2, 3, False, True),
        (curly_short, "black", 3, 4, 2, False, True),
        (beard, "brown", 2, 1, 0, False, False),
        (receding, "grey", 4, 3, 4, True, True),
    ],
    "neutral": [
        (tousled, "brown", 4, 2, 0, False, True),
        (beanie, "dark", 1, 3, 1, False, True),
        (buzz, "black", 3, 1, 4, True, True),
        (chin_length, "red", 0, 4, 1, False, True),
        (swoop, "blonde", 2, 0, 2, False, True),
    ],
}


def svg(style, hair, skin, background, shirt, glasses, smile):
    behind, front = style(HAIRS[hair])
    body = (f'<circle cx="100" cy="100" r="100" fill="{BACKGROUNDS[background]}"/>'
            f'<g clip-path="url(#c)">{behind}{shoulders(SHIRTS[shirt], SKINS[skin])}{ears(SKINS[skin])}'
            f'{head(SKINS[skin])}{face(smile, glasses)}{front}</g>')
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 200 200">'
            '<defs><clipPath id="c"><circle cx="100" cy="100" r="100"/></clipPath></defs>'
            f'{body}</svg>\n')


def main():
    os.makedirs(ROOT, exist_ok=True)
    with open(os.path.join(ROOT, "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": True}}, f, indent=2)
    for group, avatars in AVATARS.items():
        for i, spec in enumerate(avatars, start=1):
            name = f"{group}-{i}"
            folder = os.path.join(ROOT, f"{name}.imageset")
            os.makedirs(folder, exist_ok=True)
            with open(os.path.join(folder, f"{name}.svg"), "w") as f:
                f.write(svg(*spec))
            with open(os.path.join(folder, "Contents.json"), "w") as f:
                json.dump({
                    "images": [{"filename": f"{name}.svg", "idiom": "universal"}],
                    "info": {"author": "xcode", "version": 1},
                    "properties": {"preserves-vector-representation": True},
                }, f, indent=2)
    print(f"Wrote {sum(len(a) for a in AVATARS.values())} avatars to {os.path.normpath(ROOT)}")


if __name__ == "__main__":
    main()
