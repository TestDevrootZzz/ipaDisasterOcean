#!/usr/bin/env python3
"""Generate opaque iOS AppIcon PNGs (no alpha) from the Android adaptive-icon artwork."""
import base64, io, json, os
from PIL import Image, ImageFilter

here = os.path.dirname(os.path.abspath(__file__))
dst = os.path.join(here, "..", "DisasterOcean", "Assets.xcassets", "AppIcon.appiconset")
src = Image.open(io.BytesIO(base64.b64decode(open(os.path.join(here, "icon-src.png.b64")).read()))).convert("RGBA")
bg = Image.new("RGBA", src.size, (6, 18, 28, 255))   # #06121c
bg.alpha_composite(src)
big = bg.convert("RGB").resize((1024, 1024), Image.LANCZOS).filter(ImageFilter.UnsharpMask(radius=2, percent=60, threshold=2))

contents = json.load(open(os.path.join(dst, "Contents.json")))
done = set()
for img in contents["images"]:
    fn = img["filename"]
    if fn in done:
        continue
    px = int(fn.split("-")[1].split(".")[0])
    out = big if px == 1024 else big.resize((px, px), Image.LANCZOS)
    out.save(os.path.join(dst, fn), format="PNG")
    assert out.mode == "RGB" and out.size == (px, px)
    done.add(fn)
    print("icon", fn, out.size, out.mode)
