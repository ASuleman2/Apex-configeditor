# What Config Editor touches

Everything Config Editor 1.1.0 reads, writes, starts or connects to. The list was
measured, not written from memory: a Python audit hook recorded every file open, copy,
delete, registry call, process start and network call while every feature of the app was
run once, and the result was checked against the source.

## Files it writes

Apex's own settings files, in `Saved Games\Respawn\Apex`:

| File | What goes in it |
|---|---|
| `local\videoconfig.txt` | Graphics, textures, shadows, effects, performance, display |
| `profile\profile.cfg` (or `local\profile.cfg`) | Field of view, reticle color, background audio, telemetry opt-out |
| `local\settings.cfg` | Only the Hide HUD key bind and NVIDIA Reflex, which is where Apex keeps them. Every other line is left as it was |

Before the first change, each of the three is copied beside itself as
`<name>.apexeditor.bak`. Extras → Restore Original Files copies them back.

Lock Config File sets or clears the read-only attribute on `videoconfig.txt`. It changes
nothing else about the file.

Its own files:

| File | Purpose |
|---|---|
| `%USERPROFILE%\.apex_config_editor_state.json` | Connected folder, game path, Extras choices. Deleted by Reset Config Editor, the only file the app ever deletes |
| `%USERPROFILE%\.apex_config_editor_profiles.json` | Saved Profiles, if you use them |
| `%LOCALAPPDATA%\ConfigEditor\apex_editor.log` | Qt's own messages, rewritten on each start |
| `%LOCALAPPDATA%\ConfigEditor\cache` | Qt's compiled copy of the interface files. Written by Qt, safe to delete |
| A file you choose | Only when you use Share → Save to file |

Nothing is written in the game's install folder, and no game file is patched.

## Files it reads

The three settings files above, its own two JSON files, a settings file you choose to
import, and Steam's `steamapps\libraryfolders.vdf`, to find the game for Launch.

## The Windows Registry

It never writes to or changes the Windows Registry. The source contains no call that
creates, sets or deletes a key or value.

To find Steam and Apex for the Launch button, it reads:

- `HKLM\SOFTWARE\Respawn\Apex` and `HKLM\SOFTWARE\WOW6432Node\Respawn\Apex`: `Install Dir`
- `HKCU\Software\Valve\Steam`: `SteamExe`, `SteamPath`
- `HKLM\SOFTWARE\Valve\Steam` and `HKLM\SOFTWARE\WOW6432Node\Valve\Steam`: `InstallPath`

During the update check, Python's HTTP library reads the Windows proxy setting
(`HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`), as any program
that respects a proxy does.

## Network

One request: `GET https://apexconfigeditor.com/version.json` when the app starts, to see
whether a newer version is out. It carries no data about you or your settings; the only
thing it identifies is the app version, in the User-Agent header. Extras → Check For
Updates turns it off, and then no request is made at all.

An update link from that file is opened only if it is an `https` address on
apexconfigeditor.com or the project's Codeberg page. Redirects are followed only to
`https`, and a response over 64 KB is ignored.

The app has no accounts, no telemetry and no analytics.

## Processes

- **Launch** starts Apex with the launch options you chose: `steam.exe -applaunch 1172470`
  for a Steam copy, or `r5apex.exe` directly for an EA app copy. It refuses to start a Steam copy of Apex
  outside Steam.
- **Apply** looks for `r5apex.exe` or `r5apex_dx12.exe` in the Windows process list, to
  warn you that Apex rewrites its settings when it closes. It reads process names only.
- Links (the site, Discord, an update) open in your browser, only when you click them.

It does not inject into the game, read its memory, install a driver or a service, run in
the background, or update itself.

## Checking this yourself

The source is here, MIT licensed. [BUILDING.md](BUILDING.md) has the exact versions and
commands the release was built with. The SHA-256 hashes of both downloads are in the
[README](../README.md) and on the download page.
