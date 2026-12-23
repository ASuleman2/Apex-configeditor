"""Steam launch safety: a Steam copy is only ever started through Steam, never directly.

    python devtools\\tests\\steam_launch_check.py

Development check, not shipped. Home points at a throwaway folder, so the real app state
is never read or written, and starting a process is faked, so nothing launches.
"""
import os
import shutil
import subprocess
import sys
import tempfile

HOME = tempfile.mkdtemp(prefix="ce_steamcheck_home_")
os.environ["USERPROFILE"] = HOME
os.environ["HOME"] = HOME
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
APP = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "apex_complete")
sys.path.insert(0, APP)

from PyQt6.QtGui import QGuiApplication  # noqa: E402
app = QGuiApplication(sys.argv)
import main as M  # noqa: E402

calls = []


class FakePopen:
    def __init__(self, cmd, *args, **kwargs):
        calls.append(list(cmd))


M.subprocess.Popen = FakePopen

fails = []


def check(label, got, want):
    ok = got == want
    print(("PASS  " if ok else "FAIL  ") + f"{label}  got={got!r} want={want!r}")
    if not ok:
        fails.append(label)


root = tempfile.mkdtemp(prefix="ce_steamcheck_")


def make(*parts):
    path = os.path.join(root, *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").close()
    return path


steam_exe_file = make("Steam", "steam.exe")
steam_game = make("SteamLibrary", "steamapps", "common", "Apex Legends", "r5apex.exe")
steam_game_caps = make("Lib2", "SteamApps", "common", "Apex Legends", "r5apex_dx12.exe")
ea_game = make("EA Games", "Apex", "r5apex_dx12.exe")

b = M.ConfigBackend()
b.setExtra("launch_mode", "editor")
b.setExtra("novid", "1")
errors = []
b.showErrorNotification.connect(lambda message: errors.append(message))
launched = []
b.gameLaunched.connect(lambda: launched.append(1))


def launch(exe, steam):
    calls.clear()
    errors.clear()
    launched.clear()
    b.game_exe_path = exe
    b._steam_exe = lambda: steam
    b.launchGame("")


# Detection
check("steamapps path is Steam", M.ConfigBackend._is_steam_install(steam_game), True)
check("SteamApps (any case) is Steam", M.ConfigBackend._is_steam_install(steam_game_caps), True)
check("EA path is not Steam", M.ConfigBackend._is_steam_install(ea_game), False)
check("empty path is not Steam", M.ConfigBackend._is_steam_install(""), False)

# A folder junction pointing into a Steam library still counts
link = os.path.join(root, "Games", "ApexLink")
os.makedirs(os.path.dirname(link), exist_ok=True)
made_link = False
try:
    result = subprocess.run(["powershell", "-NoProfile", "-Command",
                             f"New-Item -ItemType Junction -Path '{link}' -Target '{os.path.dirname(steam_game)}' | Out-Null"],
                            capture_output=True)
    made_link = result.returncode == 0
except Exception:
    pass
if made_link:
    check("junction into a Steam library is Steam", M.ConfigBackend._is_steam_install(os.path.join(link, "r5apex.exe")), True)
else:
    print("SKIP  junction check (creating a junction was not permitted here)")

# Steam install with Steam found: goes through Steam, never the exe
launch(steam_game, steam_exe_file)
check("Steam copy launches through steam.exe", calls[0][:3] if calls else None, [steam_exe_file, "-applaunch", "1172470"])
check("Steam launch passes the editor's options", calls[0][3:] if calls else None, b.getLaunchOptions().split())
check("Steam launch reports launched", len(launched), 1)

# Steam install, Steam NOT found: fail closed, nothing started, a clear message
launch(steam_game, None)
check("Steam copy without Steam starts nothing", calls, [])
check("Steam copy without Steam says so", bool(errors) and errors[0].startswith("Steam wasn't found."), True)
check("no launched signal when refused", len(launched), 0)

# EA install: unchanged, direct exe with options, whether or not Steam exists
launch(ea_game, None)
check("EA copy launches its exe directly", calls[0] if calls else None, [ea_game] + b.getLaunchOptions().split())
launch(ea_game, steam_exe_file)
check("EA copy ignores Steam even when Steam exists", calls[0][0] if calls else None, ea_game)

# Platform label follows the same rule
b.game_exe_path = steam_game_caps
check("platform label reads Steam for SteamApps", b.getGamePlatform(), "Steam")

# Steam / EA launch-options mode still refuses before any of this
b.setExtra("launch_mode", "external")
launch(steam_game, steam_exe_file)
check("external mode starts nothing even for Steam", calls, [])

if made_link:
    try:
        os.rmdir(link)
    except OSError:
        pass
shutil.rmtree(root, ignore_errors=True)
shutil.rmtree(HOME, ignore_errors=True)
print(f"\n{len(fails)} failed")
print("ALL CHECKS PASSED" if not fails else "FAILURES: " + ", ".join(fails))
sys.exit(1 if fails else 0)
