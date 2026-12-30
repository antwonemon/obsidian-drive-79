#!/usr/bin/env python3
"""Package the committed branding masters; Pillow is an offline dependency."""
import sys
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
logo = Image.open(ROOT / "docs/media/logo.png").convert("RGBA")
menu = Image.open(ROOT / "Resources/MenuBarCar.png").convert("RGBA")
if logo.size != (1024, 1024):
    raise ValueError("App icon master must be 1024 x 1024")
if menu.size != (136, 72) or menu.getchannel("A").getextrema() != (0, 255):
    raise ValueError("Menu bar master must be 136 x 72 with transparent and opaque pixels")
if any(channel.getextrema() != (0, 0) for channel in menu.split()[:3]):
    raise ValueError("Menu bar master must be a black template")
logo.save(ROOT / "Resources/ObsidianDrive.icns", format="ICNS")

if "--preview" in sys.argv:
    preview = Image.new("RGB", (200, 60), (21, 23, 24))
    ImageDraw.Draw(preview).rectangle((100, 0, 199, 59), fill=(237, 237, 238))
    for x, color in [(50, (244, 244, 245, 255)), (150, (20, 22, 23, 255))]:
        im = Image.new("RGBA", menu.size, color)
        im.putalpha(menu.getchannel("A"))
        im = im.resize((24, 13), Image.Resampling.LANCZOS)
        preview.paste(im, (x - 12, 23), im)
    preview.save(ROOT / "menu-bar-preview.png")

