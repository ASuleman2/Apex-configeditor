"""Render Setting Details previews on the real Windows renderer, alone and as one sheet.

    python devtools\\preview_sheet.py                 every case, plus sheet.png
    python devtools\\preview_sheet.py fog aniso       only cases whose name contains these
    python devtools\\preview_sheet.py --out some\\dir

Loads LivePreview.qml by itself at the size the details panel gives it (577 x 333), sets
a setting key and value, waits for the canvas to paint, and grabs the window. Nothing
else of the app is loaded, no config file is read, and nothing is written outside --out.

This is a development tool. Nothing in the app imports it, so it cannot ship.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.environ.get("APEX_APP") or os.path.join(os.path.dirname(HERE), "apex_complete")   # APEX_APP: render another copy
PANEL_W, PANEL_H = 577, 333

# name, setting key, value, extra LivePreview properties, moment in its loop (0-1) or None
CASES = [
    ("fov-70",             "cl_fov",              "70", {}, None),
    ("fov-90",             "cl_fov",              "90", {}, None),
    ("fov-120",            "cl_fov",              "120", {}, None),
    ("resolution-native",  "resolution",          "", {"resWidth": 2560, "resHeight": 1440, "nativeWidth": 2560, "nativeHeight": 1440, "aspectName": "", "shapeRatio": 1.7778}, None),
    ("resolution-4x3-sharp", "resolution",        "", {"resWidth": 1920, "resHeight": 1440, "nativeWidth": 2560, "nativeHeight": 1440, "aspectName": "4:3", "shapeRatio": 1.3333}, None),
    ("resolution-4x3-performance", "resolution",  "", {"resWidth": 1440, "resHeight": 1080, "nativeWidth": 2560, "nativeHeight": 1440, "aspectName": "4:3", "shapeRatio": 1.3333}, None),
    ("resolution-16x10-1080p", "resolution",      "", {"resWidth": 1728, "resHeight": 1080, "nativeWidth": 1920, "nativeHeight": 1080, "aspectName": "16:10", "shapeRatio": 1.6}, None),
    ("resolution-custom",  "resolution",          "", {"resWidth": 1280, "resHeight": 960, "nativeWidth": 2560, "nativeHeight": 1440, "aspectName": "", "shapeRatio": 1.3333}, None),
    ("display-fullscreen", "display_mode",        "Fullscreen", {}, None),
    ("display-borderless", "display_mode",        "Borderless Window", {}, None),
    ("display-windowed",   "display_mode",        "Windowed", {}, None),
    ("stretched-off",      "stretched",           "0", {}, None),
    ("stretched-on",       "stretched",           "1", {}, None),
    ("vsync-off",          "mat_vsync_mode",      "0", {}, 0.30),
    ("vsync-double",       "mat_vsync_mode",      "1", {}, 0.30),
    ("vsync-triple",       "mat_vsync_mode",      "2", {}, 0.30),
    ("backbuffer-1",       "mat_backbuffer_count", "1", {}, 0.335),
    ("backbuffer-2",       "mat_backbuffer_count", "2", {}, 0.46),
    ("reflex-off",         "reflex",              "0", {}, 0.46),
    ("reflex-on",          "reflex",              "1", {}, 0.335),
    ("dvs-on-idle",        "dvs_enable",          "1", {}, 0.04),
    ("dvs-on-loaded",      "dvs_enable",          "1", {}, 0.50),
    ("dvs-off-loaded",     "dvs_enable",          "0", {}, 0.50),
    ("target-fps-60",      "dvs_target_fps",      "60", {}, None),
    ("target-fps-144",     "dvs_target_fps",      "144", {}, None),
    ("target-fps-default", "dvs_target_fps",      "default", {}, None),
    ("fps-cap-0",          "fps_cap",             "0", {}, None),
    ("fps-cap-144",        "fps_cap",             "144", {}, None),
    ("gamma-0.6",          "gamma",               "0.6", {}, None),
    ("gamma-1.0",          "gamma",               "1.0", {}, None),
    ("gamma-1.5",          "gamma",               "1.5", {}, None),
    ("volume-0",           "sound_volume",        "0", {}, None),
    ("volume-70",          "sound_volume",        "0.7", {}, None),
    ("volume-100",         "sound_volume",        "1", {}, None),
    ("reticle-red",        "reticle_color",       "255 0 0", {}, None),
    ("reticle-white",      "reticle_color",       "255 255 255", {}, None),
    ("debris-whole",       "cl_gib_allow",        "1", {}, 0.10),
    ("debris-on-breaking", "cl_gib_allow",        "1", {}, 0.50),
    ("debris-off-gone",    "cl_gib_allow",        "0", {}, 0.50),
    ("ragdoll-0",          "cl_ragdoll_maxcount", "0", {}, None),
    ("ragdoll-4",          "cl_ragdoll_maxcount", "4", {}, None),
    ("ragdoll-8",          "cl_ragdoll_maxcount", "8", {}, None),
]


def main():
    args = [a for a in sys.argv[1:]]
    out = os.path.join(HERE, "preview_out")
    if "--out" in args:
        i = args.index("--out")
        out = os.path.abspath(args[i + 1])
        del args[i:i + 2]
    wanted = [c for c in CASES if not args or any(a in c[0] for a in args)]
    os.makedirs(out, exist_ok=True)

    os.environ.setdefault("QT_QPA_PLATFORM", "windows")
    os.chdir(APP)
    from PyQt6.QtCore import Qt, QTimer, QUrl
    from PyQt6.QtGui import QColor, QFontDatabase, QGuiApplication
    from PyQt6.QtQuick import QQuickView

    app = QGuiApplication(sys.argv[:1])
    for font in ("GilmerBold.otf", "GilmerHeavy.otf", "GilmerMedium.otf"):
        QFontDatabase.addApplicationFont(os.path.join(APP, "fonts", font))

    view = QQuickView()
    view.setColor(QColor("#0b0d14"))
    view.setResizeMode(QQuickView.ResizeMode.SizeRootObjectToView)
    view.setSource(QUrl.fromLocalFile(os.path.join(APP, "LivePreview.qml")))
    if view.status() != QQuickView.Status.Ready:
        for err in view.errors():
            print("QML:", err.toString())
        return 1
    view.resize(PANEL_W, PANEL_H)
    # On screen but invisible: a window placed outside the desktop is never exposed, and a
    # canvas in a window that is not exposed is never asked to paint.
    view.setFlags(view.flags() | Qt.WindowType.FramelessWindowHint | Qt.WindowType.WindowStaysOnBottomHint)
    view.setOpacity(0.0)
    view.setPosition(40, 40)
    view.show()
    root = view.rootObject()
    saved = []

    def shoot(index):
        if index >= len(wanted):
            sheet(saved, out)
            app.quit()
            return
        name, key, value, extra, moment = wanted[index]
        # a looping preview is held at one moment so the still shows something telling
        root.setProperty("freeze", -1.0 if moment is None else float(moment))
        for prop, val in extra.items():
            root.setProperty(prop, val)
        root.setProperty("settingKey", key)
        root.setProperty("value", value)

        def grab():
            path = os.path.join(out, name + ".png")
            view.grabWindow().save(path)
            saved.append((name, path))
            print("rendered", name)
            shoot(index + 1)
        # long enough for value transitions and any one-shot motion to come to rest
        QTimer.singleShot(2100, grab)

    QTimer.singleShot(300, lambda: shoot(0))
    return app.exec()


def sheet(saved, out):
    """One image of every render, labelled, to judge the previews as a set."""
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError:
        print("Pillow not installed; individual renders only")
        return
    if not saved:
        return
    cols = 3 if len(saved) > 4 else 2
    pad, label_h = 28, 30
    rows = (len(saved) + cols - 1) // cols
    width = pad + cols * (PANEL_W + pad)
    height = pad + rows * (PANEL_H + label_h + pad)
    canvas = Image.new("RGB", (width, height), "#07090e")
    draw = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.truetype(os.path.join(APP, "fonts", "GilmerBold.otf"), 14)
    except OSError:
        font = ImageFont.load_default()
    for i, (name, path) in enumerate(saved):
        x = pad + (i % cols) * (PANEL_W + pad)
        y = pad + (i // cols) * (PANEL_H + label_h + pad)
        canvas.paste(Image.open(path).convert("RGB"), (x, y))
        draw.text((x + 2, y + PANEL_H + 8), name, fill="#8a92a2", font=font)
    target = os.path.join(out, "sheet.png")
    canvas.save(target)
    print("sheet", target)


if __name__ == "__main__":
    sys.exit(main())
