@echo off
echo === Config Editor - Build ===
echo.

:: Generate icon (requires Pillow)
echo [1/2] Generating app icon...
python build_icon.py
if errorlevel 1 (
    echo ERROR: Icon generation failed. Install Pillow: pip install Pillow
    pause
    exit /b 1
)

:: Compile with Nuitka. Standalone, not onefile: a plain folder with ConfigEditor.exe in it.
:: The two version numbers are the app's own; keep them in step with APP_VERSION in main.py.
echo [2/2] Compiling with Nuitka...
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
if errorlevel 1 (
    echo ERROR: Nuitka build failed.
    pause
    exit /b 1
)

:: Nuitka names its output after the script. The installer and the zip read dist\ConfigEditor.
if exist dist\ConfigEditor rmdir /s /q dist\ConfigEditor
if not exist dist mkdir dist
move build\main.dist dist\ConfigEditor >nul

echo.
echo === Build complete! ===
echo Output: dist\ConfigEditor\ConfigEditor.exe
pause
