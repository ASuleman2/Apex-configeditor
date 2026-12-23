"""Turn dropped in-game screenshots into the editor's preview captures.

    python devtools\\capture_intake.py <folder>            convert and install every capture found
    python devtools\\capture_intake.py <folder> --dry-run  say what would be installed, install nothing

Drop PNG (or JPG) screenshots into a folder, named for the setting and the value they were
taken at, in either form:

    stream_memory_8GB.png          option name, as the editor shows it (case does not matter)
    stream_memory_3000000.png      raw value, as videoconfig.txt holds it
    r_lod_switch_scale_1.0.png     a slider's value
    mat_forceaniso_Off.png

Each becomes apex_complete/previews/<key>_<raw value>.webp, at most 2400 px wide, which is
what getPreviewImage looks for. A setting's pictures are compared against each other in the
app, so every shot for one setting must be the same spot, the same camera, the same time of
day, with the HUD hidden and the weapon out of frame.

This is a development tool. Nothing in the app imports it, so it cannot ship.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.join(os.path.dirname(HERE), "apex_complete")
PREVIEWS = os.path.join(APP, "previews")
MAX_WIDTH = 2400
QUALITY = 88


def settings():
    sys.path.insert(0, APP)
    from settings_database import SETTINGS_DATABASE
    out = {}
    for tab in SETTINGS_DATABASE.values():
        out.update(tab)
    return out


def resolve(stem, db):
    """(key, raw value) for a file stem, or (None, reason)."""
    matches = [k for k in db if stem.lower().startswith(k.lower() + "_")]
    if not matches:
        return None, "no setting key at the start of the name"
    key = max(matches, key=len)
    tail = stem[len(key) + 1:]
    setting = db[key]
    values = setting.get("values") or {}
    for label, raw in values.items():
        if isinstance(raw, dict):
            continue
        if tail.lower() in (label.lower(), str(raw).lower()):
            return key, str(raw)
    if "range" in setting:
        try:
            number = float(tail)
        except ValueError:
            return None, f"'{tail}' is not a number for the {setting['name']} slider"
        step = setting["range"].get("step", 1)
        return key, (str(int(number)) if float(step).is_integer() else f"{number:.1f}")
    if values:
        names = ", ".join(l for l, r in values.items() if not isinstance(r, dict))
        return None, f"'{tail}' is not one of {setting['name']}'s values ({names})"
    return None, f"{setting['name']} has no values to name a capture by"


def main():
    args = sys.argv[1:]
    dry = "--dry-run" in args
    args = [a for a in args if a != "--dry-run"]
    if not args or not os.path.isdir(args[0]):
        print(__doc__)
        return 1
    folder = args[0]
    try:
        from PIL import Image
    except ImportError:
        print("Pillow is needed: pip install Pillow")
        return 1
    db = settings()
    plan, problems = [], []
    for name in sorted(os.listdir(folder)):
        stem, ext = os.path.splitext(name)
        if ext.lower() not in (".png", ".jpg", ".jpeg", ".webp"):
            continue
        key, value = resolve(stem, db)
        if key is None:
            problems.append(f"  {name}: {value}")
            continue
        plan.append((name, key, value, os.path.join(PREVIEWS, f"{key}_{value}.webp")))
    for name, key, value, target in plan:
        exists = " (replaces the current one)" if os.path.exists(target) else ""
        print(f"  {name} -> previews/{os.path.basename(target)}{exists}")
    if problems:
        print("Not understood:")
        print("\n".join(problems))
    if dry or not plan:
        return 0 if plan else 1
    os.makedirs(PREVIEWS, exist_ok=True)
    for name, key, value, target in plan:
        image = Image.open(os.path.join(folder, name)).convert("RGB")
        if image.width > MAX_WIDTH:
            image = image.resize((MAX_WIDTH, round(image.height * MAX_WIDTH / image.width)), Image.LANCZOS)
        image.save(target, "WEBP", quality=QUALITY, method=6)
        print(f"installed {os.path.basename(target)}  {image.width}x{image.height}  {os.path.getsize(target) // 1024} KB")
    print("Open the setting in the editor: the new capture shows at its value and in the compare.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
