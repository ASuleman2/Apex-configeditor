"""Build the portable zip from an existing build of the app.

    cd apex_complete
    python make_portable_zip.py

Reads dist/ConfigEditor and writes installer/ConfigEditor-<version>-portable.zip
with ConfigEditor.exe, README.txt and the app's own files at the root of the archive.
"""

import os
import zipfile

VERSION = "1.1.0"
SRC = os.path.join("dist", "ConfigEditor")
README = "portable_README.txt"
OUT = os.path.join("installer", f"ConfigEditor-{VERSION}-portable.zip")


def main():
    if not os.path.isdir(SRC):
        raise SystemExit(f"{SRC} not found. Build the app first (build.bat).")
    os.makedirs("installer", exist_ok=True)
    if os.path.exists(OUT):
        os.remove(OUT)

    files = []
    for dirpath, dirnames, filenames in os.walk(SRC):
        dirnames.sort()
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            files.append((full, os.path.relpath(full, SRC).replace(os.sep, "/")))

    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        z.write(README, "README.txt")
        for full, rel in files:
            z.write(full, rel)

    size = os.path.getsize(OUT)
    print(f"{OUT}  {len(files) + 1} entries  {size} bytes ({size / 1048576:.2f} MB)")


if __name__ == "__main__":
    main()
