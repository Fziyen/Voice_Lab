"""Generates the Voice Lab app icons for iOS, Android, macOS and Windows from one drawing.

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
# The flag's white stripe on a white tile: a very light grey that still shows.
SOFT_GREY = (218, 222, 226)  # #dadee2
# Relative bar heights of the sound-wave mark.
BARS = [0.26, 0.48, 0.74, 1.0, 0.74, 0.48, 0.26]


# App icon variants the user can choose in Settings. "default" and
# "flag_light" keep the trans flag colours; "dark" and "light" are plain.
VARIANTS = {
    "default": {"background": INK, "bars": None},
    "flag_light": {"background": WHITE, "bars": None, "centre": SOFT_GREY},
    "dark": {"background": INK, "bars": WHITE},
    "light": {"background": WHITE, "bars": INK},
}
# Alternate icon names: iOS icon sets and Android launcher icons.
ALTERNATES = {
    "flag_light": ("AppIconFlagLight", "ic_launcher_flag_light"),
    "dark": ("AppIconDark", "ic_launcher_dark"),
    "light": ("AppIconLight", "ic_launcher_light"),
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
    colours = {**BAR_COLOURS, 0: style.get("centre", BAR_COLOURS[0])}
    for i, h in enumerate(BARS):
        x0 = left + i * (bar_w + gap)
        half = area * h / 2
        colour = (
            WHITE
            if mono
            else style["bars"] or colours[abs(i - n // 2)]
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
    """Google Play feature graphic, 1024 x 500, no alpha.

    Logo, name and tagline on the left; the real app (the dark practice
    screenshot from docs/screenshots) in a phone on the right; a soft
    trans-flag glow behind. Important content stays clear of the edges.
    """
    from PIL import ImageFilter

    w, h = 1024, 500
    s = 2  # supersample
    W, H = w * s, h * s
    img = Image.new("RGB", (W, H), INK)

    # Soft pink and blue glows.
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    g.ellipse([-260 * s, -220 * s, 520 * s, 560 * s], fill=TRANS_PINK + (46,))
    g.ellipse([560 * s, -120 * s, 1300 * s, 700 * s], fill=TRANS_BLUE + (52,))
    glow = glow.filter(ImageFilter.GaussianBlur(140 * s))
    img.paste(glow, (0, 0), glow)

    # A faint pitch line across the background, like the app's graph.
    import math

    line = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ld = ImageDraw.Draw(line)
    points = []
    for x in range(0, W + 1, 4 * s):
        t = x / W
        y = H * (0.62 - 0.11 * math.sin(t * math.pi * 3.2) - 0.05 * math.sin(t * math.pi * 9))
        points.append((x, y))
    ld.line(points, fill=WHITE + (22,), width=4 * s, joint="curve")
    img.paste(line, (0, 0), line)

    # Phone with the real app on the right, running off the bottom edge.
    shot_path = "docs/screenshots/practice-recording-dark.png"
    if os.path.exists(shot_path):
        shot = Image.open(shot_path).convert("RGB")
        ph = 560 * s
        pw = round(ph * shot.width / shot.height)
        bezel = 10 * s
        radius = 46 * s
        px, py = 662 * s, 46 * s
        frame = Image.new("RGBA", (pw + 2 * bezel, ph + 2 * bezel), (0, 0, 0, 0))
        fd = ImageDraw.Draw(frame)
        fd.rounded_rectangle(
            [0, 0, frame.width - 1, frame.height - 1],
            radius=radius + bezel,
            fill=(10, 12, 15, 255),
            outline=(70, 76, 84, 255),
            width=2 * s,
        )
        screen = shot.resize((pw, ph), Image.LANCZOS)
        mask = Image.new("L", (pw, ph), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, pw - 1, ph - 1], radius=radius, fill=255)
        frame.paste(screen, (bezel, bezel), mask)
        # Shadow under the phone.
        shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle(
            [px + 14 * s, py + 24 * s, px + frame.width + 14 * s, py + frame.height + 24 * s],
            radius=radius,
            fill=(0, 0, 0, 120),
        )
        shadow = shadow.filter(ImageFilter.GaussianBlur(26 * s))
        img.paste(shadow, (0, 0), shadow)
        img.paste(frame, (px, py), frame)

    # Logo, name and tagline on the left.
    # The app icon itself: rounded tile with a hairline edge.
    tile = rounded(draw_mark(132 * s, 0.6), 0.23)
    edge = Image.new("RGBA", tile.size, (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle(
        [0, 0, tile.width - 1, tile.height - 1],
        radius=tile.width * 0.23,
        outline=(255, 255, 255, 40),
        width=2 * s,
    )
    tile.paste(edge, (0, 0), edge)
    img.paste(tile, (78 * s, 104 * s), tile)
    d = ImageDraw.Draw(img)
    d.text((76 * s, 262 * s), "Voice Lab", font=_font(78 * s, bold=True), fill=WHITE)
    d.text(
        (79 * s, 360 * s),
        "Private pitch & resonance practice",
        font=_font(29 * s),
        fill=(176, 183, 192),
    )
    img = img.resize((w, h), Image.LANCZOS)
    img.save("docs/store/play-feature-graphic-1024x500.png", optimize=True)


def store():
    os.makedirs("docs/store", exist_ok=True)
    save_rgb(draw_mark(512, 0.56), "docs/store/play-icon-512.png")
    save_rgb(draw_mark(1024, 0.56), "docs/store/app-store-icon-1024.png")
    feature_graphic()


def ios_alternates(variants=ALTERNATES):
    """Single-size (1024 px) alternate app icon sets; Xcode generates every
    size from them (ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES)."""
    base = "ios/Runner/Assets.xcassets"
    for variant in variants:
        name = ALTERNATES[variant][0]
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


def android_alternates(variants=ALTERNATES):
    """The alternate launcher icons (ic_launcher_<variant>), legacy, round and
    adaptive."""
    res = "android/app/src/main/res"
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for variant in variants:
        name = ALTERNATES[variant][1]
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
        colour = "#%02X%02X%02X" % VARIANTS[variant]["background"]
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


def macos():
    """macOS does not mask app icons, so the artwork carries its own shape:
    Apple's grid puts an 824 px rounded tile on a 1024 px transparent canvas,
    with a soft shadow below it."""
    from PIL import ImageFilter

    base = "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    canvas, body = 1024, 824
    offset = (canvas - body) // 2
    tile = rounded(draw_mark(body, 0.56), 0.225)
    shadow = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [offset, offset + 12, offset + body - 1, offset + body + 11],
        radius=body * 0.225,
        fill=(0, 0, 0, 90),
    )
    master = shadow.filter(ImageFilter.GaussianBlur(14))
    master.paste(tile, (offset, offset), tile)
    contents = json.load(open(os.path.join(base, "Contents.json")))
    for name in {image["filename"] for image in contents["images"]}:
        px = int(name.rsplit("_", 1)[1].split(".")[0])
        master.resize((px, px), Image.LANCZOS).save(
            os.path.join(base, name), optimize=True
        )


def windows():
    """Windows shows the .ico as is: a rounded tile with a small margin, in
    every size the shell asks for (taskbar, title bar, Explorer)."""
    canvas = 256
    tile = rounded(draw_mark(240, 0.56), 0.2)
    master = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    master.paste(tile, (8, 8), tile)
    master.save(
        "windows/runner/resources/app_icon.ico",
        sizes=[(n, n) for n in (16, 20, 24, 32, 40, 48, 64, 256)],
    )


def flutter_previews(variants=VARIANTS):
    """Small previews for the App icon picker in Settings."""
    os.makedirs("assets/app_icons", exist_ok=True)
    for variant in variants:
        rounded(draw_mark(192, 0.56, variant=variant), 0.22).save(
            f"assets/app_icons/{variant}.png", optimize=True
        )


if __name__ == "__main__":
    ios()
    ios_alternates()
    android()
    android_alternates()
    macos()
    windows()
    flutter_previews()
    store()
    print("Icons written.")
