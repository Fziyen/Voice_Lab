"""Generates the Voice Lab app icons for iOS and Android from one drawing.

Run from the repository root:  python3 tool/icon/generate_icons.py
Requires Pillow. Output overwrites the platform icon files in place.
"""
import json
import os
from PIL import Image, ImageDraw

INK = (31, 35, 40)  # #1f2328, matches the app's dark ink
WHITE = (255, 255, 255)
# Transgender pride flag colours, read outward from the centre bar like the
# flag's stripes: white in the middle, then pink, then blue at the edges.
TRANS_BLUE = (91, 206, 250)  # #5bcefa
TRANS_PINK = (245, 169, 184)  # #f5a9b8
BAR_COLOURS = {0: WHITE, 1: TRANS_PINK, 2: TRANS_BLUE, 3: TRANS_BLUE}
# Relative bar heights of the sound-wave mark.
BARS = [0.26, 0.48, 0.74, 1.0, 0.74, 0.48, 0.26]


# App icon variants the user can choose in Settings. "default" keeps the
# trans flag colours; the other two are plain.
VARIANTS = {
    "default": {"background": INK, "bars": None},
    "dark": {"background": INK, "bars": WHITE},
    "light": {"background": WHITE, "bars": INK},
}


def draw_mark(size, box, transparent=False, mono=False, variant="default"):
    """Bars centred in `box` (fraction of the canvas they may occupy)."""
    s = size * 4  # supersample for smooth edges
    style = VARIANTS[variant]
    img = Image.new(
        "RGBA", (s, s), (0, 0, 0, 0) if transparent else style["background"] + (255,)
    )
    d = ImageDraw.Draw(img)
    area = s * box
    n = len(BARS)
    gap_ratio = 0.62  # gap relative to bar width
    bar_w = area / (n + (n - 1) * gap_ratio)
    gap = bar_w * gap_ratio
    left = (s - area) / 2
    cy = s / 2
    for i, h in enumerate(BARS):
        x0 = left + i * (bar_w + gap)
        half = area * h / 2
        colour = (
            WHITE
            if mono
            else style["bars"] or BAR_COLOURS[abs(i - n // 2)]
        )
        d.rounded_rectangle(
            [x0, cy - half, x0 + bar_w, cy + half],
            radius=bar_w / 2,
            fill=colour + (255,),
        )
    return img.resize((size, size), Image.LANCZOS)


def save_rgb(img, path):
    """App Store icons must not contain an alpha channel."""
    img.convert("RGB").save(path, "PNG", optimize=True)


def ios():
    base = "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    master = draw_mark(1024, 0.56)
    contents = json.load(open(os.path.join(base, "Contents.json")))
    done = set()
    for image in contents["images"]:
        name = image["filename"]
        if name in done:
            continue
        done.add(name)
        pts = float(image["size"].split("x")[0])
        px = round(pts * int(image["scale"].rstrip("x")))
        save_rgb(master.resize((px, px), Image.LANCZOS), os.path.join(base, name))


def rounded(img, radius_ratio):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, img.size[0] - 1, img.size[1] - 1],
        radius=img.size[0] * radius_ratio,
        fill=255,
    )
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def circle(img):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).ellipse([0, 0, img.size[0] - 1, img.size[1] - 1], fill=255)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def android():
    res = "android/app/src/main/res"
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, scale in densities.items():
        folder = os.path.join(res, f"mipmap-{name}")
        os.makedirs(folder, exist_ok=True)
        legacy = round(48 * scale)
        rounded(draw_mark(legacy, 0.56), 0.18).save(
            os.path.join(folder, "ic_launcher.png"), optimize=True
        )
        circle(draw_mark(legacy, 0.5)).save(
            os.path.join(folder, "ic_launcher_round.png"), optimize=True
        )
        # Adaptive icon layers are 108 dp; keep the mark inside the 66 dp
        # safe zone so every launcher mask shape shows it whole.
        layer = round(108 * scale)
        draw_mark(layer, 0.40, transparent=True).save(
            os.path.join(folder, "ic_launcher_foreground.png"), optimize=True
        )
        draw_mark(layer, 0.40, transparent=True, mono=True).save(
            os.path.join(folder, "ic_launcher_monochrome.png"), optimize=True
        )
    anydpi = os.path.join(res, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
"""
    for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        open(os.path.join(anydpi, name), "w").write(xml)
    open(os.path.join(res, "values", "ic_launcher_background.xml"), "w").write(
        """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#1F2328</color>
</resources>
"""
    )


def _font(size, bold=False):
    from PIL import ImageFont

    for path in (
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    ):
        if os.path.exists(path):
            font = ImageFont.truetype(path, size)
            try:
                font.set_variation_by_name("Semibold" if bold else "Regular")
            except Exception:
                pass
            return font
    return ImageFont.load_default()


def feature_graphic():
    """Google Play feature graphic, 1024 x 500, no alpha."""
    w, h = 1024, 500
    img = Image.new("RGB", (w, h), INK)
    mark = draw_mark(300, 0.62)
    img.paste(mark, (80, (h - 300) // 2))
    d = ImageDraw.Draw(img)
    d.text((420, 170), "Voice Lab", font=_font(92, bold=True), fill=WHITE)
    d.text(
        (424, 290),
        "Private, on-device voice practice",
        font=_font(36),
        fill=(145, 152, 161),
    )
    img.save("docs/store/play-feature-graphic-1024x500.png", optimize=True)


def store():
    os.makedirs("docs/store", exist_ok=True)
    save_rgb(draw_mark(512, 0.56), "docs/store/play-icon-512.png")
    save_rgb(draw_mark(1024, 0.56), "docs/store/app-store-icon-1024.png")
    feature_graphic()


def ios_alternates():
    """Single-size (1024 px) alternate app icon sets; Xcode generates every
    size from them (ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES)."""
    base = "ios/Runner/Assets.xcassets"
    for variant, name in (("dark", "AppIconDark"), ("light", "AppIconLight")):
        folder = os.path.join(base, f"{name}.appiconset")
        os.makedirs(folder, exist_ok=True)
        save_rgb(draw_mark(1024, 0.56, variant=variant), os.path.join(folder, "icon-1024.png"))
        json.dump(
            {
                "images": [
                    {
                        "filename": "icon-1024.png",
                        "idiom": "universal",
                        "platform": "ios",
                        "size": "1024x1024",
                    }
                ],
                "info": {"author": "xcode", "version": 1},
            },
            open(os.path.join(folder, "Contents.json"), "w"),
            indent=2,
        )


def android_alternates():
    """ic_launcher_dark / ic_launcher_light, legacy, round and adaptive."""
    res = "android/app/src/main/res"
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for variant in ("dark", "light"):
        name = f"ic_launcher_{variant}"
        for density, scale in densities.items():
            folder = os.path.join(res, f"mipmap-{density}")
            legacy = round(48 * scale)
            rounded(draw_mark(legacy, 0.56, variant=variant), 0.18).save(
                os.path.join(folder, f"{name}.png"), optimize=True
            )
            circle(draw_mark(legacy, 0.5, variant=variant)).save(
                os.path.join(folder, f"{name}_round.png"), optimize=True
            )
            layer = round(108 * scale)
            draw_mark(layer, 0.40, transparent=True, variant=variant).save(
                os.path.join(folder, f"{name}_foreground.png"), optimize=True
            )
        anydpi = os.path.join(res, "mipmap-anydpi-v26")
        colour = "#1F2328" if variant == "dark" else "#FFFFFF"
        xml = f"""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/{name}_background" />
    <foreground android:drawable="@mipmap/{name}_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
"""
        for suffix in ("", "_round"):
            open(os.path.join(anydpi, f"{name}{suffix}.xml"), "w").write(xml)
        open(os.path.join(res, "values", f"{name}_background.xml"), "w").write(
            f"""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="{name}_background">{colour}</color>
</resources>
"""
        )


def flutter_previews():
    """Small previews for the App icon picker in Settings."""
    os.makedirs("assets/app_icons", exist_ok=True)
    for variant in VARIANTS:
        rounded(draw_mark(192, 0.56, variant=variant), 0.22).save(
            f"assets/app_icons/{variant}.png", optimize=True
        )


if __name__ == "__main__":
    ios()
    ios_alternates()
    android()
    android_alternates()
    flutter_previews()
    store()
    print("Icons written.")
