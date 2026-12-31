#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow>=12.3", "playwright>=1.60"]
# ///
"""Draw the App Store frames and the GitHub social preview from `screenshots/` in Chrome.

The frames use the system font and share one landscape, which runs on from frame to frame.
The social preview needs FONTS, a folder with Alegreya (upright and italic), Alegreya Sans
and JetBrains Mono Medium as WOFF2 or TTF, all under the SIL Open Font License.
Usage: scripts/draw-store-images.py [--fonts FONTS] [--only NAME ...]
"""

import argparse
import base64
import io
import math
import re
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
STORE = ROOT / "metadata" / "screenshots" / "en-US"
CARD = ROOT / "assets" / "social-preview.png"
WIDTH, HEIGHT = 1320, 2868
FACES = {
    "alegreya-latin-wght-normal": "font-family:Alegreya;font-weight:400 900",
    "alegreya-latin-wght-italic": "font-family:Alegreya;font-weight:400 900;font-style:italic",
    "alegreya-sans-latin-400-normal": "font-family:'Alegreya Sans'",
    "JetBrainsMono-Medium": "font-family:'JetBrains Mono'",
}

# Capture, headline, text, footer.
FRAMES = {
    "1-sync": ("new-song", ["Add a folder once.", "New songs join in."],
               ["Save music to that iCloud Drive folder from any", "device, and it’s in your playlist."],
               "Automatic iCloud Drive sync. No ads."),
    "2-no-ads": ("player", ["No ads.", "No subscriptions."],
                 ["No account and no tracking either.", "Just a music player for your own songs."],
                 "Missing covers are found online."),
    "3-formats": ("formats", ["FLAC, MP3, ALAC", "all play offline"],
                  ["Every audio format iPhone supports,", "with songs kept on your iPhone."],
                  "Also plays AAC, M4A, WAV and AIFF."),
    "4-playlists": ("library", ["Every folder", "is a playlist"],
                    ["Your albums, artists and covers,", "with songs from every subfolder."],
                    "Your files stay where they are."),
    "5-album": ("album", ["Albums play", "in order"],
                ["Tap a cover to hear the record", "the way it was made."],
                "Shuffle and repeat when you want them."),
}


def data(path):
    kind = {".png": "image/png", ".woff2": "font/woff2", ".ttf": "font/ttf"}[path.suffix]
    return f"data:{kind};base64,{base64.b64encode(path.read_bytes()).decode()}"


def shot(name):
    return data(ROOT / "screenshots" / f"{name}.png")


def phone(name, x, y, width, bezel, line, angle=0):
    scale = width / WIDTH
    height, radius = HEIGHT * scale, width / 8
    return f"""<g transform="rotate({angle} {x + width / 2} {y + height / 2})">
<rect x="{x - bezel}" y="{y - bezel}" width="{width + 2 * bezel}" height="{height + 2 * bezel}"
  rx="{radius + bezel}" fill="#0E0A17" stroke="{line}" stroke-width="{max(1.5, bezel / 5)}"/>
<clipPath id="{name}"><rect x="{x}" y="{y}" width="{width}" height="{height}" rx="{radius}"/></clipPath>
<g clip-path="url(#{name})"><image href="{shot(name)}" x="{x}" y="{y}" width="{width}" height="{height}"/></g>
<rect x="{x + width / 2 - 189 * scale}" y="{y + 42 * scale}" width="{378 * scale}" height="{111 * scale}"
  rx="{55.5 * scale}" fill="#000"/></g>"""


def icon(x, y, size):
    layers = ""
    for name, color in (("back", "#D5C3FF"), ("front", "#FFFFFF"), ("wave", "#5832BC")):
        source = (ROOT / "Foldertone/AppIcon.icon/Assets" / f"{name}.svg").read_text()
        layers += re.sub(r"</?svg[^>]*>", "", source).replace('fill="white"', f'fill="{color}"')
    return f"""<svg x="{x}" y="{y}" width="{size}" height="{size}" viewBox="0 0 1024 1024">
<linearGradient id="icon" x2="0" y2="1"><stop stop-color="#B085FF"/><stop offset="1" stop-color="#5832BC"/></linearGradient>
<rect width="1024" height="1024" rx="230" fill="url(#icon)"/>{layers}</svg>"""


