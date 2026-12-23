# Config Editor

A desktop app for editing Apex Legends video settings, including settings beyond
Apex's normal menu. Presets, real in-game previews you can drag to compare,
launch options, FOV, crosshair color, NVIDIA Reflex, and named profiles.

Windows, Python + PyQt6 with a QML front end.

## Screenshots

The Performance tab covers LOD and fade distance, dynamic resolution, and the FPS
target it holds to:

![The Performance tab](docs/performance-tab.png)

The Extras tab builds your launch options as you toggle them, ready to paste into
Steam or the EA app:

![The Extras tab, showing launch options](docs/extras-launch-options.png)

Presets, with a preview and the reasoning for each one:

![The Competitive preset selected](docs/presets.png)

**Download:** [apexconfigeditor.com/install](https://apexconfigeditor.com/install).
The installer and portable zip are served from the site, and both are also attached to
the [v1.1.0 release](https://codeberg.org/configeditor/config-editor/releases/tag/v1.1.0)
here. Their SHA-256 hashes are listed below.

The installer, `ConfigEditor-Setup-1.1.0.exe` (79 MB), walks through first run:

```
6ccaf4c0db517c3af11b284b9a534bccdd952416b2d8447aa21582c5eee8402b
```

The portable build,
[`ConfigEditor-1.1.0-portable.zip`](https://dl.apexconfigeditor.com/ConfigEditor-1.1.0-portable.zip)
(79 MB), is the same app files with no installer. Unzip it anywhere, run
`ConfigEditor.exe`, and delete the folder to uninstall:

```
ea2d243bb6d4b075dba652c218825499fbfd5e1465237bbc99fd5731a5eae5aa
```

Check either one against the hash above it with:

```
certutil -hashfile ConfigEditor-Setup-1.1.0.exe SHA256
```

Both files are built from this repo; [docs/BUILDING.md](docs/BUILDING.md) has the exact
versions and commands if you want to rebuild them yourself.

Both are scanned clean on VirusTotal, installer 0/67 and portable zip 0/62 detections:
[installer](https://www.virustotal.com/gui/file/6ccaf4c0db517c3af11b284b9a534bccdd952416b2d8447aa21582c5eee8402b),
[portable zip](https://www.virustotal.com/gui/file/ea2d243bb6d4b075dba652c218825499fbfd5e1465237bbc99fd5731a5eae5aa)

Both are unsigned, so Windows will show "Windows protected your PC". Click
**More info**, then **Run anyway**.

## What it touches

The complete, measured list is in [docs/WHAT_IT_TOUCHES.md](docs/WHAT_IT_TOUCHES.md). In short:

Game files, all in your Apex settings folder (`Saved Games\Respawn\Apex`):

- `local/videoconfig.txt`: graphics, textures, shadows, effects, performance and display.
- `profile/profile.cfg` (or `local/profile.cfg`): field of view, reticle color and the
  Quality of life settings.
- `local/settings.cfg`: only the Hide HUD key bind and NVIDIA Reflex, which is where Apex
  itself keeps them. Every other line in that file is left exactly as it was.

Before the first change it copies each one to `<name>.apexeditor.bak`, and there's a
one-click restore in the Extras tab. Lock Config File sets the read-only attribute on
videoconfig.txt. No game files are patched; these are the same plain-text settings files
the game writes itself.

Its own files:

- `~/.apex_config_editor_state.json`: the connected folder, game path and launch options.
- `~/.apex_config_editor_profiles.json`: Saved Profiles, if you use them.
- `%LOCALAPPDATA%\ConfigEditor\apex_editor.log`: Qt's own messages, rewritten on each launch.
- `%LOCALAPPDATA%\ConfigEditor\cache`: compiled copies of the interface files, which Qt
  writes by itself to start faster. Safe to delete.
- Any file you choose yourself when exporting or importing settings.

To find the game for Launch it reads the registry and Steam's `libraryfolders.vdf`. The
values read are Apex's `Install Dir` under `HKLM\SOFTWARE\Respawn\Apex` (and its
`WOW6432Node` twin), and Steam's `SteamExe` and `SteamPath` under
`HKCU\Software\Valve\Steam`, falling back to `InstallPath` under
`HKLM\SOFTWARE\Valve\Steam` (and its `WOW6432Node` twin). It never writes to or changes the Windows Registry. Launch starts `steam.exe -applaunch 1172470` or the game
exe directly, and Apply looks for `r5apex.exe` in the process list so it can warn you while
Apex is open.

On launch it fetches `https://apexconfigeditor.com/version.json` to see whether a newer
version is out; turn that off in Extras → Check For Updates. It is the only request the app
makes on its own, and it sends no data about you or your settings: the request carries
nothing but the app version in its User-Agent header. While making that request,
Python's own HTTP library reads your Windows proxy setting, as any program that respects
a proxy does. The Discord link opens in your browser only when you click it.

## Discord

Questions, bugs, feature requests: **[discord.gg/KSdJpRMt93](https://discord.gg/KSdJpRMt93)**

## Running from source

```bash
pip install PyQt6
cd apex_complete
python main.py
```

Or double-click `apex_complete/run.bat` on Windows.

To build the standalone `.exe`, the installer and the portable zip yourself, follow
[docs/BUILDING.md](docs/BUILDING.md); it lists the exact versions the release was
built with.

## Layout

```
apex_complete/          the app
  main.py               backend: config parsing, presets, profiles, launching
  Desktop_1_ui.qml      main UI
  LivePreview.qml       drawn previews for settings that are a number or a shape (FOV, resolution, V-Sync)
  ExtrasTab.qml         launch options, in-game options, Hide HUD key, crosshair, Reflex, profiles, config lock, backups
  settings_database.py  the settings, presets and descriptions
  previews/             real in-game captures, one per value, shown with a drag-to-compare
devtools/               development only, never imported by the app or included in a build
```

## License

MIT, see [LICENSE](LICENSE).

## Links

- Website: [apexconfigeditor.com](https://apexconfigeditor.com)
- Discord: [discord.gg/KSdJpRMt93](https://discord.gg/KSdJpRMt93)
- YouTube: [@ApexConfigEditor](https://www.youtube.com/@ApexConfigEditor)
