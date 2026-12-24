#!/usr/bin/env python3
"""Build assets/fonts/NotoSansJP-subset.woff2, the font bundled with the app.

Flutter Web cannot use the fonts installed on the device. Without a bundled
font it downloads Noto from Google Fonts in small pieces while the user reads,
so the text shows up late and again and again. The subset holds the characters
that the question banks and the UI use. Any other character still falls back to
Google Fonts, so the app keeps working when this file is out of date.

Run it again after adding many new questions:

    pip install fonttools brotli
    python3 scripts/build_app_font.py path/to/NotoSansJP[wght].ttf

Source font: https://github.com/google/fonts/tree/main/ofl/notosansjp
"""
import json
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "assets/fonts/NotoSansJP-subset.woff2"
# Weights that the app uses: FontWeight.w400 to FontWeight.w900.
WEIGHT_RANGE = (400, 900)
RANGES = [
    (0x0020, 0x007E),  # ASCII
    (0x00A0, 0x017F),  # Latin-1 and Latin Extended-A
    (0x01A0, 0x01B0),  # Vietnamese horn letters
    (0x1EA0, 0x1EF9),  # Vietnamese tone marks
    (0x2010, 0x2027),  # General punctuation
    (0x3000, 0x30FF),  # Japanese punctuation, hiragana, katakana
    (0xFF01, 0xFF5E),  # Full-width forms
]


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, list):
        for item in value:
            yield from strings(item)
    elif isinstance(value, dict):
        for item in value.values():
            yield from strings(item)


def used_characters():
    characters = {chr(code) for low, high in RANGES for code in range(low, high + 1)}
    banks = sorted(ROOT.glob("scraped/*/*_all.json"))
    if not banks:
        sys.exit("No question banks found in scraped/")
    for path in banks:
        for text in strings(json.loads(path.read_text())["questions"]):
            characters.update(text)
    for path in ROOT.glob("lib/**/*.dart"):
        characters.update(path.read_text())
    return characters


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    font = TTFont(sys.argv[1])
    supported = font.getBestCmap()

    options = subset.Options()
    options.layout_features = ["ccmp", "locl", "mark", "mkmk", "kern"]
    options.hinting = False
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]  # 13 and 14 hold the license
    options.notdef_outline = True
    subsetter = subset.Subsetter(options)
    subsetter.populate(
        unicodes=[ord(char) for char in used_characters() if ord(char) in supported]
    )
    subsetter.subset(font)

    font = instancer.instantiateVariableFont(font, {"wght": WEIGHT_RANGE})
    font.flavor = "woff2"
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    font.save(OUTPUT)
    print(f"{OUTPUT.relative_to(ROOT)}: {OUTPUT.stat().st_size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
