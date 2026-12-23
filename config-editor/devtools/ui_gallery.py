"""Config Editor UI gallery: a development-only way to look at hidden states.

    python devtools\\ui_gallery.py

Opens the real editor window, drawn by the normal Windows renderer, next to a small
panel of buttons. Each button puts the editor into one state (a toast, a warning, a
first-run step, a refusal) so it can be looked at without reproducing the real
situation.

This is not part of the app. The build only includes what main.py imports, and nothing
imports this file, so it cannot ship.

Safe by construction:
- Home and Saved Games point at a throwaway folder made at start and deleted at exit.
  Apex config files there are generated fixtures, never copies of real ones, so the
  real config files and app state are never read or written.
- Starting a process is replaced with a logger. Nothing launches Apex or Steam.
- Game auto-detection is off. The update check is off and the network call is blocked.
"""
import json
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.join(os.path.dirname(HERE), "apex_complete")

# ---------------------------------------------------------------- throwaway home
# The graphics driver keeps a shader cache under the home folder open until the process
# ends, so a run cannot delete its own folder completely; earlier runs' folders go here.
for old in os.listdir(tempfile.gettempdir()):
    if old.startswith("ce_gallery_"):
        shutil.rmtree(os.path.join(tempfile.gettempdir(), old), ignore_errors=True)
HOME = tempfile.mkdtemp(prefix="ce_gallery_")
APEX = os.path.join(HOME, "Saved Games", "Respawn", "Apex")
EXE = os.path.join(HOME, "Program Files", "EA Games", "Apex", "r5apex_dx12.exe")
STEAM_EXE_PATH = os.path.join(HOME, "SteamLibrary", "steamapps", "common", "Apex Legends", "r5apex.exe")
EMPTY_FOLDER = os.path.join(HOME, "Not an Apex folder")
# The editor finds its state file and Saved Games through the home folder
for var in ("USERPROFILE", "HOME"):
    os.environ[var] = HOME

sys.path.insert(0, APP)
os.chdir(APP)
from settings_database import PRESETS  # noqa: E402


def write_fixtures():
    """A connected Apex folder, a game exe and saved app state, all made up."""
    os.makedirs(os.path.join(APEX, "local"), exist_ok=True)
    os.makedirs(os.path.join(APEX, "profile"), exist_ok=True)
    os.makedirs(EMPTY_FOLDER, exist_ok=True)
    video = dict(PRESETS["Balanced"])
    video.update({"defaultres": "2560", "defaultresheight": "1440", "fullscreen": "1", "nowindowborder": "1",
                  "dvs_gpuframetime_min": "15000", "dvs_gpuframetime_max": "16500",
                  "configversion": "10", "new_shadow_settings": "1"})
    with open(os.path.join(APEX, "local", "videoconfig.txt"), "w", encoding="utf-8") as f:
        f.write('"VideoConfig"\n{\n')
        for key, value in video.items():
            f.write(f'\t"setting.{key}"\t\t"{value}"\n')
        f.write("}\n")
    with open(os.path.join(APEX, "profile", "profile.cfg"), "w", encoding="utf-8") as f:
        f.write('cl_fovScale "1.420000"\nreticle_color "255 255 255"\nsound_without_focus "0"\n')
    with open(os.path.join(APEX, "local", "settings.cfg"), "w", encoding="utf-8") as f:
        f.write('gfx_nvnUseLowLatency "0"\ngfx_nvnUseLowLatencyBoost "0"\n')
    for path in (EXE, STEAM_EXE_PATH):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        open(path, "w").close()
    with open(os.path.join(HOME, ".apex_config_editor_state.json"), "w", encoding="utf-8") as f:
        json.dump({"root_folder": APEX, "game_exe_path": EXE, "has_applied": True, "welcome_dismissed": True,
                   "extras": {"update_check": False, "launch_mode": "editor"}}, f)


write_fixtures()

import main as M  # noqa: E402
from PyQt6.QtCore import QUrl, QTimer  # noqa: E402
from PyQt6.QtQml import QQmlApplicationEngine, QQmlExpression, QQmlEngine  # noqa: E402
from PyQt6.QtWidgets import (QApplication, QLabel, QPushButton, QScrollArea, QVBoxLayout,  # noqa: E402
                             QWidget)


# ---------------------------------------------------------------- nothing real happens
class LoggedPopen:
    def __init__(self, cmd, *args, **kwargs):
        print("[gallery] would start:", " ".join(str(c) for c in cmd), flush=True)


def no_network(*args, **kwargs):
    raise OSError("network blocked in the UI gallery")


M.subprocess.Popen = LoggedPopen
M.urllib.request.urlopen = no_network
M.ConfigBackend._auto_detect_game_path = lambda self: None

app = QApplication(sys.argv)
backend = M.ConfigBackend()
engine = QQmlApplicationEngine()
engine.rootContext().setContextProperty("backend", backend)
engine.load(QUrl.fromLocalFile(os.path.join(APP, "Desktop_1_ui.qml")))
if not engine.rootObjects():
    sys.exit("QML failed to load")
