# Roadmap and ideas

Things that might go into a later version. Nothing here is promised, and the
order is rough. What shipped in 1.1.0 is in CHANGELOG.md.

Ideas and requests: https://discord.gg/KSdJpRMt93

## Settings to add

- Keep collecting settings beyond Apex's normal menu. Check `ssao_downsample`
  and `dvs_supersample_enable` are covered by the SSAO / dynamic resolution
  controls.

## Transparency and safety

- Preview before Apply, line by line. 1.1.0 lists every pending change with its old
  and new value in Review; showing the exact file lines is still open.
- Write log on disk: every line the editor changes goes to the existing
  apex_editor.log as file, key, old value, new value, timestamp. "Open log"
  button in Extras. Plain text so it can be read outside the app, and checked
  against the source here. No separate console window; a popup terminal looks
  less trustworthy, not more, and is no harder to fake.
- Evidence label on every setting: confirmed in-game, small or situational,
  or unverified. Say plainly when a setting is placebo.
- Code signing, to remove the SmartScreen warning on the installer.
- Warn automatically if the Steam launch options do not match what Extras
  generated. 1.1.0 has a manual compare; nothing is read from Steam itself.

## Marketing claims

- Measured FPS before/after (stock vs Competitive preset, same rig, same run)
  for the site and trailer. Only with a real number.

## Not doing

- Anything that touches game files, textures, memory or the render pipeline
  outside Apex's own settings files. No "no textures" modes, no lighting hacks.
  Ban risk and cheat-adjacent, so it stays out regardless of FPS gain.
- Presets changing launch options, crosshair or Reflex. Those stay
  independent.
- `set_dress_level`. Tested 2026-09-13 with the config lock off: Apex removed
  the line from videoconfig.txt when it closed, with the value at 0 and at 2.
  Taken out of the editor.
- Pre-rendered frames (`r_dxgi_max_frame_latency`). Tested 2026-09-14: applied
  with Reflex off, and Apex removed the line when it rewrote profile.cfg.
  Taken out of the editor.
- ADS depth of field (`hud_setting_adsDof`). Tested 2026-09-14: Apex keeps the
  key, but aiming with a scope and with iron sights looked the same at 0 and 1.
  Taken out of the editor; the game's own value is left alone.
