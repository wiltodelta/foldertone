"""Generate two albums, a later addition and a codec sampler with ffmpeg."""

import math
import subprocess
import sys
from pathlib import Path


def cover(path, night):
    """Draw a sunset over layered hills or a moonlit sea."""
    sky, horizon, sun, land = (
        ("171344", "789dff", "ffedb5", "110e38")
        if night else ("da305d", "ffb956", "fff4c0", "461148")
    )
    pixels = bytearray()
    wave = 15 if night else 54
    layers = [
        (blend(sky, land, (i + 1) / 5), [320 + i * 57 + wave * math.sin(x / 95 + i * 1.3) for x in range(600)])
        for i in range(5)
    ]
    sunlight = bytes.fromhex(sun)
    for y in range(600):
        background = blend(sky, horizon, min(y / 390, 1))
        for x in range(600):
            color = sunlight if (x - (384 if night else 220)) ** 2 + (y - 245) ** 2 < 118**2 else background
            for shade, heights in layers:
                if y > heights[x]:
                    color = shade
            pixels.extend(color)
    path.write_bytes(b"P6\n600 600\n255\n" + pixels)


def blend(a, b, t):
    return bytes(round(x + (y - x) * t) for x, y in zip(bytes.fromhex(a), bytes.fromhex(b)))


def song(path, codec, index, tags=()):
    path.parent.mkdir(parents=True, exist_ok=True)
    tone = f"sine=frequency={220 + index * 23}:duration={182 + index * 7 if tags else 30}"
    subprocess.run(["ffmpeg", "-v", "error", "-n", "-f", "lavfi", "-i", tone,
                    *tags, "-c:a", codec, str(path)], check=True)


def main(root):
    for album, artist, titles in [
        ("Sun Trails", "June Vale", ["Amber Skies", "Coast Road", "Into the Hills", "Slow Sun"]),
        ("Night Tide", "Echo Harbor", ["Afterglow", "Blue Hour", "Driftwood", "Low Moon", "West Wind"]),
    ]:
        art = root / f"{album}.ppm"
        cover(art, album == "Night Tide")
        for index, title in enumerate(titles, 1):
            folder = root if title == "Blue Hour" else root / "Road Trip" / album
            song(folder / f"{title}.mp3", "libmp3lame", index, [
                "-i", str(art), "-map", "0:a", "-map", "1:v", "-c:v", "mjpeg",
                "-disposition:v", "attached_pic", "-metadata", f"title={title}",
                "-metadata", f"album={album}", "-metadata", f"artist={artist}",
                "-metadata", f"track={index}",
            ])
    for index, (name, codec) in enumerate([
        ("AAC.m4a", "aac"), ("ALAC.m4a", "alac"), ("AIFF.aiff", "pcm_s16be"),
        ("FLAC.flac", "flac"), ("MP3.mp3", "libmp3lame"), ("WAV.wav", "pcm_s16le"),
    ]):
        song(root / "Audio Formats" / name, codec, index)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