root = engine.rootObjects()[0]
backend._window = root
backend._fit_window_to_screen()


def qml(expression):
    """Run a line of QML in the main window's own scope, where its ids live."""
    expr = QQmlExpression(QQmlEngine.contextForObject(root), root, expression)
    value = expr.evaluate()
    if expr.hasError():
        print("[gallery] QML error:", expression, "->", expr.error().toString(), flush=True)
    return value


# ---------------------------------------------------------------- states
def baseline():
    """Connected, nothing queued, nothing open, default launch mode."""
    for line in ("reviewPopup.open = false", "sharePopup.open = false", "commandPalette.close()",
                 "gameRunningDialog.open = false", "resolutionHelp.open = false", "sharePasteDialog.open = false",
                 "updateVersion = ''", "updateNotes = ''", "extrasTabContent.resetArmed = false",
                 "extrasTabContent.editorNoteShown = false"):
        qml(line)
    if not backend.isConfigConnected:
        backend.setRootFolder(APEX)
    backend.game_exe_path = EXE
    backend._steam_exe = M.ConfigBackend._steam_exe.__get__(backend)
    if backend.getExtra("launch_mode") != "editor":
        backend.setExtra("launch_mode", "editor")
    backend.has_applied = True
    backend.welcome_dismissed = True
    backend._set_disk_changed([])
    backend.discardChanges()
    backend.extrasChanged.emit()
    backend.settingsChanged.emit()


def queue_changes():
    backend.applyPreset("Ultra")
    backend.setSettingChoice("mat_picmip", "Low")


def later(fn, ms=250):
    QTimer.singleShot(ms, fn)


def first_run(step):
    baseline()
    if step == "folder":
        backend.resetApp()
    elif step == "exe":
        backend.game_exe_path = None
    elif step == "apply":
        backend.has_applied = False
    elif step == "apply-live":
        backend.has_applied = False
        queue_changes()
    elif step == "done":
        backend.has_applied = True
    if step != "folder":
        backend.welcome_dismissed = False
    backend.extrasChanged.emit()
    backend.settingsChanged.emit()
    qml("welcomePopup.welcomeReady = true")
    if step == "done":
        later(lambda: qml("lingerTimer.stop()"), 50)


def stretched_notices():
    baseline()
    backend._native_resolution = lambda: (2560, 1440)
    backend.switchTab("display")
    backend.useAspect("4:3")
    backend.setExtra("stretched", "0")
    backend.setSettingChoice("display_mode", "Borderless Windowed")
    backend.selectSetting("resolution")


def invalid_folder():
    baseline()
    error = backend.setRootFolder(EMPTY_FOLDER)
    qml("settingsVersion++")
    qml("notificationPopup.show(" + json.dumps("That folder can't be used.\n" + ". ".join(error.split("\n"))
                                               + ". Pick Saved Games\\Respawn\\Apex.") + ")")


def settings_cfg_missing():
    baseline()
    path = os.path.join(APEX, "local", "settings.cfg")
    if os.path.exists(path):
        os.replace(path, path + ".gallery-hidden")
    backend.setRootFolder(APEX)
    backend.switchTab("extras")


def settings_cfg_restore():
    path = os.path.join(APEX, "local", "settings.cfg")
    if os.path.exists(path + ".gallery-hidden"):
        os.replace(path + ".gallery-hidden", path)
    baseline()


def steam_not_found():
    baseline()
    backend.game_exe_path = STEAM_EXE_PATH
    backend._steam_exe = lambda: None
    backend.launchGame("")


def stale_copy():
    baseline()
    backend.setExtra("launch_mode", "external")
    backend.copyLaunchOptions()
    backend.setExtra("render_thread", "0" if backend.getExtra("render_thread") == "1" else "1")
    backend.switchTab("extras")


def clear_store_reminder():
    baseline()
    backend.switchTab("extras")
    qml("extrasTabContent.editorNoteShown = true")


