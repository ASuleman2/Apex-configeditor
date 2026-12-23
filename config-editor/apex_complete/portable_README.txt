Config Editor 1.1.0 — portable
==============================

Unzip this folder anywhere and run ConfigEditor.exe. There is no installer and
nothing is written to the registry. To uninstall, delete the folder.

The app is unsigned, so Windows may show "Windows protected your PC" the first
time. Click More info, then Run anyway.

Keep ConfigEditor.exe together with the files and folders beside it — it will not
start on its own.

What it touches
---------------
Three game files, all in your Apex settings folder (Saved Games\Respawn\Apex):

  local/videoconfig.txt                          graphics and display settings
  profile/profile.cfg  (or local/profile.cfg)    FOV, reticle, Quality of life
  local/settings.cfg                             only Hide HUD bind and Reflex

Each one is copied to <name>.apexeditor.bak before the first change, and the
Extras tab has a one-click restore. No game files are patched.

Its own files:

  %USERPROFILE%\.apex_config_editor_state.json     folder, game path, launch options
  %USERPROFILE%\.apex_config_editor_profiles.json  Saved Profiles, if you use them
  %LOCALAPPDATA%\ConfigEditor\apex_editor.log      Qt's messages, rewritten each launch
  %LOCALAPPDATA%\ConfigEditor\cache               Qt's own interface cache, safe to delete

Deleting the app folder leaves these behind; delete them too for a clean sweep.

To find the game it reads where Steam and Apex are installed from the registry,
and Steam's libraryfolders.vdf. It never writes to or changes the Windows Registry. The only request it makes on its own is the
update check (https://apexconfigeditor.com/version.json), which can be turned
off in Extras.

Links
-----
Site:     https://apexconfigeditor.com
Discord:  https://discord.gg/KSdJpRMt93
Source:   https://codeberg.org/configeditor/config-editor
License:  MIT