def landscape(index):
    """One night sea under a low moon, as wide as all the frames; each shows its own part."""
    total = WIDTH * len(FRAMES)
    waves = ""
    for i, color in enumerate(["#8B5FE6", "#6A3FD0", "#4C2AA6", "#331C78", "#1F1150"]):
        base, height = 1840 + i * 205, 150 - i * 16
        points = " ".join(
            f"{x},{base + height * math.sin(x / (430 - i * 32) + i * 1.9) + 50 * math.sin(x / 187 + i):.0f}"
            for x in range(0, total + 1, 20)
        )
        waves += f'<polygon points="0,{HEIGHT} {points} {total},{HEIGHT}" fill="{color}"/>'
    return f"""<linearGradient id="sky" x2="0" y2="1"><stop stop-color="#160C33"/><stop offset=".3" stop-color="#37208A"/>
<stop offset=".55" stop-color="#8E5BEA"/><stop offset=".72" stop-color="#FFB3C7"/></linearGradient>
<linearGradient id="moon" x2="0" y2="1"><stop stop-color="#FFF8E0"/><stop offset="1" stop-color="#FFD9A0"/></linearGradient>
<rect width="{WIDTH}" height="{HEIGHT}" fill="url(#sky)"/>
<g transform="translate({-index * WIDTH})"><circle cx="{WIDTH}" cy="1330" r="400" fill="url(#moon)"/>
<circle cx="{WIDTH * 4}" cy="1330" r="400" fill="url(#moon)"/>{waves}</g>"""


def lines(texts, y, step, style):
    return "".join(f'<text x="660" y="{y + i * step}" text-anchor="middle" {style}>{text}</text>' for i, text in enumerate(texts))


def sync_story(x, top, scale):
    """The new file in its folder, and the row it becomes in the playlist."""
    row_top, row_height, zoom = 2101, 175, 1200 / WIDTH
    height = row_height * zoom
    y = top + (row_top + row_height / 2) * scale - height / 2
    files = ""
    for i, (name, note) in enumerate([("Afterglow.mp3", ""), ("Blue Hour.mp3", "Just added")]):
        at = 936 + i * 104
        if note:
            files += f"""<rect x="72" y="{at - 62}" width="826" height="96" rx="26" fill="#6040CD"/>
<text x="872" y="{at}" text-anchor="end" font-size="32" font-weight="600" fill="#E4D8FF">{note}</text>"""
        color = "#FFFFFF" if note else "#1B1433"
        files += f"""<path d="M112 {at - 4}v-34l26 -6v34" fill="none" stroke="{color}" stroke-width="5"/>
<circle cx="105" cy="{at - 3}" r="8" fill="{color}"/><circle cx="131" cy="{at - 9}" r="8" fill="{color}"/>
<text x="168" y="{at}" font-size="40" font-weight="{600 if note else 500}" fill="{color}">{name}</text>"""
    return f"""<g filter="url(#lift)"><rect x="48" y="720" width="874" height="378" rx="52" fill="#FBFAFF"/></g>
<svg x="80" y="742" width="104" height="104" viewBox="150 220 724 600"><g fill="#8E68F0">
<path d="M232 300h220l70 70h270q48 0 48 48v306q0 48-48 48H232q-48 0-48-48V348q0-48 48-48z"/></g></svg>
<text x="200" y="792" font-size="42" font-weight="700" fill="#1B1433">Night Tide</text>
<text x="200" y="836" font-size="31" font-weight="500" fill="#6B6285">iCloud Drive  ›  Road Trip</text>{files}
<path d="M922 1026 C1290 1026 1262 1500 1240 {y - 70}" fill="none" stroke="#FF7FA8" stroke-width="13" stroke-linecap="round"/>
<path d="M1200 {y - 98} L1238 {y - 46} L1284 {y - 90}" fill="none" stroke="#FF7FA8" stroke-width="13"
  stroke-linecap="round" stroke-linejoin="round"/>
<g filter="url(#lift)"><rect x="60" y="{y - 10}" width="1200" height="{height + 32}" rx="48" fill="#F2F2F7"/></g>
<svg x="80" y="{y}" width="1160" height="{height}" viewBox="22 {row_top} {WIDTH - 44} {row_height}">
<image href="{shot("new-song")}" width="{WIDTH}" height="{HEIGHT}"/></svg>"""