STATES = [
    ("Toasts", [
        ("Success toast", lambda: backend.showSuccessNotification.emit("Profile loaded: Ranked\nPress Apply to write it to the game.")),
        ("Info toast", lambda: backend.showInfoNotification.emit("Start Apex from Steam or the EA app.\nYou chose Steam / EA launch options in Extras.")),
        ("Error toast", lambda: backend.showErrorNotification.emit("Apply failed.\nYour changes are still marked unsaved.")),
    ]),
    ("Changes", [
        ("Unsaved changes (Review button)", lambda: (baseline(), queue_changes())),
        ("Review with pending changes", lambda: (baseline(), queue_changes(), later(lambda: qml("reviewPopup.open = true")))),
        ("Review: discard confirmation", lambda: (baseline(), queue_changes(),
                                                  later(lambda: (qml("reviewPopup.open = true"), qml("reviewPopup.confirmDiscard = true"))))),
        ("Applied state", lambda: (baseline(), queue_changes(), later(lambda: qml("doApply()")))),
    ]),
    ("Warnings", [
        ("Apex is running (Apply)", lambda: (baseline(), queue_changes(), later(lambda: qml("gameRunningDialog.show()")))),
        ("Config files changed on disk", lambda: (baseline(), queue_changes(), backend._set_disk_changed(["videoconfig.txt"]))),
        ("Update available", lambda: (baseline(), qml("updateVersion = '1.2.0'"),
                                      qml("updateNotes = 'Faster startup.\\nFixes for stretched sizes.'"))),
        ("Stretched size notices (Display)", stretched_notices),
        ("Resolution setup help", lambda: (baseline(), qml("resolutionHelp.show()"))),
        ("Paste code: damaged code", lambda: (baseline(), qml("sharePasteDialog.show()"),
                                              later(lambda: (qml("pasteInput.text = 'CE1:not-a-real-code'"), qml("sharePasteDialog.submit()"))))),
    ]),
    ("First run", [
        ("1. Folder not connected", lambda: first_run("folder")),
        ("2. Game not found", lambda: first_run("exe")),
        ("3. Apply step, nothing changed yet", lambda: first_run("apply")),
        ("4. Apply step, change queued", lambda: first_run("apply-live")),
        ("5. You're ready", lambda: first_run("done")),
    ]),
    ("Files and paths", [
        ("Chosen folder is not an Apex folder", invalid_folder),
        ("Game executable missing (Extras)", lambda: (baseline(), setattr(backend, "game_exe_path", None),
                                                      backend.switchTab("extras"), backend.extrasChanged.emit(),
                                                      backend.settingsChanged.emit())),
        ("settings.cfg missing (Extras)", settings_cfg_missing),
        ("  ...put settings.cfg back", settings_cfg_restore),
    ]),
    ("Launch", [
        ("Launch refused: Steam / EA mode", lambda: (baseline(), backend.setExtra("launch_mode", "external"), backend.launchGame(""))),
        ("Launch refused: Steam copy, Steam not found", steam_not_found),
        ("Launch from Config Editor (logged, not run)", lambda: (baseline(), backend.launchGame(""))),
        ("Launch options changed since copy", stale_copy),
        ("Clear Steam / EA options reminder", clear_store_reminder),
    ]),
    ("Extras", [
        ("Reset Config Editor confirmation", lambda: (baseline(), backend.switchTab("extras"),
                                                      later(lambda: qml("extrasTabContent.resetArmed = true")))),
    ]),
    ("", [
        ("Back to normal", baseline),
    ]),
]


def build_panel():
    panel = QWidget()
    panel.setWindowTitle("Config Editor UI gallery (dev only)")
    layout = QVBoxLayout(panel)
    note = QLabel("Fixture data only. Nothing is launched,\nno real config file is touched.")
    note.setStyleSheet("color: #8a92a2;")
    layout.addWidget(note)
    for group, items in STATES:
        if group:
            label = QLabel(group.upper())
            label.setStyleSheet("color: #6f7686; font-weight: bold; margin-top: 8px;")
            layout.addWidget(label)
        for title, action in items:
            button = QPushButton(title)
            button.setStyleSheet("text-align: left; padding: 5px 10px;")

            def run(_checked=False, action=action, title=title):
                print("[gallery]", title, flush=True)
                action()
            button.clicked.connect(run)
            layout.addWidget(button)
    layout.addStretch(1)
    scroll = QScrollArea()
    scroll.setWidget(panel)
    scroll.setWidgetResizable(True)
    scroll.setWindowTitle(panel.windowTitle())
    scroll.resize(320, 860)
    scroll.move(20, 60)
    return scroll


panel = build_panel()
panel.show()

# --smoke: step through every state once, report problems, and quit (for checking the gallery itself)
problems = []


def on_message(mode, context, message):
    if "does not support customization" in message or "font" in message.lower():
        return
    if "qml" in message.lower() or "error" in message.lower():
        problems.append(message)
        print("[gallery] Qt:", message, flush=True)


from PyQt6.QtCore import qInstallMessageHandler  # noqa: E402
qInstallMessageHandler(on_message)

if "--smoke" in sys.argv:
    import traceback
    queue = [(title, action) for _, items in STATES for title, action in items]

    def step():
        if not queue:
            print(f"[gallery] smoke done: {len(problems)} problem(s)", flush=True)
            app.quit()
            return
        title, action = queue.pop(0)
        try:
            action()
        except Exception:
            problems.append(title)
            traceback.print_exc()
        QTimer.singleShot(700, step)
    QTimer.singleShot(3000, step)


code = app.exec()
# The window goes before the backend it reads from, then the throwaway home is removed
qInstallMessageHandler(None)
panel.close()
del root
engine.deleteLater()
del engine
os.chdir(HERE)
shutil.rmtree(HOME, ignore_errors=True)
sys.exit(code)
