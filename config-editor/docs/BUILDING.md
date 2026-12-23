# Building from source

These are the exact steps and versions release 1.1.0 was built with, on Windows 11 x64.

1. **Install Python 3.14.3** (64-bit) from python.org and confirm it:

   ```
   python --version
   ```

2. **Install the pinned build dependencies** from the repo root:

   ```
   pip install -r requirements.txt
   ```

   That is PyQt6 6.10.2, PyQt6-Qt6 6.10.2, PyQt6_sip 13.11.0, Nuitka 4.2.1 and pillow
   12.1.1. Pillow is only used by `build_icon.py`; the app itself needs PyQt6 alone.

   Nuitka compiles the app to C, so it needs a C compiler: **Visual Studio Build Tools
   2022** with the "Desktop development with C++" workload (MSVC 14.44 and the Windows 11
   SDK were used). The first build also lets Nuitka download Dependency Walker into its
   own cache, which it uses to find the DLLs the app needs. Neither ends up in the app.

3. **Run from source** to check the checkout works before packaging:

   ```
   cd apex_complete
   python main.py
   ```

4. **Build the app** with Nuitka, in standalone mode (a plain folder, not a single
   self-extracting file). `build.bat` runs exactly this and then moves the result into
   place:

   ```
   cd apex_complete
   python -m nuitka --standalone --msvc=latest --assume-yes-for-downloads ^
     --enable-plugin=pyqt6 --include-qt-plugins=qml ^
     --windows-console-mode=disable --windows-icon-from-ico=app_icon.ico ^
     --output-filename=ConfigEditor.exe --output-dir=build ^
     --include-data-files=Desktop_1_ui.qml=Desktop_1_ui.qml ^
     --include-data-files=LivePreview.qml=LivePreview.qml ^
     --include-data-files=ExtrasTab.qml=ExtrasTab.qml ^
     --include-data-files=app_icon.ico=app_icon.ico ^
     --include-data-dir=assets=assets --include-data-dir=images=images ^
     --include-data-dir=previews=previews --include-data-dir=fonts=fonts ^
     --company-name="Config Editor" --product-name="Config Editor" ^
     --file-description="Config Editor" ^
     --file-version=1.1.0.0 --product-version=1.1.0.0 ^
     main.py
   move build\main.dist dist\ConfigEditor
   ```

   Output: `apex_complete/dist/ConfigEditor/ConfigEditor.exe`, about 185 MB for the
   whole folder. There is no obfuscation, packing or encryption step: the Python source
   is compiled, and Qt, the QML files, the previews and the fonts are copied in as they
   are.

   Release 1.0.0 was packaged with PyInstaller. 1.1.0 moved to Nuitka because several
   antivirus engines flag PyInstaller's shared launcher stub on sight, whatever it
   carries; a compiled executable has no such stub.

5. **Build the installer** with [Inno Setup 6.7.1](https://jrsoftware.org/isdl.php),
   from `apex_complete`:

   ```
   "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer.iss
   ```

   Output: `apex_complete/installer/ConfigEditor-Setup-1.1.0.exe`.

6. **Build the portable zip**, also from `apex_complete`:

   ```
   python make_portable_zip.py
   ```

   Output: `apex_complete/installer/ConfigEditor-1.1.0-portable.zip`, holding
   `ConfigEditor.exe`, `README.txt` and the app's own files at the root of the archive.

## Why a rebuild will not match the published SHA-256

A rebuild gives you a working app, but not a byte-identical one, so its SHA-256 will not
match the hash on the release page. That is expected and it is not a sign that anything
is wrong.

The compiler and linker stamp the moment of the build into `ConfigEditor.exe`, so that
file differs on every run even when nothing about the source has changed. The installer
and the portable zip both carry that file, and both also record the modification time of
everything they package, so their hashes move with it. Inno Setup itself is
deterministic: given the same `dist/ConfigEditor` and the same `installer.iss` it
compiles to identical bytes every time. It is the compile step that makes a rebuild
differ, not the packaging step.

To check a published build against your own, compare contents rather than hashes:

1. Install the published installer, or unzip the published portable build, and do the
   same with what you built.
2. Diff the two app folders. The Qt libraries, the `.qml` files, the previews and the
   fonts are copied in unchanged, so those should match byte for byte. (On a checkout
   with Unix line endings the `.qml` and `.svg` files differ by line endings only.)
   `ConfigEditor.exe` will not match, for the reason above.
3. For the code itself, compare `main.py`, `settings_database.py` and the three `.qml`
   files against the `v1.1.0` tag in this repo. That is the source the release was built
   from.