def frame(name):
    capture, headline, text, footer = FRAMES[name]
    width, top = 940, 700
    x = (WIDTH - width) / 2
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}">
<filter id="lift" x="-20%" y="-30%" width="140%" height="180%"><feDropShadow dy="22" stdDeviation="26" flood-color="#160C33" flood-opacity=".5"/></filter>
{landscape(list(FRAMES).index(name))}
{icon(482, 76, 92)}<text x="594" y="141" font-size="56" font-weight="650" letter-spacing="-1.5" fill="#FFF">Foldertone</text>
{lines(headline, 330, 144, 'font-size="138" font-weight="760" letter-spacing="-3.5" fill="#FFF"')}
{lines(text, 566, 62, 'font-size="50" font-weight="500" letter-spacing="-.6" fill="#EAE2FF"')}
<g filter="url(#lift)">{phone(capture, x, top, width, 16, "#A594D8")}</g>
{sync_story(x, top, width / WIDTH) if capture == "new-song" else ""}
{lines([footer], 2816, 0, 'font-size="50" font-weight="600" letter-spacing="-.5" fill="#FFF"')}</svg>"""


def card():
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="640">
<linearGradient id="wash" x2="0" y2="1"><stop stop-color="#231934"/><stop offset="1" stop-color="#150F20"/></linearGradient>
<rect width="1280" height="640" fill="url(#wash)"/>
<clipPath id="inset"><rect x="24.5" y="24.5" width="1231" height="591"/></clipPath>
<g clip-path="url(#inset)">{phone("library-dark", 984, 120, 240, 6, "#5B4C80", 3)}
{phone("player-dark", 722, 72, 256, 6, "#5B4C80", -3)}</g>
<rect x="24.5" y="24.5" width="1231" height="591" fill="none" stroke="#D3C0F9" stroke-opacity=".22"/>
{icon(72, 72, 64)}
<g font-family="Alegreya"><text x="154" y="116" font-weight="700" font-size="38" fill="#F2F4F7">Foldertone</text>
<g font-size="76" letter-spacing="-1.1"><text x="72" y="272" font-weight="800" fill="#F2F4F7">Add a folder once,</text>
<text x="72" y="352" font-weight="700" font-style="italic" fill="#D3C0F9">new songs join in</text></g></g>
<g font-family="Alegreya Sans" font-size="29" fill="#CFC8DC">
<text x="72" y="418">Play FLAC, MP3 and more from iCloud Drive</text><text x="72" y="456">and the Files app on iPhone.</text></g>
<text x="72" y="566" font-family="JetBrains Mono" font-size="17" fill="#A79FB8">by Victor Kuznetsov · wiltodelta.com</text></svg>"""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--fonts", type=Path)
    parser.add_argument("--only", nargs="+", choices=[*FRAMES, "social-preview"])
    args = parser.parse_args()
    names = args.only or [*FRAMES, *(["social-preview"] if args.fonts else [])]
    faces = ""
    if "social-preview" in names:
        for stem, style in FACES.items():
            files = [p for p in (args.fonts or Path()).glob(f"{stem}.*") if p.suffix in {".woff2", ".ttf"}]
            if not args.fonts or not files:
                parser.error(f"The social preview needs {stem} in --fonts")
            faces += f"@font-face{{{style};src:url({data(files[0])})}}"
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(channel="chrome")
        for name in names:
            is_card = name == "social-preview"
            width, height = (1280, 640) if is_card else (WIDTH, HEIGHT)
            page = browser.new_page(viewport={"width": width, "height": height}, device_scale_factor=2 if is_card else 1)
            page.set_content(f"<style>{faces}body{{margin:0;font-family:-apple-system,BlinkMacSystemFont}}svg{{display:block}}</style>{card() if is_card else frame(name)}")
            page.evaluate("document.fonts.ready")
            # App Store Connect refuses an alpha channel.
            image = Image.open(io.BytesIO(page.screenshot(timeout=120_000))).convert("RGB")
            target = CARD if is_card else STORE / f"{name}.png"
            target.parent.mkdir(parents=True, exist_ok=True)
            image.resize((width, height), Image.Resampling.LANCZOS).save(target)
            page.close()
        browser.close()


if __name__ == "__main__":
    main()
