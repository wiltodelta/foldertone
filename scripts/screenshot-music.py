"""Generate four albums, a later addition and a codec sampler with ffmpeg."""

import functools
import math
import subprocess
import sys
from pathlib import Path


SIZE = 600


def hills(x, y, night):
    """A sunset over layered hills or a moonlit sea."""
    sky, horizon, sun, land = (
        ("171344", "789dff", "ffedb5", "110e38")
        if night else ("da305d", "ffb956", "fff4c0", "461148")
    )
    wave = 15 if night else 54
    color = blend(sky, horizon, min(y / 390, 1))
    if math.hypot(x - (384 if night else 220), y - 245) < 118:
        color = bytes.fromhex(sun)
    for i in range(5):
        if y > 320 + i * 57 + wave * math.sin(x / 95 + i * 1.3):
            color = blend(sky, land, (i + 1) / 5)
    return color


def arches(x, y):
    """Nested arches, like doorways into a lit room."""
    colors = ["0d3b45", "17616a", "f7a58b", "ffd3b0", "e4576b", "4a1842"]
    reach = math.hypot(x - 300, y - 330) if y < 330 else abs(x - 300)
    return bytes.fromhex(colors[min(5, max(0, int((290 - reach) // 46 + 1)))])


def peaks(x, y):
    """Pale morning mountains."""
    color = blend("9fdcd8", "fff1c9", min(y / 420, 1))
    if math.hypot(x - 430, y - 150) < 58:
        color = bytes.fromhex("ffffff")
    for shade, top, slope, center in [
        ("6fb7b0", 215, 0.75, 180), ("3f8d8c", 280, 0.6, 450), ("1f5d66", 390, 0.5, 120), ("123c49", 455, 0.35, 420),
    ]:
        if y > top + slope * abs(x - center):
            color = bytes.fromhex(shade)
    return color


COVERS = {
    "Night Tide": lambda x, y: hills(x, y, True),
    "Sun Trails": lambda x, y: hills(x, y, False),
    "Velvet Room": arches,
    "Wide Open": peaks,
}


def cover(path, draw):
    pixels = b"".join(draw(x, y) for y in range(SIZE) for x in range(SIZE))
    path.write_bytes(b"P6\n%d %d\n255\n" % (SIZE, SIZE) + pixels)


@functools.cache
def blend(a, b, t):
    return bytes(round(x + (y - x) * t) for x, y in zip(bytes.fromhex(a), bytes.fromhex(b)))


def song(path, codec, index, art, title, artist, *extra):
    path.parent.mkdir(parents=True, exist_ok=True)
    tone = f"sine=frequency={220 + index * 23}:duration={182 + index * 7}"
    subprocess.run(["ffmpeg", "-v", "error", "-n", "-f", "lavfi", "-i", tone,
                    "-i", str(art), "-map", "0:a", "-map", "1:v", "-c:v", "mjpeg",
                    "-disposition:v", "attached_pic", "-metadata", f"title={title}",
                    "-metadata", f"artist={artist}", *extra, "-c:a", codec, str(path)], check=True)


def main(root):
    for album, artist, titles in [
        ("Sun Trails", "June Vale", ["Amber Skies", "Coast Road", "Into the Hills", "Slow Sun"]),
        ("Night Tide", "Echo Harbor", ["Afterglow", "Blue Hour", "Driftwood", "Low Moon", "West Wind"]),
        ("Velvet Room", "Nina Frost", ["Slow Dance", "Red Curtain", "After Hours", "Last Call", "Neon Rain"]),
        ("Wide Open", "The Lanterns", ["First Light", "Cold Air", "Long Way Up"]),
    ]:
        art = root / f"{album}.ppm"
        cover(art, COVERS[album])
        for index, title in enumerate(titles, 1):
            folder = root if title == "Blue Hour" else root / "Road Trip" / album
            song(folder / f"{title}.mp3", "libmp3lame", index, art, title, artist,
                 "-metadata", f"album={album}", "-metadata", f"track={index}")
    # No album tag: the sampler stays one plain list of songs. WAV holds neither a cover
    # nor an artist the app reads, so it would show as "Unknown Artist".
    for index, (title, artist, album, suffix, codec) in enumerate([
        ("City Lights", "Nina Frost", "Velvet Room", "flac", "flac"),
        ("Golden Hour", "June Vale", "Sun Trails", "m4a", "alac"),
        ("Night Ferry", "Echo Harbor", "Night Tide", "mp3", "libmp3lame"),
        ("Open Road", "The Lanterns", "Wide Open", "m4a", "aac"),
        ("Paper Moon", "Nina Frost", "Velvet Room", "aiff", "pcm_s16be"),
    ]):
        label = {"aac": "AAC", "alac": "ALAC"}.get(codec, suffix.upper())
        name = f"{title} ({label})"
        song(root / "Audio Formats" / f"{name}.{suffix}", codec, index, root / f"{album}.ppm", name, artist,
             *(["-write_id3v2", "1"] if suffix == "aiff" else []))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
