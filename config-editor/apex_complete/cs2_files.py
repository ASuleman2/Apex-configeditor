"""Finner, leser og lagrer CS2-filene. Ingen Qt her, så den kan testes alene."""
import os, re, shutil, stat, subprocess
from pathlib import Path
from settings_database import SETTINGS_DATABASE

AUTOEXEC_KEYS = [k for group in SETTINGS_DATABASE.values() for k, s in group.items() if s.get("autoexec")]
BEGIN, END = "// >>> CS2 Config Editor", "// <<< CS2 Config Editor"

def steam_dir():
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as k:
            return Path(winreg.QueryValueEx(k, "SteamPath")[0])
    except (ImportError, OSError):
        return Path(r"C:\Program Files (x86)\Steam")

def find_video():
    hits = list(steam_dir().glob("userdata/*/730/local/cfg/cs2_video.txt"))
    return max(hits, key=lambda p: p.stat().st_mtime) if hits else None

def find_autoexec():
    libs = [steam_dir()]
    try:
        vdf = (steam_dir() / "steamapps/libraryfolders.vdf").read_text("utf-8")
        libs += [Path(p.replace("\\\\", "\\")) for p in re.findall(r'"path"\s+"([^"]+)"', vdf)]
    except OSError:
        pass
    for lib in libs:
        cfg = lib / "steamapps/common/Counter-Strike Global Offensive/game/csgo/cfg"
        if cfg.is_dir():
            return cfg / "autoexec.cfg"
    return None

def _read(path):
    if not path or not Path(path).exists():
        return ""
    with open(path, encoding="utf-8", errors="surrogateescape", newline="") as f:
        return f.read()

def _write(path, text):
    """Tar sikkerhetskopi av originalen én gang, og skriver."""
    path = Path(path)
    if path.exists():
        os.chmod(path, stat.S_IWRITE | stat.S_IREAD)
        backup = Path(f"{path}.editor.bak")
        if not backup.exists():
            shutil.copy2(path, backup)
    with open(path, "w", encoding="utf-8", errors="surrogateescape", newline="") as f:
        f.write(text)

def load(video, autoexec):
    """Returnerer {nøkkel: verdi} fra begge filene."""
    values = dict(re.findall(r'"setting\.(\w+)"\s+"([^"]*)"', _read(video)))
    block = _read(autoexec).partition(BEGIN)[2].partition(END)[0]
    for key in AUTOEXEC_KEYS:
        m = re.search(rf'^{key} "?([^"\r\n]*)', block, re.M)
        if m:
            values[key] = m[1]
    return values

def save(video, autoexec, values, lock=False):
    """Endrer bare nøkler som finnes i cs2_video.txt. Spillvalg går i en egen blokk."""
    text = _read(video)
    if not text:
        raise OSError("Fant ikke cs2_video.txt")
    values = {k: str(v) for k, v in values.items()}
    game = {k: values[k] for k in AUTOEXEC_KEYS if values.get(k, "") != ""}
    for v in game.values():
        float(v)  # stopper ugyldig tekst før noe skrives
    try:
        w, h = int(values["defaultres"]), int(values["defaultresheight"])
        values["aspectratiomode"] = "0" if w / h < 1.5 else "2" if w / h < 1.7 else "1"
    except (KeyError, ValueError, ZeroDivisionError):
        pass
    for key, value in values.items():
        if key not in AUTOEXEC_KEYS and re.fullmatch(r"-?\d+(\.\d+)?", value):
            text = re.sub(r'("setting\.%s"\s+")[^"]*(")' % re.escape(key),
                          lambda m: m[1] + value + m[2], text)
    _write(video, text)
    if lock:
        os.chmod(video, stat.S_IREAD)
    if autoexec:
        cfg = _read(autoexec)
        head, _, rest = cfg.partition(BEGIN)
        tail = rest.partition(END)[2].lstrip("\r\n")
        block = "".join(f'{k} "{v}"\n' for k, v in game.items())
        new = head + (f"{BEGIN}\n{block}{END}\n" if block else "") + tail
        if new != cfg:
            _write(autoexec, new)

def restore(*paths):
    done = []
    for path in filter(None, paths):
        backup = Path(f"{path}.editor.bak")
        if backup.exists():
            if Path(path).exists():
                os.chmod(path, stat.S_IWRITE | stat.S_IREAD)
            shutil.copy2(backup, path)
            done.append(Path(path).name)
    return done

def cs2_running():
    try:
        out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq cs2.exe"], capture_output=True,
                             text=True, errors="ignore", creationflags=0x08000000).stdout
        return "cs2.exe" in out.lower()
    except (OSError, ValueError):
        return False
