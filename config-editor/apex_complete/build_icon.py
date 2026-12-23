"""Generate app_icon.ico for the Windows build from the real Config Editor mark.
Runs automatically from build.bat. Needs Pillow (pip install Pillow)."""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
MARK = os.path.join(HERE, "assets", "logo_mark.png")   # white vector mark on transparent, 512px
OUT = os.path.join(HERE, "app_icon.ico")

SIZE = 256
BG = (11, 13, 20)          # #0b0d14, the app background


def generate():
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # rounded dark square, same corner feel as the window
    pad = 8
    draw.rounded_rectangle([pad, pad, SIZE - pad, SIZE - pad], radius=52, fill=BG)
    # the mark, centred, ~60% of the tile
    mark = Image.open(MARK).convert("RGBA")
    target = int(SIZE * 0.6)
    mark = mark.resize((target, target), Image.LANCZOS)
    img.alpha_composite(mark, ((SIZE - target) // 2, (SIZE - target) // 2))
    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    img.save(OUT, format="ICO", sizes=sizes)
    print(f"Created {OUT}")


if __name__ == "__main__":
    generate()
