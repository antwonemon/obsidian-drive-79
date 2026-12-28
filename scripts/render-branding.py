#!/usr/bin/env python3
"""Generate minimal original branding from our 1979 coupe model proportions.
Requires Pillow for offline asset regeneration only. No runtime dependency.
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
# Hand-refine the original mesh side elevation into a clean small-size mark.
# The 2.27 m wheelbase, classic fastback roof, tall front fender and short
# overhangs follow our own 1979 model; omit mirrors and mechanical detail.
# Draw curves at 4x resolution, then resample for smooth edges.
SCALE = 4
body = Image.new("L", (1024*SCALE, 350*SCALE))
draw = ImageDraw.Draw(body)

def shape(commands, fill=255):
    pts = []
    for c in commands:
        if len(c) == 2:
            p = c
            pts.append(p)
        else:
            x0,y0=pts[-1]
            x1,y1,x2,y2,x3,y3=c
            for i in range(1,33):
                t=i/32; u=1-t
                pts.append((u*u*u*x0+3*u*u*t*x1+3*u*t*t*x2+t*t*t*x3,
                            u*u*u*y0+3*u*u*t*y1+3*u*t*t*y2+t*t*t*y3))
    draw.polygon([(round(x*SCALE),round(y*SCALE)) for x,y in pts],fill=fill)

# Outer body: right-facing front, fastback rear at left. Wheel bays break
# up the lower rocker instead of leaving a blocky rectangle.
shape([
 (37,232),(40,214,46,197,60,187),(89,171,143,156,205,145),
 (272,111,305,67,387,44),(439,27,503,24,551,32),
 (603,41,639,68,684,128),(703,148,721,152,740,151),
 (801,150,850,144,902,157),(940,170,956,187,968,207),
 (986,210),(996,219,996,235,986,243),(974,258),(934,268),
 (898,269),(897,222,864,187,816,187),(770,187,736,222,735,269),
 (328,269),(325,221,290,187,243,187),(197,187,162,221,160,269),
 (88,269),(65,258),(47,251),(33,244),(37,232)
])
# Window cutouts and narrow pillar; the smooth rear quarter glass follows the
# roof sweep, and the longer door glass tapers into the windshield.
shape([(240,145),(285,112,324,71,384,55),(400,50),(399,142),(240,145)],0)
shape([(414,50),(461,36,519,36,548,43),(594,51,626,80,663,134),(665,145),(414,143),(414,50)],0)
for x in (243,816):
    draw.ellipse(tuple(round(v*SCALE) for v in (x-70,196,x+70,336)),fill=255)
    draw.ellipse(tuple(round(v*SCALE) for v in (x-27,239,x+27,293)),fill=0)
mask = body.crop(body.getbbox())

def fit_mask(w,h):
    ratio = min(w/mask.width, h/mask.height)
    return mask.resize((round(mask.width*ratio),round(mask.height*ratio)),Image.Resampling.LANCZOS)

# Template is black with alpha; AppKit renders it in the system menu-bar color.
menu = Image.new("RGBA",(136,72))
mark=fit_mask(126,64)
menu.paste((0,0,0,255),((136-mark.width)//2,(72-mark.height)//2),mark)
# Paste with alpha directly avoids double premultiplication on thin edges.
alpha=Image.new("L",menu.size)
alpha.paste(mark,((136-mark.width)//2,(72-mark.height)//2))
menu.putalpha(alpha)
menu.save(ROOT/"Resources/MenuBarCar.png",optimize=True)

# restrained charcoal-green tile, white cutout and very subtle rim.
S=1024
bg=Image.new("RGBA",(S,S))
tile=Image.new("L",(S,S)); ImageDraw.Draw(tile).rounded_rectangle((56,56,968,968),radius=210,fill=255)
field=Image.new("RGBA",(S,S))
pix=field.load()
for y in range(S):
    t=y/(S-1)
    col=tuple(round(a+(b-a)*t) for a,b in zip((37,50,47),(14,20,20)))
    for x in range(S): pix[x,y]=(*col,255)
field.putalpha(tile);bg.alpha_composite(field)
outline=Image.new("RGBA",(S,S));ImageDraw.Draw(outline).rounded_rectangle((57,57,967,967),radius=209,outline=(139,164,154,76),width=2)
bg.alpha_composite(outline)
mark=fit_mask(805,380)
car=Image.new("RGBA",mark.size,(236,243,239,255));car.putalpha(mark)
bg.alpha_composite(car,((S-mark.width)//2,(S-mark.height)//2-5))
bg.save(ROOT/"docs/media/logo.png",optimize=True)
bg.save(ROOT/"Resources/ObsidianDrive.icns",format="ICNS")

# A 2x dark/light menu bar proof for design review.
preview=Image.new("RGB",(480,130),(21,23,24))
ImageDraw.Draw(preview).rectangle((240,0,480,130),fill=(237,237,238))
for x,color in [(120,(244,244,245,255)),(360,(20,22,23,255))]:
    im=Image.new("RGBA",menu.size,color); im.putalpha(menu.getchannel("A"))
    preview.paste(im,(x-68,29),im)
if "--preview" in sys.argv:
    preview.save(ROOT/"menu-bar-preview.png")
