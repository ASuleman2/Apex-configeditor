#!/usr/bin/env python3
"""
Apex Legends Config Editor - Complete Backend
Full state management, all settings supported
"""

import sys
import os
import math
import json
import re
import stat
import base64
import zlib
import urllib.error
import urllib.request
from urllib.parse import urlsplit
from pathlib import Path
from PyQt6.QtGui import QGuiApplication, QRegion, QPolygon
from PyQt6.QtQml import QQmlApplicationEngine
from PyQt6.QtCore import QObject, pyqtSlot, pyqtSignal, pyqtProperty, QUrl, QVariant, QPoint, QTimer
from settings_database import SETTINGS_DATABASE, PRESETS, PRESET_INFO
import subprocess

APP_VERSION = "1.1.0"
# A tiny JSON file you host anywhere: {"version": "2.1.0", "url": "https://.../download", "notes": "what's new"}
UPDATE_URL = "https://apexconfigeditor.com/version.json"

# Where an update link from version.json may point. The link is handed to the shell when
# clicked, so anything that is not https on the project's own sites is dropped.
UPDATE_LINK_HOSTS = ("apexconfigeditor.com", "www.apexconfigeditor.com", "dl.apexconfigeditor.com")
UPDATE_LINK_PATHS = (("codeberg.org", "/configeditor/"),)
UPDATE_FALLBACK_LINK = "https://apexconfigeditor.com"
UPDATE_MAX_BYTES = 64 * 1024
UPDATE_VERSION_MAX = 32
UPDATE_NOTES_MAX = 1000


def safe_update_link(url):
    """The link if it is an https address on the project's own sites, otherwise ""."""
    url = str(url or "").strip()
    if not url or len(url) > 2048 or any(ch.isspace() or ch == "\\" or ord(ch) < 32 or ord(ch) == 127 for ch in url):
        return ""
    try:
        parts = urlsplit(url)
        port = parts.port
    except ValueError:
        return ""
    if parts.scheme != "https" or parts.username is not None or parts.password is not None or port not in (None, 443):
        return ""
    host = (parts.hostname or "").lower()
    if host in UPDATE_LINK_HOSTS:
        return url
    if any(host == name and parts.path.startswith(prefix) for name, prefix in UPDATE_LINK_PATHS):
        return url
    return ""


def clean_update_text(text, limit):
    """Text from version.json as plain characters: control characters dropped, newlines kept,
    and at most limit characters."""
    text = "".join(ch for ch in str(text or "") if ch == "\n" or (ord(ch) >= 32 and ord(ch) != 127))
    return text.strip()[:limit]


class _HttpsOnlyRedirect(urllib.request.HTTPRedirectHandler):
    """Follows a redirect only to another https address, so the update check never drops TLS."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if urlsplit(newurl).scheme != "https":
            raise urllib.error.HTTPError(newurl, code, "Redirect away from https refused", headers, fp)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def parse_update_info(raw):
    """(version, link, notes) from a version.json body, cleaned, or None if it is not one.
    A link that is not allowed becomes the project site, so the update pill still leads
    somewhere safe."""
    if len(raw) > UPDATE_MAX_BYTES:
        return None
    try:
        data = json.loads(raw.decode("utf-8", errors="replace"))
    except ValueError:
        return None
    if not isinstance(data, dict):
        return None
    version = clean_update_text(data.get("version"), UPDATE_VERSION_MAX).replace("\n", " ")
    link = safe_update_link(data.get("url")) or UPDATE_FALLBACK_LINK
    return version, link, clean_update_text(data.get("notes"), UPDATE_NOTES_MAX)


def fetch_update_info(url=UPDATE_URL, timeout=6):
    """GET version.json and parse it. Reads at most one byte past UPDATE_MAX_BYTES, so an
    oversized body is ignored instead of read in full."""
    opener = urllib.request.build_opener(_HttpsOnlyRedirect)
    request = urllib.request.Request(url, headers={"User-Agent": f"ApexConfigEditor/{APP_VERSION}"})
    with opener.open(request, timeout=timeout) as response:
        return parse_update_info(response.read(UPDATE_MAX_BYTES + 1))


def log_file_path():
    """Qt's messages go to %LOCALAPPDATA%\\ConfigEditor, never the app folder, which can be
    read-only (Program Files) or wherever a portable copy was unzipped."""
    base = os.environ.get("LOCALAPPDATA") or os.path.join(os.path.expanduser("~"), "AppData", "Local")
    return os.path.join(base, "ConfigEditor", "apex_editor.log")


# Slider bounds, read straight from the settings database so a clamp can never drift
# from what the UI offers. Used by ConfigBackend._clamp_value.
SLIDER_RANGES = {
    setting.get("config_key", key): (setting["range"]["min"], setting["range"]["max"])
    for tab_settings in SETTINGS_DATABASE.values()
    for key, setting in tab_settings.items()
    if setting.get("type") == "slider" and "range" in setting
}

# The step each slider is defined in. A drag reports a continuous position, so without
# this the file would take 1.2999999999999998 for a control whose stops are 0.1 apart.
SLIDER_STEPS = {
    setting.get("config_key", key): setting["range"]["step"]
    for tab_settings in SETTINGS_DATABASE.values()
    for key, setting in tab_settings.items()
    if setting.get("type") == "slider" and "step" in setting.get("range", {})
}

# The window is laid out at this size and scaled as one piece to fit the screen.
DESIGN_WIDTH, DESIGN_HEIGHT = 1440, 1024
DESIGN_RADIUS = 18
# The canvas was designed on a 1440-tall desktop, where it takes 71% of the height.
# Every screen gets that same share, within the floor (text stays readable) and the
# ceiling (images drawn for 1.0 stay sharp); the fit to the usable area still wins.
DESIGN_SCREEN_HEIGHT = 1440
UI_SCALE_FLOOR, UI_SCALE_CEILING = 0.75, 1.5

# PyInstaller-aware base directory for resource files
if getattr(sys, 'frozen', False):
    BASE_DIR = sys._MEIPASS
else:
    BASE_DIR = os.path.dirname(os.path.abspath(__file__))


def _rounded_mask(width, height, radius):
    """A rounded-rectangle region for the frameless window, built at whatever size
    the window actually is. Smooth corner arcs rather than Qt's stepped default."""
    points, per_corner = [], 64
    corners = [
        (radius, radius, math.pi, math.pi / 2),                       # top-left
        (width - radius, radius, 3 * math.pi / 2, math.pi / 2),       # top-right
        (width - radius, height - radius, 0, math.pi / 2),            # bottom-right
        (radius, height - radius, math.pi / 2, math.pi / 2),          # bottom-left
    ]
    for cx, cy, start, sweep in corners:
        for i in range(per_corner + 1):
            angle = start + sweep * (i / per_corner)
            points.append(QPoint(round(cx + radius * math.cos(angle)),
                                 round(cy + radius * math.sin(angle))))
    return QRegion(QPolygon(points))


def _ui_scale_for(screen_height, available_width, available_height):
    """The whole-UI scale for a screen, all in Qt logical pixels.

    Sized from the full screen height, not the usable area, so a taskbar's size or
    position does not change how big the app looks, and never from the width, so an
    ultrawide gets the same window as a 16:9 screen of that height. The usable area
    then caps it, which can take a small or heavily scaled desktop below the floor.
    """
    scale = screen_height / DESIGN_SCREEN_HEIGHT
    scale = min(max(scale, UI_SCALE_FLOOR), UI_SCALE_CEILING)
    scale = min(scale, available_width / DESIGN_WIDTH, available_height / DESIGN_HEIGHT)
    return max(0.4, scale)


class ConfigBackend(QObject):
    """Enhanced backend with complete state management"""
    
    # Signals
    configLoaded = pyqtSignal()
    settingsChanged = pyqtSignal()
    currentTabChanged = pyqtSignal(str)
    currentPresetChanged = pyqtSignal(str)
    selectedSettingChanged = pyqtSignal(str, arguments=['settingKey'])
    settingValueChanged = pyqtSignal(str, str, arguments=['key', 'value'])
    configConnectedChanged = pyqtSignal(bool)
    windowPositionChanged = pyqtSignal(int, int)
    gamePathRequested = pyqtSignal()
    showSuccessNotification = pyqtSignal(str, arguments=['message'])
    uiScaleChanged = pyqtSignal()
    showErrorNotification = pyqtSignal(str, arguments=['message'])
    # Neither a success nor a failure: something the user needs to know to do next
    showInfoNotification = pyqtSignal(str, arguments=['message'])
    # Apex was handed off to start: Steam, the EA app or the exe accepted the launch
    gameLaunched = pyqtSignal()
    extrasChanged = pyqtSignal()
    updateAvailable = pyqtSignal(str, str, str, arguments=['version', 'url', 'notes'])
    profilesChanged = pyqtSignal()
    unsavedChangesChanged = pyqtSignal()
    diskChangedChanged = pyqtSignal()
    
    def __init__(self):
        super().__init__()
        self.config_path = None
        self._config_connected = False
        self.current_settings = {}
        self.current_tab = "graphics"
        self.current_preset = ""
        self.selected_setting_key = "ssao_quality"
        self._window = None
        self.game_exe_path = None
        self.apex_root_folder = None
        self.profile_cfg_path = None
        self.settings_cfg_path = None
        self.fov_value = 90
        self._loading_config = False
        self._saved_dependent_values = {}
        self.has_applied = False
        self.welcome_dismissed = False
        # Custom is a mode the user picks, not something the numbers imply, and the
        # details panel has to know about it too
        self._mode_override = ""
        self.screen_choice = ""
        # The exact string handed to the clipboard last time, or None if never copied.
        # Only used to tell the user their pasted copy no longer matches.
        self._copied_options = None
        # Extras: launch options, reticle, reflex, config lock (profile.cfg values are re-read on load)
        self.extras = {
            "novid": True, "lobby_uncap": True, "render_thread": False, "stretched": False,
            "fps_cap": 0, "reticle_color": "255 255 255", "reflex": False, "reflex_boost": False,
            "update_check": True,
            # "editor" = this app adds the launch options when it starts Apex.
            # "external" = the user keeps them in Steam or the EA app, so we add nothing.
            "launch_mode": "editor",
            "audio_unfocused": False, "telemetry_off": False,
            "hide_hud": False, "hide_hud_key": "F8",
        }  # Remembers values before parent was disabled
        # What the config files held when last read or written, so the UI can say when
        # there are edits Apply has not written yet. None until a config is connected.
        self._saved_video = None
        self._saved_profile = None
        self._saved_settings = None
        self._legacy_hud_key = ""
        self._unsaved_changes = []
        self._unsaved_items = []
        self._db_by_config_key = None
        # 1.0 until the window exists and its screen is known (see _fit_window_to_screen)
        self._ui_scale = 1.0
        self._fitted_once = False
        self.settingsChanged.connect(self._refresh_unsaved)
        self.extrasChanged.connect(self._refresh_unsaved)
        # The files as the editor last read or wrote them, to notice anything else writing
        self._disk_signatures = {}
        self._disk_contents = {}
        self._disk_changed_files = []
        from PyQt6.QtCore import QTimer
        self._disk_timer = QTimer(self)
        self._disk_timer.setInterval(self.DISK_CHECK_INTERVAL_MS)
        self._disk_timer.timeout.connect(self._check_disk)
        self._disk_timer.start()
        
        # App state file location
        self.app_state_file = os.path.join(
            os.path.expanduser("~"),
            ".apex_config_editor_state.json"
        )
        
        # Load saved app state
        self._load_app_state()
        
        # Load default preset if no config connected
        if not self._config_connected:
            self._load_default_preset()
    
    def _load_default_preset(self):
        """Load Competitive preset by default"""
        self.current_settings = PRESETS["Competitive"].copy()

    @staticmethod
    def _fov_to_scale(fov):
        """Convert FOV (70-120) to cl_fovScale float"""
        fov = max(70, min(120, fov))
        scale = 1.0 + ((fov - 70) * (0.7 / 50))
        return round(scale, 3)

    @staticmethod
    def _scale_to_fov(scale):
        """Convert cl_fovScale float to FOV integer (70-120)"""
        fov = 70 + ((scale - 1.0) * (50 / 0.7))
        return max(70, min(120, round(fov)))

    def _resolve_paths_from_root(self):
        """From apex_root_folder, resolve videoconfig.txt, profile.cfg and settings.cfg paths"""
        if not self.apex_root_folder:
            return

        vc_path = os.path.join(self.apex_root_folder, "local", "videoconfig.txt")
        self.config_path = vc_path if os.path.exists(vc_path) else None

        profile_path_1 = os.path.join(self.apex_root_folder, "profile", "profile.cfg")
        profile_path_2 = os.path.join(self.apex_root_folder, "local", "profile.cfg")

        if os.path.exists(profile_path_1):
            self.profile_cfg_path = profile_path_1
        elif os.path.exists(profile_path_2):
            self.profile_cfg_path = profile_path_2
        else:
            self.profile_cfg_path = None

        # Apex keeps key binds and NVIDIA Reflex in settings.cfg. It is optional: without it
        # those two settings are unavailable and everything else still works.
        settings_path = os.path.join(self.apex_root_folder, "local", "settings.cfg")
        self.settings_cfg_path = settings_path if os.path.exists(settings_path) else None

    # Extras toggle -> the cvars it writes, as (cvar, value when on, value when off).
    # Every cvar here is one Apex keeps when it rewrites profile.cfg. An off value of None
    # would remove the line instead of setting it.
    PROFILE_TOGGLES = {
        "audio_unfocused": [("sound_without_focus", "1", "0")],
        "telemetry_off": [("pin_opt_in", "0", "1")],
    }

    # Lines older versions of the editor put in profile.cfg that Apex does not keep there:
    # three cvars Apex strips when it rewrites the file, and Reflex, which lives in
    # settings.cfg. Apply takes them out.
    STALE_PROFILE_CVARS = ("mat_depthfeather_enable", "telemetry_client_enable",
                           "r_dxgi_max_frame_latency",
                           "gfx_nvnUseLowLatency", "gfx_nvnUseLowLatencyBoost")

    HIDE_HUD_COMMAND = "+; gameui_hide"

    def _read_profile_text(self):
        if not self.profile_cfg_path or not os.path.exists(self.profile_cfg_path):
            return None
        try:
            with open(self.profile_cfg_path, 'r', encoding='utf-8', errors='replace') as f:
                return f.read()
        except Exception as e:
            print(f"Could not read profile.cfg: {e}")
            return None

    @staticmethod
    def _profile_get(content, cvar):
        m = re.search(r'(?m)^\s*' + re.escape(cvar) + r'\s+"([^"]*)"', content or "")
        return m.group(1) if m else None

    @staticmethod
    def _profile_set(content, cvar, value):
        line = f'{cvar} "{value}"'
        if re.search(r'(?m)^\s*' + re.escape(cvar) + r'\s+"[^"]*"', content):
            return re.sub(r'(?m)^\s*' + re.escape(cvar) + r'\s+"[^"]*"', line, content)
        if content and not content.endswith('\n'):
            content += '\n'
        return content + line + '\n'

    @staticmethod
    def _profile_remove(content, cvar):
        """Take a cvar line out entirely, for keys the editor will not guess a default for"""
        return re.sub(r'(?m)^[ \t]*' + re.escape(cvar) + r'[ \t]+"[^"]*"[ \t]*\r?\n?', "", content or "")

    @pyqtSlot(result=bool)
    def hasSettingsCfg(self):
        return bool(self.settings_cfg_path)

    @staticmethod
    def _profile_set_bind(content, key, command, enabled):
        """One bind line for a given command, replaced or removed in place."""
        pattern = re.compile(r'(?m)^[ \t]*bind[ \t]+"[^"]*"[ \t]+"' + re.escape(command) + r'"[ \t]*\r?\n?')
        content = pattern.sub("", content or "")
        if enabled:
            if content and not content.endswith("\n"):
                content += "\n"
            content += f'bind "{key}" "{command}"\n'
        return content

    def _parse_profile_cfg(self):
        """Read cl_fovScale + editor-owned cvars from profile.cfg"""
        content = self._read_profile_text()
        self.fov_value = 90
        self._legacy_hud_key = ""
        if content is not None:
            self._parse_profile_content(content)
        self._parse_settings_cfg()

    def _parse_profile_content(self, content):
        scale = self._profile_get(content, "cl_fovScale")
        if scale:
            try:
                self.fov_value = self._scale_to_fov(float(scale))
            except ValueError:
                pass
        reticle = self._profile_get(content, "reticle_color")
        if reticle:
            self.extras["reticle_color"] = reticle.strip()
        for key, cvars in self.PROFILE_TOGGLES.items():
            cvar, on_value, _off_value = cvars[0]
            self.extras[key] = self._profile_get(content, cvar) == on_value
        # Older editor versions wrote a plain bind here. Apex moves it into settings.cfg the
        # next time it runs, so this only matters until then.
        legacy = re.search(r'(?m)^\s*bind\s+"([^"]+)"\s+"' + re.escape(self.HIDE_HUD_COMMAND) + r'"', content)
        self._legacy_hud_key = legacy.group(1) if legacy else ""

    def _write_profile_cvars(self):
        """Write cl_fovScale + editor-owned cvars into profile.cfg in place, handling read-only"""
        if not self.profile_cfg_path or not os.path.exists(self.profile_cfg_path):
            return False
        try:
            file_path = self.profile_cfg_path
            file_stat = os.stat(file_path)
            was_readonly = not (file_stat.st_mode & stat.S_IWRITE)
            if was_readonly:
                os.chmod(file_path, file_stat.st_mode | stat.S_IWRITE)
            with open(file_path, 'r', encoding='utf-8', errors='replace') as f:
                content = f.read()
            content = self._profile_set(content, "cl_fovScale", f"{self._fov_to_scale(self.fov_value):.3f}")
            content = self._profile_set(content, "reticle_color", self.extras.get("reticle_color", "255 255 255"))
            for key, cvars in self.PROFILE_TOGGLES.items():
                for cvar, on_value, off_value in cvars:
                    if self.extras.get(key):
                        content = self._profile_set(content, cvar, on_value)
                    elif off_value is None:
                        content = self._profile_remove(content, cvar)
                    else:
                        content = self._profile_set(content, cvar, off_value)
            for cvar in self.STALE_PROFILE_CVARS:
                content = self._profile_remove(content, cvar)
            if self.settings_cfg_path:
                # The bind lives in settings.cfg now; a plain bind here would only duplicate it
                content = self._profile_set_bind(content, "", self.HIDE_HUD_COMMAND, False)
            else:
                content = self._profile_set_bind(content, self.extras.get("hide_hud_key") or "F8",
                                                 self.HIDE_HUD_COMMAND, bool(self.extras.get("hide_hud")))
            with open(file_path, 'w', encoding='utf-8') as f:
                f.write(content)
            if was_readonly:
                os.chmod(file_path, file_stat.st_mode)
            return True
        except Exception as e:
            print(f"Error writing to profile.cfg: {e}")
            return False

    # ==================== settings.cfg (key binds, NVIDIA Reflex) ====================

    # Every bind of the HUD toggle, whatever key or keyboard layout it was saved under
    HIDE_HUD_BIND = re.compile(r'(?m)^[ \t]*bind_[A-Za-z]+_standard[ \t]+"([^"]+)"[ \t]+"'
                               + re.escape(HIDE_HUD_COMMAND) + r'"[^\r\n]*(?:\r?\n)?')

    def _read_settings_text(self):
        if not self.settings_cfg_path or not os.path.exists(self.settings_cfg_path):
            return None
        try:
            with open(self.settings_cfg_path, 'r', encoding='utf-8', errors='replace', newline='') as f:
                return f.read()
        except Exception as e:
            print(f"Could not read settings.cfg: {e}")
            return None

    @staticmethod
    def _bind_key_for_file(key):
        """Apex saves letter keys lowercase ("j") and named keys as they are ("F8")."""
        return key.lower() if len(key) == 1 and key.isalpha() else key

    def _parse_settings_cfg(self):
        """Reflex and the Hide HUD bind, as Apex itself saved them."""
        content = self._read_settings_text()
        keys = []
        if content is not None:
            self.extras["reflex"] = self._profile_get(content, "gfx_nvnUseLowLatency") == "1"
            self.extras["reflex_boost"] = self._profile_get(content, "gfx_nvnUseLowLatencyBoost") == "1"
            keys = self.HIDE_HUD_BIND.findall(content)
        else:
            self.extras["reflex"] = False
            self.extras["reflex_boost"] = False
        if not keys and self._legacy_hud_key:
            keys = [self._legacy_hud_key]
        self.extras["hide_hud"] = bool(keys)
        if keys:
            key = keys[-1]
            self.extras["hide_hud_key"] = key.upper() if len(key) == 1 else key

    def _write_settings_cfg(self):
        """Reflex and the Hide HUD bind into settings.cfg. Every other line stays as it was."""
        path = self.settings_cfg_path
        if not path or not os.path.exists(path):
            return True
        try:
            st = os.stat(path)
            was_readonly = not (st.st_mode & stat.S_IWRITE)
            with open(path, 'r', encoding='utf-8', errors='replace', newline='') as f:
                content = f.read()
            eol = "\r\n" if "\r\n" in content else "\n"
            content = self._profile_set(content, "gfx_nvnUseLowLatency", "1" if self.extras.get("reflex") else "0")
            content = self._profile_set(content, "gfx_nvnUseLowLatencyBoost", "1" if self.extras.get("reflex_boost") else "0")
            # One bind for the HUD toggle: every existing one goes, including one set in game,
            # so changing the key never leaves the old one bound as well
            content = self.HIDE_HUD_BIND.sub("", content)
            if self.extras.get("hide_hud"):
                layout = re.search(r'bind_([A-Za-z]+)_standard', content)
                key = self._bind_key_for_file(self.extras.get("hide_hud_key") or "F8")
                line = f'bind_{layout.group(1) if layout else "US"}_standard "{key}" "{self.HIDE_HUD_COMMAND}" 0'
                binds = list(re.finditer(r'(?m)^[ \t]*bind_(?:held_)?[A-Za-z]+_standard[^\r\n]*(?:\r?\n)?', content))
                at = binds[-1].end() if binds else len(content)
                before = content[:at]
                if before and not before.endswith("\n"):
                    line = eol + line
                content = before + line + eol + content[at:]
            if was_readonly:
                os.chmod(path, st.st_mode | stat.S_IWRITE)
            with open(path, 'w', encoding='utf-8', newline='') as f:
                f.write(content)
            if was_readonly:
                os.chmod(path, st.st_mode)
            return True
        except Exception as e:
            print(f"Error writing to settings.cfg: {e}")
            return False

    def _load_app_state(self):
        """Load saved app state from JSON file"""
        self._loading_config = True
        
        if os.path.exists(self.app_state_file):
            try:
                with open(self.app_state_file, 'r') as f:
                    state = json.load(f)
                
                # Restore root folder (or derive from legacy config_path)
                root_folder = state.get('root_folder')
                if not root_folder and 'config_path' in state and state['config_path']:
                    # Backward compat: derive root from legacy config_path
                    legacy_path = state['config_path']
                    candidate = os.path.dirname(os.path.dirname(legacy_path))
                    if os.path.isdir(candidate):
                        root_folder = candidate

                if root_folder and os.path.isdir(root_folder):
                    self.apex_root_folder = root_folder
                    self._resolve_paths_from_root()
                    if self.config_path and os.path.exists(self.config_path):
                        self._config_connected = True
                        self.configConnectedChanged.emit(True)
                        self.loadConfig()
                        self._parse_profile_cfg()
                
                # Tab always starts on graphics — no restore

                # Detect preset from the actual loaded config (saved name may be stale)
                if self._config_connected:
                    self.current_preset = self._detect_preset()
                elif 'current_preset' in state:
                    self.current_preset = state['current_preset']
                self.currentPresetChanged.emit(self.current_preset)
                
                self.has_applied = bool(state.get('has_applied', False))
                self.welcome_dismissed = bool(state.get('welcome_dismissed', False))
                self.screen_choice = str(state.get('screen_choice', '') or '')
                copied = state.get('copied_launch_options')
                self._copied_options = str(copied) if copied is not None else None

                # Restore extras (launch options live only here)
                for k in ("novid", "lobby_uncap", "render_thread", "stretched", "fps_cap", "update_check",
                          "launch_mode"):
                    if k in state.get("extras", {}):
                        self.extras[k] = state["extras"][k]

                # Restore game executable path, held to the same .exe rule as setGameExePath
                exe = state.get('game_exe_path')
                if exe and str(exe).lower().endswith('.exe') and os.path.exists(exe):
                    self.game_exe_path = state['game_exe_path']
                
                print(f"✓ State restored (preset: {self.current_preset})")
                
                # Disable loading flag after a delay to allow QML to initialize
                from PyQt6.QtCore import QTimer
                QTimer.singleShot(500, lambda: setattr(self, '_loading_config', False))
                
            except Exception as e:
                print(f"✗ Could not load app state: {e}")
                self._loading_config = False
        else:
            print("First run - no saved state")
            self._loading_config = False
    
    def _save_app_state(self):
        """Save app state to JSON file"""
        try:
            state = {
                'root_folder': self.apex_root_folder,
                'config_path': self.config_path,
                # current_tab intentionally not saved — always starts on graphics
                'current_preset': self.current_preset,
                'game_exe_path': self.game_exe_path,
                'has_applied': self.has_applied,
                'welcome_dismissed': self.welcome_dismissed,
                'screen_choice': self.screen_choice,
                'copied_launch_options': self._copied_options,
                'extras': {k: self.extras[k] for k in ("novid", "lobby_uncap", "render_thread", "stretched", "fps_cap", "update_check", "launch_mode")}
            }
            with open(self.app_state_file, 'w') as f:
                json.dump(state, f, indent=2)
        except Exception as e:
            print(f"⚠ Could not save app state: {e}")
    
    @pyqtSlot()
    def startSystemMove(self):
        """Delegate window drag to the OS window manager (no jitter)"""
        if self._window:
            self._window.startSystemMove()
    
    # ==================== TAB MANAGEMENT ====================
    
    # Leaving a tab must not leave its setting showing in the details panel
    TAB_FIRST_SETTING = {
        "graphics": "ssao_quality",
        "textures": "stream_memory",
        "shadows": "shadow_enable",
        "effects": "particle_cpu_level",
        "performance": "r_lod_switch_scale",
        "display": "resolution",
        "extras": "config_folder",
    }

    @pyqtSlot(str)
    def switchTab(self, tab_name):
        """Switch to a different tab, and show that tab's own first setting"""
        self.current_tab = tab_name.lower()
        self.currentTabChanged.emit(self.current_tab)
        first = self.TAB_FIRST_SETTING.get(self.current_tab)
        if first:
            self.selectSetting(first)
        self._save_app_state()
    
    @pyqtProperty(str, notify=currentPresetChanged)
    def currentPreset(self):
        """Get current preset"""
        return self.current_preset
    
    @pyqtProperty(str, notify=selectedSettingChanged)
    def selectedSettingKey(self):
        """Get currently selected setting key"""
        return self.selected_setting_key
    
    # ==================== PRESET MANAGEMENT ====================
    
    # Kept from the file when a preset is applied: they belong to the PC, not the preset
    PRESET_KEPT_KEYS = ('defaultres', 'defaultresheight', 'last_display_width', 'last_display_height',
                        'sound_volume', 'gamma')

    @pyqtSlot(str)
    def applyPreset(self, preset_name):
        """Apply a preset configuration"""
        if preset_name not in PRESETS:
            return
        
        preset_settings = PRESETS[preset_name].copy()
        
        # Preserve user-specific settings from current config
        if self.config_path and os.path.exists(self.config_path):
            with open(self.config_path, 'r') as f:
                existing = self._parse_config(f.read())
            
            for key in self.PRESET_KEPT_KEYS:
                if key in existing:
                    preset_settings[key] = existing[key]
            # Keep any key the game wrote that presets don't know about (future settings), so Apply never drops it
            for key, value in existing.items():
                if key not in preset_settings:
                    preset_settings[key] = value
        
        self.current_settings = preset_settings
        self.current_preset = preset_name
        self.currentPresetChanged.emit(preset_name)
        self.settingsChanged.emit()

        # Update right panel to show preset info
        self.selected_setting_key = f"preset_{preset_name}"
        self.selectedSettingChanged.emit(self.selected_setting_key)

    @pyqtProperty(str, notify=currentPresetChanged)
    def activePreset(self):
        """Get current active preset"""
        return self.current_preset
    
    # ==================== SETTING VALUE GETTERS ====================
    
    @pyqtSlot(str, result=str)
    def getSettingValue(self, setting_key):
        """Get current value for a setting"""
        if setting_key == "shadow_quality":
            dimen = self.current_settings.get("shadow_depth_dimen_min", "256")
            upres = self.current_settings.get("shadow_depth_upres_factor_max", "1")
            maxdyn = self.current_settings.get("shadow_maxdynamic", "1")
            
            if dimen == "0" and upres == "0" and maxdyn == "0":
                # What turning Dynamic Shadows off leaves behind: none of the three levels
                return "Off"
            elif dimen == "256" and upres == "1" and maxdyn == "1":
                return "Low"
            elif dimen == "256" and upres == "2" and maxdyn == "2":
                return "Medium"
            elif dimen == "512" and upres == "3" and maxdyn == "4":
                return "High"
            else:
                # A combination the game or a hand edit wrote. Named as what it is, not as Low,
                # and left alone until a level is picked.
                return "Custom"
        
        elif setting_key == "cl_fov":
            return str(self.fov_value)

        elif setting_key == "display_mode":
            fullscreen = self.current_settings.get("fullscreen", "1")
            nowindowborder = self.current_settings.get("nowindowborder", "1")

            if fullscreen == "1" and nowindowborder == "1":
                return "Fullscreen"
            elif fullscreen == "0" and nowindowborder == "1":
                return "Borderless"
            elif fullscreen == "0" and nowindowborder == "0":
                return "Windowed"
            else:
                return "Fullscreen"

        elif setting_key == "dvs_target_fps":
            target = self.getTargetFps()
            return str(target["fps"]) if target["fps"] else target["kind"]

        elif setting_key in self.extras:
            return self.getExtra(setting_key)
        elif setting_key == "config_lock":
            return "1" if self.isConfigLocked() else "0"
        elif setting_key == "launch_options":
            return self.getLaunchOptions()

        value = self.current_settings.get(setting_key, "")
        # If setting_key not found, try config_key from settings_database
        if not value:
            for tab_settings in SETTINGS_DATABASE.values():
                if setting_key in tab_settings:
                    config_key = tab_settings[setting_key].get("config_key", setting_key)
                    if config_key != setting_key:
                        value = self.current_settings.get(config_key, "")
                    break
        # Apex rewrites "2" as "2.000000". A choice reads back as the value its option writes,
        # so rows, previews and details agree either way. current_settings is left as read.
        setting = self._db_setting(setting_key)
        if value and setting and setting.get("type") == "multi_choice":
            for choice in setting.get("values", {}).values():
                if not isinstance(choice, dict) and self._same_value(value, str(choice)):
                    return str(choice)
        # A missing defaultres stays empty. last_display_width/height describe the monitor,
        # so showing them here would pass them off as a saved resolution.
        return str(value)
    
    @pyqtSlot(str, result=bool)
    def getSettingToggle(self, setting_key):
        """Get toggle state for a setting"""
        value = self.current_settings.get(setting_key, "0")
        
        if setting_key == "ssao_quality":
            return value == "4"
        elif setting_key == "map_detail_level":
            return value == "2"
        else:
            return value == "1"
    
    @pyqtSlot(str, result=float)
    def getSettingSlider(self, setting_key):
        """Get slider value for a setting"""
        if setting_key == "cl_fov":
            return float(self.fov_value)
        value = self.current_settings.get(setting_key, "0")
        try:
            return float(value)
        except:
            return 0.0
    
    # ==================== SETTING VALUE SETTERS ====================
    
    # Settings that don't affect preset selection (resolution, audio, etc)
    NON_PRESET_KEYS = {
        'defaultres', 'defaultresheight',
        'last_display_width', 'last_display_height',
        'sound_volume', 'configversion', 'new_shadow_settings', 'gamma',
        'cl_fov'
    }
    
    def _mark_custom_if_needed(self, setting_key=None):
        """Mark preset as Custom if user modifies a preset-relevant setting"""
        if self._loading_config or self.current_preset == "Custom":
            return
        if setting_key and setting_key in self.NON_PRESET_KEYS:
            return
        self.current_preset = "Custom"
        self.currentPresetChanged.emit("Custom")
    
    # When a parent setting is disabled, force dependents to "off" values.
    # When re-enabled, restore dependents to sensible defaults.
    SETTING_DEPENDENCIES = {
        "cl_ragdoll_maxcount": {
            "condition": lambda v: float(v) == 0,
            "dependents": {"cl_ragdoll_self_collision": "0"},
            "defaults":   {"cl_ragdoll_self_collision": "0"},
        },
        "shadow_enable": {
            "condition": lambda v: v == "0",
            "dependents": {
                "shadow_depth_dimen_min": "0",
                "shadow_depth_upres_factor_max": "0",
                "shadow_maxdynamic": "0"
            },
            "defaults": {
                "shadow_depth_dimen_min": "256",
                "shadow_depth_upres_factor_max": "1",
                "shadow_maxdynamic": "1"
            },
        },
        "csm_enabled": {
            "condition": lambda v: v == "0",
            "dependents": {"csm_coverage": "1", "csm_cascade_res": "128"},
            "defaults":   {"csm_coverage": "1", "csm_cascade_res": "128"},
        },
        "r_createmodeldecals": {
            "condition": lambda v: v == "0",
            "dependents": {"r_decals": "0"},
            "defaults":   {"r_decals": "128"},
        },
    }
    
    def _enforce_dependencies(self, setting_key):
        """When a parent is toggled, update dependent settings accordingly"""
        dep = self.SETTING_DEPENDENCIES.get(setting_key)
        if not dep:
            return
        
        current_value = self.current_settings.get(setting_key, "0")
        if dep["condition"](current_value):
            # Parent is off — save current values then force to off
            for dep_key, off_value in dep["dependents"].items():
                current_dep_val = self.current_settings.get(dep_key)
                if current_dep_val and current_dep_val != off_value:
                    self._saved_dependent_values[dep_key] = current_dep_val
                self.current_settings[dep_key] = off_value
        else:
            # Parent is on — restore saved values, or use defaults
            for dep_key, default_value in dep.get("defaults", {}).items():
                off_value = dep["dependents"].get(dep_key)
                if self.current_settings.get(dep_key) == off_value:
                    restored = self._saved_dependent_values.pop(dep_key, default_value)
                    self.current_settings[dep_key] = restored
    
    # Ranges for the values a user can type rather than pick. Sliders get their bounds
    # from SLIDER_RANGES instead. Frametimes are microseconds: 2000 is 500 FPS, 33333 is 30.
    TYPED_RANGES = {
        "defaultres": (640, 7680),
        "defaultresheight": (480, 4320),
        "last_display_width": (640, 7680),
        "last_display_height": (480, 4320),
        "dvs_gpuframetime_min": (2000, 33333),
        "dvs_gpuframetime_max": (2000, 33333),
    }

    def _snap_to_step(self, setting_key, value):
        """Round a slider value to the step it is defined in.

        A drag reports every pixel it passes over, so the raw number carries far more
        precision than the control has stops. Snapping here means the config file, the
        change count and the preview all see the value the handle is sitting on.
        """
        step = SLIDER_STEPS.get(setting_key)
        if not step:
            return value
        try:
            number = float(value)
        except (ValueError, TypeError):
            return value
        snapped = round(number / step) * step
        decimals = max(0, -int(math.floor(math.log10(step)))) if step < 1 else 0
        snapped = round(snapped, decimals)
        return int(snapped) if decimals == 0 else snapped

    def _clamp_value(self, setting_key, value):
        """Hold a value inside the range the engine reads.

        Returns the value untouched when it is already in range, is not a number,
        or has no known range, so nothing is reformatted for the sake of it.
        """
        bounds = self.TYPED_RANGES.get(setting_key) or SLIDER_RANGES.get(setting_key)
        if not bounds:
            return str(value)
        low, high = bounds
        try:
            number = float(value)
        except (ValueError, TypeError):
            return str(value)
        if low <= number <= high:
            return str(value)
        number = max(low, min(high, number))
        whole = isinstance(low, int) and isinstance(high, int)
        return str(int(number)) if whole else f"{number:g}"

    @pyqtSlot(str, str)
    def setSetting(self, setting_key, value):
        """Set a setting value"""
        value = self._clamp_value(setting_key, value)
        self.current_settings[setting_key] = str(value)
        self._mark_custom_if_needed(setting_key)
        # Auto-select the corresponding setting for the right panel
        self._auto_select_setting(setting_key)
        self.settingValueChanged.emit(setting_key, str(value))
        self.settingsChanged.emit()
    
    def _auto_select_setting(self, config_key):
        """Find the settings database entry for a raw config key and select it"""
        for tab_settings in SETTINGS_DATABASE.values():
            for db_key, setting_info in tab_settings.items():
                if setting_info.get("config_key") == config_key or db_key == config_key:
                    if self.selected_setting_key != db_key:
                        self.selected_setting_key = db_key
                        self.selectedSettingChanged.emit(db_key)
                    return
    
    @pyqtSlot(str, bool)
    def setSettingToggle(self, setting_key, enabled):
        """Set toggle setting"""
        if setting_key == "ssao_quality":
            value = "4" if enabled else "0"
        elif setting_key == "map_detail_level":
            value = "2" if enabled else "1"
        else:
            value = "1" if enabled else "0"
        
        self.current_settings[setting_key] = value
        self._enforce_dependencies(setting_key)
        self._mark_custom_if_needed()
        self.selectSetting(setting_key)
        self.settingValueChanged.emit(setting_key, value)
        self.settingsChanged.emit()
    
    @pyqtSlot(str, float)
    def setSettingSlider(self, setting_key, value):
        """Set slider setting"""
        if setting_key == "cl_fov":
            self.fov_value = max(70, min(120, round(value)))
            self.selectSetting(setting_key)
            self.settingValueChanged.emit(setting_key, str(self.fov_value))
            self.settingsChanged.emit()
            return
        value = self._snap_to_step(setting_key, value)
        value = self._clamp_value(setting_key, value)
        self.current_settings[setting_key] = str(value)
        self._enforce_dependencies(setting_key)
        self._mark_custom_if_needed()
        self.selectSetting(setting_key)
        self.settingValueChanged.emit(setting_key, str(value))
        self.settingsChanged.emit()
    
    @pyqtSlot(str, str)
    def setSettingChoice(self, setting_key, choice):
        """Set multi-choice setting"""
        if self._write_choice(setting_key, choice):
            self.selectSetting(setting_key)
            self.settingsChanged.emit()

    def _write_choice(self, setting_key, choice):
        """Write a choice's values without selecting the setting. True if it was one."""
        for tab_settings in SETTINGS_DATABASE.values():
            if setting_key in tab_settings:
                setting_info = tab_settings[setting_key]
                if "values" in setting_info and choice in setting_info["values"]:
                    value = setting_info["values"][choice]
                    if isinstance(value, dict):
                        for k, v in value.items():
                            self.current_settings[k] = str(v)
                    else:
                        self.current_settings[setting_key] = str(value)
                    self._mark_custom_if_needed()
                    return True
        return False
    
    # ==================== SEARCH ====================

    # Some settings are edited inside another setting's row, so the row to scroll to is
    # not always the setting itself.
    SEARCH_ROW_ALIASES = {"defaultres": "resolution", "defaultresheight": "resolution"}

    # Extra words a setting should be findable by, where the config_key alone is not what
    # a person would type.
    SEARCH_EXTRA_TERMS = {
        "cl_fov": "cl_fovScale field of view fov",
        "ssao_quality": "ambient occlusion shadows",
        "resolution": "stretched stretch aspect ratio 4:3 16:10 5:4",
        "stretched": "letterbox pillarbox black bars",
        "hide_hud": "interface ui screenshot clip gameui_hide bind",
        "launch_check": "steam ea app launch options compare",
        "audio_unfocused": "background audio sound focus alt-tab",
    }

    TAB_LABELS = {"graphics": "Graphics", "textures": "Textures", "shadows": "Shadows",
                  "effects": "Effects", "performance": "Performance", "display": "Display",
                  "extras": "Extras"}

    def _search_value(self, key, setting):
        """What a setting is set to right now, as a search result shows it."""
        try:
            if key == "resolution":
                width, height = self.getSettingValue("defaultres"), self.getSettingValue("defaultresheight")
                return f"{width} x {height}" if width and height else "Not set"
            if key == "cl_fov":
                return str(self.fov_value)
            if setting.get("type") == "extra":
                if key == "config_lock":
                    return "Locked" if self.isConfigLocked() else "Unlocked"
                if key == "fps_cap":
                    return f"{self.extras['fps_cap']} FPS" if self.extras.get("fps_cap") else "Uncapped"
                if key == "hide_hud":
                    return self.extras.get("hide_hud_key", "F8") if self.extras.get("hide_hud") else "Off"
                if isinstance(self.extras.get(key), bool):
                    return "On" if self.extras[key] else "Off"
                return ""
            return str(self._get_current_option_label(setting, key) or "")
        except Exception:
            return ""

    def _search_actions(self):
        """Things the palette can do, not just find. Only the ones that make sense right now."""
        actions = []
        count = len(self._unsaved_items)
        if self._config_connected and count:
            actions.append({"action": "apply", "name": f"Apply {count} change{'' if count == 1 else 's'}", "hint": "Ctrl+S"})
            actions.append({"action": "review", "name": "Review changes", "hint": ""})
        for preset in PRESETS:
            if preset != self.current_preset:
                actions.append({"action": "preset:" + preset, "name": f"Switch to {preset}", "hint": "Preset"})
        actions.append({"action": "launch", "name": "Launch Apex", "hint": ""})
        actions.append({"action": "copy", "name": "Copy settings code", "hint": "Share"})
        actions.append({"action": "paste", "name": "Paste settings code", "hint": "Share"})
        actions.append({"action": "save", "name": "Save settings to file", "hint": "Share"})
        actions.append({"action": "import", "name": "Open settings file", "hint": "Share"})
        actions.append({"action": "connect",
                        "name": "Change Apex folder" if self._config_connected else "Connect Apex folder", "hint": ""})
        return [dict(a, kind="action", key="", tab="", row="", tabLabel="", value="", detail=a["hint"])
                for a in actions]

    @pyqtSlot(str, result=QVariant)
    def searchSettings(self, query):
        """Settings whose name, description or config key matches, best first, then matching
        actions. An empty query lists the actions."""
        text = (query or "").strip().lower()
        if not text:
            return self._search_actions()
        results = []
        for tab, settings in SETTINGS_DATABASE.items():
            for key, setting in settings.items():
                name = setting.get("name", "")
                config_key = setting.get("config_key", "")
                extra = self.SEARCH_EXTRA_TERMS.get(key, "")
                where = f"{setting.get('file', '')} {setting.get('where', '')}"
                haystack = f"{name} {setting.get('description', '')} {config_key} {where} {key} {extra}".lower()
                if text not in haystack:
                    continue
                lowered = name.lower()
                if lowered.startswith(text):
                    rank = 0
                elif text in lowered:
                    rank = 1
                elif text in f"{config_key} {key}".lower():
                    rank = 2
                else:
                    rank = 3
                # A control that writes several keys lists those, not its internal name
                choices = setting.get("values")
                composite = isinstance(choices, dict) and any(isinstance(v, dict) for v in choices.values())
                detail = ", ".join(next(v for v in choices.values() if isinstance(v, dict))) if composite else (config_key or key)
                results.append({"kind": "setting", "key": key, "name": name, "tab": tab,
                                "row": self.SEARCH_ROW_ALIASES.get(key, key),
                                "tabLabel": self.TAB_LABELS.get(tab, tab.title()),
                                "detail": detail, "value": self._search_value(key, setting),
                                "rank": rank})
        results.sort(key=lambda r: (r["rank"], r["name"]))
        actions = [a for a in self._search_actions() if text in a["name"].lower()]
        return results[:8] + actions[:4]

    # ==================== SELECTED SETTING INFO ====================
    
    # Sub-values that are edited inside another setting's row and have no details entry
    # of their own. Selecting one shows its parent instead of blanking the panel.
    SETTING_PARENTS = {"hide_hud_key": "hide_hud"}

    @pyqtSlot(str)
    def selectSetting(self, setting_key):
        """Set the currently selected setting (for right panel display)"""
        setting_key = self.SETTING_PARENTS.get(setting_key, setting_key)
        self.selected_setting_key = setting_key
        self.selectedSettingChanged.emit(setting_key)
    
    def _get_current_option_label(self, setting, setting_key):
        """Get the human-readable option label for the current value of a setting"""
        setting_type = setting.get("type", "")
        config_key = setting.get("config_key", setting_key)

        # Special handling for composite settings
        if setting_key == "shadow_quality":
            return self.getSettingValue("shadow_quality")
        if setting_key == "display_mode":
            return self.getSettingValue("display_mode")
        if setting_key == "dvs_target_fps":
            return self._review_label("dvs_target_fps",
                                      {k: self.current_settings.get(k) for k in self.TARGET_FPS_KEYS})

        if setting_type == "toggle":
            values = setting.get("values", {})
            current_val = self.current_settings.get(config_key, "")
            for label, cfg_val in values.items():
                if self._same_value(current_val, str(cfg_val)):
                    return label
            # Fallback for toggle
            return "Enabled" if current_val in ("1", "4", "2") else "Disabled"

        elif setting_type == "multi_choice":
            values = setting.get("values", {})
            current_val = self.current_settings.get(config_key, "")
            for label, cfg_val in values.items():
                if isinstance(cfg_val, dict):
                    # Composite value — check if all sub-keys match
                    match = all(
                        self._same_value(self.current_settings.get(k, ""), str(v))
                        for k, v in cfg_val.items()
                    )
                    if match:
                        return label
                else:
                    if self._same_value(current_val, str(cfg_val)):
                        return label
            return current_val  # fallback to raw value

        elif setting_type == "slider":
            return self._format_slider(setting, self.current_settings.get(config_key, ""))

        elif setting_type == "number_input":
            current_val = self.current_settings.get(config_key, "")
            return str(current_val)

        return self.current_settings.get(config_key, "")

    # Target FPS is one choice written to both frame time keys
    TARGET_FPS_KEYS = ("dvs_gpuframetime_min", "dvs_gpuframetime_max")
    # Apex's own Video menu stops Adaptive Resolution FPS Target at 100, so this does too.
    TARGET_FPS_MIN, TARGET_FPS_MAX = 30, 100
    TARGET_FPS_PRESETS = (60, 75, 100)
    # What Apex's menu actually wrote, read from videoconfig.txt after setting the target in
    # game (2026-09-16). Each gave a band, not one value: 95% and 98% of the target's frame
    # time, the lower end rounded up and the upper end rounded down (60: 15833.3 -> 15834,
    # 16333.3 -> 16333).
    TARGET_FPS_OBSERVED = {60: (15834, 16333), 100: (9500, 9800)}
    # Every other target is derived with that same rule. Both observations fit it exactly, but
    # the rule itself is UNVERIFIED for other targets. Add an observed band here to replace one.
    TARGET_FPS_BAND = (0.95, 0.98)
    # What Apex ships in videoconfig.txt before anyone touches the menu
    TARGET_FPS_GAME_DEFAULT = (15000, 16500)

    @classmethod
    def targetFpsBand(cls, fps):
        """The (min, max) frame times, in microseconds, written for a target."""
        if fps in cls.TARGET_FPS_OBSERVED:
            return cls.TARGET_FPS_OBSERVED[fps]
        frame = 1000000.0 / fps
        # Rounded to 6 places first, so 10000 x 0.95 stays 9500 rather than 9500.000000000002
        return (math.ceil(round(frame * cls.TARGET_FPS_BAND[0], 6)),
                math.floor(round(frame * cls.TARGET_FPS_BAND[1], 6)))

    @classmethod
    def targetFpsFor(cls, low, high):
        """What two frame time values mean: a target this editor can name, Apex's own
        default, or something else (an older single value, or a target above 100 written by
        hand), which is shown as Custom and never rewritten unless a target is picked."""
        try:
            pair = (int(float(low)), int(float(high)))
        except (TypeError, ValueError):
            return {"fps": 0, "kind": "custom", "label": "Custom"}
        for fps in range(cls.TARGET_FPS_MIN, cls.TARGET_FPS_MAX + 1):
            if cls.targetFpsBand(fps) == pair:
                return {"fps": fps, "kind": "preset" if fps in cls.TARGET_FPS_PRESETS else "custom",
                        "label": f"{fps} FPS"}
        if pair == cls.TARGET_FPS_GAME_DEFAULT:
            return {"fps": 0, "kind": "default", "label": "Game default"}
        return {"fps": 0, "kind": "custom", "label": "Custom"}

    @pyqtSlot(result=QVariant)
    def getTargetFps(self):
        return self.targetFpsFor(self.current_settings.get("dvs_gpuframetime_min"),
                                 self.current_settings.get("dvs_gpuframetime_max"))

    @pyqtSlot(int)
    def setTargetFps(self, fps):
        """Write a target as the band Apex writes, within the range Apex's menu offers."""
        fps = max(self.TARGET_FPS_MIN, min(self.TARGET_FPS_MAX, int(fps)))
        low, high = self.targetFpsBand(fps)
        self.current_settings["dvs_gpuframetime_min"] = str(low)
        self.current_settings["dvs_gpuframetime_max"] = str(high)
        self._mark_custom_if_needed("dvs_gpuframetime_min")
        self.selectSetting("dvs_target_fps")
        self.settingsChanged.emit()

    @staticmethod
    def _format_slider(setting, value):
        """A slider value at the precision its step allows: 8 rather than 8.00, 2.0 rather than 2.000000."""
        try:
            number = float(value)
        except (TypeError, ValueError):
            return str(value)
        step = setting.get("range", {}).get("step", 1)
        decimals = 0 if float(step).is_integer() else len(str(step).split(".")[1])
        return f"{number:.{decimals}f}"

    @staticmethod
    def _setting_source(setting):
        """("File", name) for the Apex file a setting is written to, or ("Where", place) for
        one that is not written to an Apex file."""
        name = setting.get("file")
        if not name and setting.get("type") != "extra":
            name = "profile.cfg" if setting.get("profile_cfg") else "videoconfig.txt"
        if name:
            return ("Files" if "," in name else "File"), name
        return "Where", setting.get("where", "")

    @pyqtSlot(result=QVariant)
    def getSelectedSettingInfo(self):
        """What the details panel shows, plus facts: the raw line each key holds, for the
        technical footer. One entry per key; a bare value (a path, the launch options string)
        has an empty key."""
        info = self._selected_setting_info()
        info["facts"] = self._detail_facts(self.selected_setting_key, info)
        return info

    @pyqtSlot(str)
    def copyText(self, text):
        """Put one line from the details footer on the clipboard."""
        QGuiApplication.clipboard().setText(str(text))

    @pyqtSlot(str, result=str)
    def getSettingShort(self, key):
        """The one-line subtitle a setting's row shows, kept beside its description."""
        setting = self._db_setting(key)
        return setting.get("short", "") if setting else ""

    # Launch toggles and the options each one adds
    LAUNCH_TOGGLE_OPTIONS = {
        "novid": ["-novid"],
        "lobby_uncap": ["+lobby_max_fps 0"],
        "render_thread": ["-no_render_on_input_thread"],
        "stretched": ["+mat_letterbox_aspect_min 1.0", "+mat_letterbox_aspect_threshold 0", "+mat_wide_pillarbox 0"],
    }

    def _detail_facts(self, key, info):
        if info.get("is_preset"):
            return []
        if key == "cl_fov":
            return [{"key": "cl_fovScale", "value": info.get("value", "")}]
        if key in ("resolution", "defaultres", "defaultresheight"):
            return [{"key": k, "value": self.current_settings.get(k) or "not set"} for k in ("defaultres", "defaultresheight")]
        setting = self._db_setting(key)
        if setting is None:
            return []
        if setting.get("type") == "extra":
            return self._extra_facts(key, setting, info)
        keys = [k.strip() for k in info.get("config_key", "").split(",") if k.strip()]
        if len(keys) == 1:
            value = info.get("value") or ""
            return [{"key": keys[0], "value": "not set" if value in ("", "Not set") else value}]
        return [{"key": k, "value": self.current_settings.get(k) or "not set"} for k in keys]

    def _extra_facts(self, key, setting, info):
        on = bool(self.extras.get(key))
        if key in self.LAUNCH_TOGGLE_OPTIONS:
            return [{"key": option, "value": "added" if on else "not added"} for option in self.LAUNCH_TOGGLE_OPTIONS[key]]
        if key == "fps_cap":
            cap = self.extras.get("fps_cap")
            return [{"key": "+fps_max", "value": str(cap) if cap else "not added"}]
        if key == "launch_options":
            text = self.getLaunchOptions()
            return [{"key": "", "value": text}] if text else []
        if key in self.PROFILE_TOGGLES:
            cvar, on_value, off_value = self.PROFILE_TOGGLES[key][0]
            return [{"key": cvar, "value": on_value if on else (off_value if off_value is not None else "removed")}]
        if key in ("reflex", "reflex_boost"):
            return [{"key": setting.get("config_key", ""), "value": "1" if on else "0"}]
        if key == "hide_hud":
            return [{"key": "bind_US_standard", "value": (self.extras.get("hide_hud_key") or "F8") if on else "not bound"}]
        if key == "reticle_color":
            return [{"key": "reticle_color", "value": self.extras.get("reticle_color", "")}]
        if key == "config_folder":
            return [{"key": "", "value": self.getRootFolder()}] if self.getRootFolder() else []
        if key == "game_exe":
            return [{"key": "", "value": self.game_exe_path}] if self.game_exe_path else []
        if key == "update_check":
            return [{"key": "update_check", "value": "true" if on else "false"}]
        if key == "config_backup":
            return [{"key": "*.apexeditor.bak", "value": info.get("value", "")}]
        return []

    def _selected_setting_info(self):
        """What the details panel shows for the selected setting.

        source_label and source name the file the setting is written to, or where it lives
        when that is not an Apex file. config_key and value are the raw keys and values as the
        file holds them, comma separated when one control writes several. option_label is the
        readable value for the badge. stat_label and stat are a measured figure, only where
        there is one.
        """
        key = self.selected_setting_key
        if key.startswith("preset_"):
            preset_name = key[7:]
            if preset_name in PRESET_INFO:
                info = PRESET_INFO[preset_name]
                written = [k for k in PRESETS[preset_name] if k not in self.PRESET_KEPT_KEYS]
                return {"name": info["name"], "source_label": "File", "source": "videoconfig.txt",
                        "config_key": f"{len(written)} keys", "value": preset_name,
                        "option_label": info["option_label"], "description": info["description"],
                        "is_preset": True}

        # FOV is kept in profile.cfg as a scale, not in current_settings
        if key == "cl_fov":
            setting = self._db_setting("cl_fov")
            return {"name": setting["name"], "source_label": "File", "source": "profile.cfg",
                    "config_key": "cl_fovScale", "value": f"{self._fov_to_scale(self.fov_value):.2f}",
                    "option_label": str(self.fov_value), "description": setting["description"]}

        # Resolution is three keys pretending to be one setting, so describe the choice
        if key in ("resolution", "defaultres", "defaultresheight"):
            width = self.getSettingValue("defaultres")
            height = self.getSettingValue("defaultresheight")
            mode = self.getResolutionMode()
            aspect = self.getCurrentAspect()
            native_width, native_height = self._native_resolution()
            native_aspect = self._aspect_name(native_width, native_height)
            quality = self.getCurrentQuality()
            if mode == "native":
                name = "Native Resolution"
                label = "Native"
                text = "Your display's own size, drawn and shown one for one."
            elif aspect:
                name = f"{aspect} Stretched"
                label = quality or "Custom size"
                text = (f"{aspect} stretched to fill your {native_aspect} display. "
                        f"Render Quality changes pixel count without changing the stretch.")
                if quality:
                    text += f" {quality} uses {width} x {height}."
            else:
                name = "Custom Resolution"
                pair = self._resolution_pair()
                label = self._aspect_name(*pair) if pair else "Not set"
                text = ("Whatever size you set. Narrower than your display and the game will "
                        "letterbox it unless stretching is on.")
                if pair is None:
                    text = ("videoconfig.txt has no usable resolution, so Apex picks its own. "
                            "Nothing is written here until you enter a size and Apply.")
            return {"name": name, "source_label": "File", "source": "videoconfig.txt",
                    "config_key": "defaultres, defaultresheight",
                    "value": f"{width} x {height}" if width or height else "Not set",
                    "option_label": label,
                    "stat_label": "Pixel load", "stat": f"{self.getPixelLoad()}% of native",
                    "description": text}

        setting = self._db_setting(key)
        if setting is None:
            return {"name": "No setting selected", "source_label": "", "source": "",
                    "config_key": "", "value": "", "option_label": "", "description": ""}
        source_label, source = self._setting_source(setting)
        info = {"name": setting.get("name", ""), "source_label": source_label, "source": source,
                "description": setting.get("description", "")}

        if setting.get("type") == "extra":
            label = None
            if key == "config_lock":
                val = "Locked" if self.isConfigLocked() else "Unlocked"
            elif key == "fps_cap":
                val = "Uncapped" if not self.extras.get("fps_cap") else f"{self.extras['fps_cap']} FPS"
            elif key == "reticle_color":
                val = self.extras.get("reticle_color", "")
            elif key == "launch_options":
                val = self.getLaunchOptions() or "(none)"
            elif key == "profiles":
                val = f"{len(self._read_profiles())} saved"
            elif key == "config_folder":
                val = self.getRootFolder() or "Not connected"
                # The path goes in Value, where it can wrap; the badge only says whether there is one
                label = "Connected" if self.getRootFolder() else "Not connected"
            elif key == "game_exe":
                val = os.path.basename(self.game_exe_path) if self.game_exe_path else "Not set"
            elif key == "app_reset":
                val = ""
            elif key == "config_backup":
                val = "Ready" if self.hasBackup() else "None yet"
            else:
                val = "On" if self.extras.get(key) else "Off"
            return dict(info, config_key=setting.get("config_key", ""), value=val,
                        option_label=val if label is None else label)

        # The raw keys this control writes, in file order
        choices = setting.get("values")
        composite = isinstance(choices, dict) and any(isinstance(v, dict) for v in choices.values())
        if composite:
            keys = list(next(v for v in choices.values() if isinstance(v, dict)))
        elif key == "dvs_target_fps":
            keys = list(self.TARGET_FPS_KEYS)
        else:
            keys = [setting.get("config_key", key)]
        if not any(self.current_settings.get(k) for k in keys):
            value = "Not set"
        elif len(keys) > 1:
            value = ", ".join(self.current_settings.get(k) or "not set" for k in keys)
        elif setting.get("type") == "slider":
            value = self._format_slider(setting, self.current_settings.get(keys[0]))
        elif setting.get("type") == "multi_choice":
            value = self.getSettingValue(key)
        else:
            value = self.current_settings.get(keys[0])
        return dict(info, config_key=", ".join(keys), value=value,
                    option_label=self._get_current_option_label(setting, key))

    # Values whose picture belongs to another setting. No decals allowed looks the same as
    # Surface Decals off: a bare wall.
    PREVIEW_ALIASES = {("r_decals", "0"): "r_createmodeldecals_0"}

    # Dynamic Texture Streaming works over time, so no still could show it, and without this
    # it would borrow its parent's picture.
    PREVIEW_HELD_BACK = ("dynamic_streaming_budget",)

    # Why a setting has no picture, said under its description. A setting on this list that
    # gains a capture stops showing the line by itself, because a picture wins.
    NO_PREVIEW_REASON = {
        "shadow_enable": "No preview. Captures at Off and On look the same in current Apex.",
        "shadow_quality": "No preview. Captures at Low and High look the same in current Apex.",
        "mat_picmip": "No preview yet. Needs captures at High and Low in the same spot.",
        "mat_mip_linear": "No preview. The change is a soft band that moves with you; a still cannot show it.",
        "dynamic_streaming_budget": "No preview. It works over time, loading textures as you play.",
        "particle_cpu_level": "No preview yet. Needs captures of the same effect at Low and High.",
        "cl_particle_fallback_base": "No preview. No visible difference has been found in play.",
        "cl_particle_fallback_multiplier": "No preview. No visible difference has been found in play.",
        "volumetric_fog": "No preview yet. Needs captures at Off and On from the same spot.",
        "fadeDistScale": "No preview. Too subtle to show in a still.",
        "cl_ragdoll_self_collision": "No preview. Too subtle to show in a still.",
    }

    @pyqtSlot(str, result=str)
    def getNoPreviewReason(self, setting_key):
        """The one line said where a setting has no picture, or "" when it has one or none is owed."""
        if self.getPreviewImage(setting_key, self.getSettingValue(setting_key)):
            return ""
        return self.NO_PREVIEW_REASON.get(setting_key, "")

    def _preview_find(self, stem):
        """previews/<stem> with the first extension that exists, else None."""
        for ext in (".webp", ".png"):
            if os.path.exists(os.path.join(BASE_DIR, "previews", stem + ext)):
                return f"previews/{stem}{ext}"
        return None

    def _preview_steps(self, setting_key):
        """The values a setting can take, in order, as [(label, value)], or [] for a slider."""
        setting = self._db_setting(setting_key)
        if setting is None:
            return []
        values = setting.get("values") or {}
        order = setting.get("options") or list(values.keys())
        return [(label, str(values[label])) for label in order if label in values and not isinstance(values[label], dict)]

    def _captured(self, setting_key):
        """Every value this setting has a capture for, as [(label, value, path)] in the
        setting's own order. An alias counts as a capture of the value it stands for."""
        found = []
        steps = self._preview_steps(setting_key)
        if steps:
            for label, value in steps:
                alias = self.PREVIEW_ALIASES.get((setting_key, value))
                path = (alias and self._preview_find(alias)) or self._preview_find(f"{setting_key}_{value}")
                if path:
                    found.append((label, value, path))
            return found
        setting = self._db_setting(setting_key)
        rng = (setting or {}).get("range")
        if not rng:
            return []
        # A slider: the files say which values were captured
        folder = os.path.join(BASE_DIR, "previews")
        if not os.path.isdir(folder):
            return []
        for name in sorted(os.listdir(folder)):
            stem, ext = os.path.splitext(name)
            if ext not in (".webp", ".png") or not stem.startswith(setting_key + "_"):
                continue
            try:
                value = float(stem[len(setting_key) + 1:])
            except ValueError:
                continue
            found.append((stem[len(setting_key) + 1:], value, f"previews/{name}"))
        found.sort(key=lambda t: t[1])
        return found

    def _nearest_capture(self, setting_key, value):
        """(label, path, exact) for the capture nearest this value, or None. Between two
        captures the upper one wins, since the setting is then at least that far along."""
        captured = self._captured(setting_key)
        if not captured:
            return None
        steps = self._preview_steps(setting_key)
        if steps:
            order = [v for _, v in steps]
            if str(value) not in order:
                # A value the editor does not offer, such as one Apex's own menu wrote
                # (Texture Filtering at 4x). Show the nearest captured number and say so.
                numbers = []
                for label, captured_value, path in captured:
                    try:
                        numbers.append((float(captured_value), label, path))
                    except (TypeError, ValueError):
                        return None
                try:
                    here = float(value)
                except (TypeError, ValueError):
                    return None
                best = min(numbers, key=lambda t: (abs(t[0] - here), -t[0]))
                return best[1], best[2], False
            here = order.index(str(value))
            best = min(captured, key=lambda t: (abs(order.index(t[1]) - here), -order.index(t[1])))
            return best[0], best[2], best[1] == str(value)
        try:
            here = float(value)
        except (TypeError, ValueError):
            return None
        best = min(captured, key=lambda t: (abs(t[1] - here), -t[1]))
        return best[0], best[2], abs(best[1] - here) < 1e-6

    @pyqtSlot(str, str, result=str)
    def getPreviewCapturedAt(self, setting_key, value):
        """The label of the capture on show when it is not the value chosen, else "". Texture
        Streaming at 4GB shows the 8GB capture and says so."""
        if setting_key in self.PREVIEW_HELD_BACK or setting_key.startswith("preset_"):
            return ""
        near = self._nearest_capture(setting_key, value)
        if near is None or near[2]:
            return ""
        return near[0]

    @pyqtSlot(str, str, result=QVariant)
    def getPreviewCompare(self, setting_key, value):
        """The picture to hold the current one against: the capture at the other end of the
        setting. {"path", "label", "current", "side"} or {} when there is nothing to compare.
        side is where the other state sits in the setting's own order: "left" when it is the
        lower one, "right" when it is the higher, so Off is always on the left."""
        if setting_key in self.PREVIEW_HELD_BACK or setting_key.startswith("preset_"):
            return {}
        captured = self._captured(setting_key)
        near = self._nearest_capture(setting_key, value)
        if len(captured) < 2 or near is None:
            return {}
        first, last = captured[0], captured[-1]
        other = last if near[1] == first[2] else first
        if other[2] == near[1]:
            return {}
        return {"path": other[2], "label": other[0], "current": near[0],
                "side": "right" if other is last else "left"}

    @pyqtSlot(str, str, result=str)
    def getPreviewImage(self, setting_key, value):
        """Get preview image path for a setting at a given value.
        Looks for the capture nearest the value: previews/{setting_key}_{value}.webp (then .png)
        Falls back to: previews/{setting_key}.webp (then .png).
        Returns "" when there is no picture, and the details panel then shows none.
        """
        find = self._preview_find

        if setting_key in self.PREVIEW_HELD_BACK:
            return ""

        # Handle preset virtual keys
        if setting_key.startswith("preset_"):
            preset_name = setting_key[7:].lower()
            return find(f"preset_{preset_name}") or ""

        # A setting with captures shows the one nearest the chosen value, and the panel
        # says which when it is not the value itself. LOD has captures at 0.6 and 2.0 only,
        # so 1.0 shows 0.6 and 1.3 upward shows 2.0, named as such. No in-between is invented.
        near = self._nearest_capture(setting_key, value)
        if near is not None:
            return near[1]

        specific = find(f"{setting_key}_{value}")
        if specific:
            return specific

        general = find(setting_key)
        if general:
            return general

        return ""

    # ==================== SCREEN / RESOLUTION ====================

    def _native_resolution(self):
        """The real pixel size of the screen this window is on.

        Asked of Qt, which asks the window system. Nothing is read from disk, the
        registry or the GPU, and nothing leaves the machine. Qt reports a logical size
        that Windows display scaling has already divided down, so multiplying by the
        device pixel ratio is what turns 1707x960 at 150% back into 2560x1440.

        The window's own screen, not the primary one, so a second monitor gets the
        right answer.
        """
        screen = None
        if self.screen_choice:
            screen = next((s for s in QGuiApplication.screens()
                           if s.name() == self.screen_choice), None)
        if screen is None and self._window is not None:
            try:
                screen = self._window.screen()
            except Exception:
                screen = None
        if screen is None:
            screen = QGuiApplication.primaryScreen()
        if screen is None:
            return 1920, 1080
        size = screen.size()
        ratio = screen.devicePixelRatio() or 1.0
        width = int(round(size.width() * ratio))
        height = int(round(size.height() * ratio))
        if width < 640 or height < 480:
            return 1920, 1080
        return width, height

    @pyqtProperty(float, notify=uiScaleChanged)
    def uiScale(self):
        """How much the whole 1440x1024 layout is scaled for this screen.

        1.0 on a 1440-tall desktop, proportionally smaller or larger elsewhere (see
        _ui_scale_for). The same factor is used on both axes so nothing is stretched.
        """
        return self._ui_scale

    def _fit_window_to_screen(self):
        """Size the window to the design canvas at this screen's UI scale.

        Qt reports geometry in logical pixels, which is what the QML layout is measured
        in, so Windows display scaling goes through the same arithmetic: 1920x1080 at
        150% is a 1280x720 desktop here and gets the same treatment as a small panel.
        availableGeometry, not the raw resolution, decides whether it fits, so the
        taskbar is accounted for.
        """
        window = self._window
        if window is None:
            return
        screen = window.screen() or QGuiApplication.primaryScreen()
        if screen is None:
            return
        area = screen.availableGeometry()
        scale = _ui_scale_for(screen.geometry().height(), area.width(), area.height())
        width, height = round(DESIGN_WIDTH * scale), round(DESIGN_HEIGHT * scale)
        if abs(scale - self._ui_scale) > 0.0005:
            self._ui_scale = scale
            self.uiScaleChanged.emit()
        window.setWidth(width)
        window.setHeight(height)
        window.setMask(_rounded_mask(width, height, max(6, round(DESIGN_RADIUS * scale))))
        if not self._fitted_once:
            # Centre on the first fit only; after that the window is where the user put it
            self._fitted_once = True
            window.setPosition(area.x() + (area.width() - width) // 2,
                               area.y() + (area.height() - height) // 2)
        else:
            # Moving to a smaller screen shrinks the window, so keep it fully on that screen
            x = min(max(window.x(), area.x()), area.x() + area.width() - width)
            y = min(max(window.y(), area.y()), area.y() + area.height() - height)
            if (x, y) != (window.x(), window.y()):
                window.setPosition(x, y)

    @pyqtSlot(result=QVariant)
    def getScreens(self):
        """Every connected display. Only worth showing when there is more than one."""
        screens = []
        for screen in QGuiApplication.screens():
            size = screen.size()
            ratio = screen.devicePixelRatio() or 1.0
            screens.append({"name": screen.name(),
                            "width": int(round(size.width() * ratio)),
                            "height": int(round(size.height() * ratio))})
        return screens

    @pyqtSlot(str)
    def setScreenChoice(self, name):
        """Pin the display Apex will launch on, when the window's own is the wrong guess."""
        self.screen_choice = name or ""
        self._save_app_state()
        self.selectSetting("resolution")
        self.settingsChanged.emit()

    @pyqtSlot(result=QVariant)
    def getNativeResolution(self):
        width, height = self._native_resolution()
        return {"width": width, "height": height}

    @staticmethod
    def _aspect_name(width, height):
        """The ratio a person would recognise, not the raw reduced fraction.

        Laptop panels like 1366x768 reduce to 683:384, which means nothing to anyone,
        so anything within a rounding error of a known ratio gets that name instead.
        """
        from math import gcd
        known = ((16, 9), (16, 10), (4, 3), (5, 4), (3, 2), (21, 9), (32, 9), (64, 27))
        if height <= 0:
            return ""
        ratio = width / float(height)
        for across, down in known:
            if abs(ratio - across / float(down)) < 0.015:
                return f"{across}:{down}"
        divisor = gcd(int(width), int(height)) or 1
        return f"{int(width) // divisor}:{int(height) // divisor}"

    # Stretching is one decision, the aspect ratio, because that is the only thing that
    # changes the geometry. 1920x1440, 1440x1080 and 1280x960 stretch identically on a
    # 16:9 display; they differ only in how many pixels are drawn. So the aspect is the
    # choice, and the resolution behind it is picked quality-first and can be overridden.
    STRETCH_ASPECTS = (("16:10", 16, 10, False), ("4:3", 4, 3, True), ("5:4", 5, 4, False))

    # Heights real displays and drivers use, largest first. Widths are only ever derived
    # where the division is exact, so no off-ratio size like 1228.8 x 768 can be produced.
    STANDARD_HEIGHTS = (2160, 1600, 1440, 1200, 1152, 1080, 1024, 960, 900, 864, 800, 768, 720)

    def _aspect_sizes(self, across, down):
        """Every exact-ratio size of this shape that fits the display, largest first."""
        native_width, native_height = self._native_resolution()
        sizes = []
        for height in self.STANDARD_HEIGHTS:
            if height > native_height or height % down:
                continue
            width = height * across // down
            if width > native_width or width < 640:
                continue
            if (width, height) == (native_width, native_height):
                continue
            sizes.append({"width": width, "height": height})
        return sizes

    def _stretch_aspects(self, include_niche):
        """The shapes this display can stretch to, each with its quality-first size."""
        native_width, native_height = self._native_resolution()
        native_ratio = native_width / float(native_height)
        aspects = []
        for aspect, across, down, popular in self.STRETCH_ASPECTS:
            if not include_niche and not popular and aspect == "5:4":
                continue
            if across / float(down) >= native_ratio - 0.01:
                continue
            sizes = self._aspect_sizes(across, down)
            if not sizes:
                continue
            aspects.append({"aspect": aspect, "popular": popular,
                            "width": sizes[0]["width"], "height": sizes[0]["height"]})
        return aspects

    @pyqtSlot(bool, result=QVariant)
    def getStretchAspects(self, include_niche):
        return self._stretch_aspects(include_niche)

    @pyqtSlot(str, result=QVariant)
    def getAspectResolutions(self, aspect):
        """Alternative sizes of one shape. Same stretch, fewer pixels as you go down."""
        for name, across, down, _popular in self.STRETCH_ASPECTS:
            if name == aspect:
                return self._aspect_sizes(across, down)
        return []

    # Within one ratio the stretch is identical, so the only other decision is how much
    # is actually rendered. Three tiers as fractions of the tallest available height,
    # snapped to real sizes, so 1440p gives 1440 / 1200 / 1080 and 1080p gives its own.
    # The UI prints each tier's real size beneath its name, so the names never have to
    # carry the whole explanation and none of them can be mistaken for the native size.
    QUALITY_TIERS = (("Sharp", 1.0), ("Balanced", 5.0 / 6.0), ("Performance", 0.75))

    @pyqtSlot(str, result=QVariant)
    def getQualityOptions(self, aspect):
        sizes = self.getAspectResolutions(aspect)
        if not sizes:
            return []
        tallest = sizes[0]["height"]
        options, used = [], set()
        for label, fraction in self.QUALITY_TIERS:
            target = tallest * fraction
            pick = None
            for size in sorted(sizes, key=lambda s: abs(s["height"] - target)):
                if size["height"] not in used:
                    pick = size
                    break
            if pick is None:
                continue
            used.add(pick["height"])
            options.append({"label": label, "width": pick["width"], "height": pick["height"]})
        return options

    def _resolution_pair(self):
        """defaultres and defaultresheight as whole numbers, or None.

        None when either key is missing, empty, not a number, not positive or not whole.
        A whole float such as "1920.000000" counts. Nothing is borrowed from
        last_display_width/height: those describe the monitor, not the saved choice.
        """
        try:
            width = float(self.current_settings.get("defaultres", ""))
            height = float(self.current_settings.get("defaultresheight", ""))
        except (ValueError, TypeError):
            return None
        if not (width > 0 and height > 0 and width.is_integer() and height.is_integer()):
            return None
        return int(width), int(height)

    @pyqtSlot(result=str)
    def getCurrentQuality(self):
        """Sharp, Balanced or Performance when the size is exactly a tier, else empty.

        An exact stretched shape that is not a tier (1280x960 on a 1440p display) is
        still Stretched; it just has no tier, and the UI says so."""
        aspect = self.getCurrentAspect()
        pair = self._resolution_pair()
        if not aspect or pair is None:
            return ""
        for option in self.getQualityOptions(aspect):
            if (option["width"], option["height"]) == pair:
                return option["label"]
        return ""

    @pyqtSlot(result=str)
    def getCurrentAspect(self):
        """The stretched shape the current resolution is, if this display offers that shape.

        A 16:10 size on a 16:10 display is not a stretch, so it is not one here either."""
        pair = self._resolution_pair()
        if pair is None:
            return ""
        offered = {a["aspect"] for a in self._stretch_aspects(True)}
        for aspect, across, down, _popular in self.STRETCH_ASPECTS:
            if aspect not in offered:
                continue
            for size in self._aspect_sizes(across, down):
                if (size["width"], size["height"]) == pair:
                    return aspect
        return ""

    @pyqtSlot(result=str)
    def getResolutionMode(self):
        """The mode the user picked, falling back to what the values themselves say."""
        if self._mode_override == "custom":
            return "custom"
        if self.isNativeResolution():
            return "native"
        return "stretched" if self.getCurrentAspect() else "custom"

    @pyqtSlot()
    def useCustomResolution(self):
        self._mode_override = "custom"
        self.selectSetting("defaultres")
        self.settingsChanged.emit()

    @pyqtSlot(result=bool)
    def isStretchManaged(self):
        """Stretched mode owns the Extras toggle while it is active and on.

        Only while on: a stretched size can come back with the toggle off (reloading the
        files after a Custom pick, a profile, a reset), and a locked toggle that is off
        could then not be turned on from Extras at all.
        """
        return self.getResolutionMode() == "stretched" and bool(self.extras.get("stretched"))

    @pyqtSlot(result=int)
    def getPixelLoad(self):
        """Rendered pixels as a percentage of the display's own. Factual, not a promise."""
        native_width, native_height = self._native_resolution()
        pair = self._resolution_pair()
        if pair is None or native_width * native_height <= 0:
            return 100
        return int(round(pair[0] * pair[1] * 100.0 / (native_width * native_height)))

    @pyqtSlot(result=QVariant)
    def getResolutionNotices(self):
        """What is still unmet for the current stretched size to actually stretch.

        Only the unsatisfied ones, and never a claim that everything is in order:
        GPU scaling is outside anything this app can inspect. Each carries an action
        the UI can offer, or an empty one when only the driver can do it.
        """
        notices = []
        if not self.getCurrentAspect():
            return notices
        # Windows not listing a size is not proof the game cannot use it: Apex reads the
        # resolution out of videoconfig.txt directly. That stays diagnostic, behind the
        # setup link, rather than warning about a problem nobody has actually hit.
        # The queued Display Mode, which is what Apply will write, so a Fullscreen already
        # on disk and still selected never warns
        if self.getSettingValue("display_mode") != "Fullscreen":
            notices.append({"text": "Fullscreen is recommended for stretched sizes",
                            "action": "display_mode"})
        if not self.extras.get("stretched"):
            notices.append({"text": "Stretched Resolution is off in launch options", "action": "stretched"})
        return notices

    @pyqtSlot(str)
    def fixResolutionNotice(self, action):
        """Do what one notice asks, and nothing when it is already satisfied.

        Each notice has its own fix. One shared Fix that always set Fullscreen left the
        launch toggle notice on screen under a Fullscreen label with nothing to do.
        """
        # Written without selecting those settings, so the Resolution panel stays put
        if action == "display_mode" and self.getSettingValue("display_mode") != "Fullscreen":
            if self._write_choice("display_mode", "Fullscreen"):
                self.settingsChanged.emit()
        elif action == "stretched" and not self.extras.get("stretched"):
            if self._write_extra("stretched", "1"):
                self._save_app_state()
                self.extrasChanged.emit()
                self.settingsChanged.emit()
        self.selectSetting("resolution")

    @pyqtSlot()
    def useNative(self):
        self._mode_override = ""
        native_width, native_height = self._native_resolution()
        self.setResolution(native_width, native_height)

    @pyqtSlot(str)
    def useAspect(self, aspect):
        """Pick a shape, keeping the quality tier if that shape can offer it."""
        tier = self.getCurrentQuality()
        options = self.getQualityOptions(aspect)
        if not options:
            return
        self._mode_override = ""
        pick = next((o for o in options if o["label"] == tier), options[0])
        self.setResolution(pick["width"], pick["height"])
        if not self.extras.get("stretched") and self._write_extra("stretched", "1"):
            self._save_app_state()
            self.extrasChanged.emit()
            self.settingsChanged.emit()

    @pyqtSlot()
    def useStretched(self):
        """Entering Stretched mode picks the popular shape and enables stretching."""
        # Already stretched: picking the mode again keeps the shape and size chosen
        if self.getResolutionMode() == "stretched":
            self.selectSetting("resolution")
            return
        aspects = self._stretch_aspects(True)
        if not aspects:
            return
        preferred = next((a for a in aspects if a["popular"]), aspects[0])
        self.useAspect(preferred["aspect"])

    @pyqtSlot(result=bool)
    def isNativeResolution(self):
        return self._resolution_pair() == tuple(self._native_resolution())

    @pyqtSlot(int, int)
    def setResolution(self, width, height):
        """Set both halves at once, so the preview never sees a half-applied aspect"""
        self.current_settings["defaultres"] = self._clamp_value("defaultres", width)
        self.current_settings["defaultresheight"] = self._clamp_value("defaultresheight", height)
        self._mark_custom_if_needed("defaultres")
        self.selectSetting("resolution")
        self.settingsChanged.emit()

    # ==================== EXTRAS (launch options / reticle / reflex / lock) ====================

    @pyqtSlot(str, result=str)
    def getExtra(self, key):
        v = self.extras.get(key, "")
        if isinstance(v, bool):
            return "1" if v else "0"
        return str(v)

    @pyqtSlot(str, str)
    def setExtra(self, key, value):
        if self._write_extra(key, value):
            self.selectSetting(key)
            self._save_app_state()
            self.extrasChanged.emit()
            self.settingsChanged.emit()

    def _write_extra(self, key, value):
        """Store an extra without selecting it. False if the key or value was not usable.

        Resolution sets the stretch toggle as part of its own change; selecting the toggle
        on the way would swap the details panel away and back, replaying its entrance."""
        if key not in self.extras:
            return False
        cur = self.extras[key]
        if isinstance(cur, bool):
            self.extras[key] = value in ("1", "true", "True")
        elif isinstance(cur, int):
            try:
                # 300 is the engine's own ceiling for +fps_max
                self.extras[key] = max(0, min(300, int(float(value))))
            except ValueError:
                return False
        elif key == "reticle_color":
            self.extras[key] = self._clamp_reticle(value)
        elif key == "hide_hud_key":
            self.extras[key] = str(value).strip()[:12] or "F8"
        else:
            self.extras[key] = str(value)
        return True

    @staticmethod
    def _clamp_reticle(value):
        """Three channels, each 0-255, which is all the engine reads from reticle_color"""
        parts = str(value).split()
        out = []
        for i in range(3):
            try:
                out.append(str(max(0, min(255, int(float(parts[i]))))))
            except (IndexError, ValueError, TypeError):
                out.append("255")
        return " ".join(out)

    @pyqtSlot(result=str)
    def getLaunchOptions(self):
        """Assemble the Steam/EA launch options string from the extras"""
        parts = []
        if self.extras.get("novid"):
            parts.append("-novid")
        if self.extras.get("lobby_uncap"):
            parts.append("+lobby_max_fps 0")
        if self.extras.get("render_thread"):
            parts.append("-no_render_on_input_thread")
        if self.extras.get("fps_cap"):
            parts.append(f"+fps_max {int(self.extras['fps_cap'])}")
        if self.extras.get("stretched"):
            parts += ["+mat_letterbox_aspect_min 1.0", "+mat_letterbox_aspect_threshold 0", "+mat_wide_pillarbox 0"]
        return " ".join(parts)

    @pyqtSlot(result=bool)
    def launchesExternally(self):
        """True when the user says they start Apex from Steam or the EA app.

        While that is the answer, launchGame adds no options of its own, so the same
        option cannot arrive twice from two places.
        """
        return self.extras.get("launch_mode") == "external"

    @pyqtSlot(result=bool)
    def launchOptionsStale(self):
        """True when the toggles changed after the string was last copied.

        Only a text comparison against our own snapshot. Nothing is read back from
        Steam or the EA app, so this cannot know what is actually pasted there.
        """
        if self._copied_options is None:
            return False
        return self._copied_options != self.getLaunchOptions()

    @staticmethod
    def _parse_launch_options(text):
        """Split a launch options string into flags and +commands with their values."""
        tokens = str(text or "").split()
        parsed = {}
        index = 0
        while index < len(tokens):
            token = tokens[index]
            if token.startswith("+"):
                following = tokens[index + 1] if index + 1 < len(tokens) else ""
                if following and not following.startswith(("-", "+")):
                    parsed[token.lower()] = following
                    index += 2
                    continue
                parsed[token.lower()] = ""
            elif token.startswith("-"):
                parsed[token.lower()] = ""
            index += 1
        return parsed

    @pyqtSlot(str, result=QVariant)
    def compareLaunchOptions(self, pasted):
        """Compare what the user pasted against what Extras builds.

        Pure text comparison. Nothing is read from Steam or the EA app, and nothing
        is changed: this only reports what differs.
        """
        if not str(pasted or "").strip():
            return []
        ours = self._parse_launch_options(self.getLaunchOptions())
        theirs = self._parse_launch_options(pasted)
        rows = []
        for option, value in ours.items():
            shown = f"{option} {value}".strip()
            if option not in theirs:
                rows.append({"kind": "missing", "text": f"{shown} is missing from yours"})
            elif theirs[option] != value:
                rows.append({"kind": "conflict",
                             "text": f"{option} is {theirs[option]} in yours, this app sets {value}"})
        for option, value in theirs.items():
            if option not in ours:
                shown = f"{option} {value}".strip()
                rows.append({"kind": "extra", "text": f"{shown} is not from this app"})
        if not rows:
            rows.append({"kind": "ok", "text": "Everything matches what this app builds"})
        return rows

    @pyqtSlot()
    def copyLaunchOptions(self):
        self._copied_options = self.getLaunchOptions()
        self._save_app_state()
        QGuiApplication.clipboard().setText(self._copied_options)
        self.showSuccessNotification.emit("Launch options copied.\nPaste them into Steam or the EA app.")

    def _backup_paths(self):
        out = []
        if self.config_path:
            out.append((self.config_path, self.config_path + ".apexeditor.bak"))
        if self.profile_cfg_path:
            out.append((self.profile_cfg_path, self.profile_cfg_path + ".apexeditor.bak"))
        if self.settings_cfg_path:
            out.append((self.settings_cfg_path, self.settings_cfg_path + ".apexeditor.bak"))
        return out

    def _ensure_backup(self):
        """First-apply safety net: keep an untouched copy of each config file"""
        import shutil
        for src, dst in self._backup_paths():
            if os.path.exists(src) and not os.path.exists(dst):
                try:
                    shutil.copy2(src, dst)
                except Exception as e:
                    print(f"Backup failed for {src}: {e}")

    @pyqtSlot(result=bool)
    def hasBackup(self):
        return any(os.path.exists(dst) for _, dst in self._backup_paths())

    @pyqtSlot()
    def restoreBackup(self):
        import shutil
        restored = 0
        for src, dst in self._backup_paths():
            if os.path.exists(dst):
                try:
                    st = os.stat(src) if os.path.exists(src) else None
                    if st and not (st.st_mode & stat.S_IWRITE):
                        os.chmod(src, st.st_mode | stat.S_IWRITE)
                    shutil.copy2(dst, src)
                    if st and not (st.st_mode & stat.S_IWRITE):
                        os.chmod(src, st.st_mode)
                    restored += 1
                except Exception as e:
                    self.showErrorNotification.emit(f"Couldn't restore the original files.\n{e}")
                    return
        if restored:
            self.loadConfig()
            self.current_preset = self._detect_preset()
            self.currentPresetChanged.emit(self.current_preset)
            self.extrasChanged.emit()
            self.showSuccessNotification.emit("Original config restored.\nYour config files are back to how the editor first found them.")
        else:
            self.showErrorNotification.emit("No backup found yet — one is made the first time you Apply.")

    @pyqtSlot(result=bool)
    def isConfigLocked(self):
        if not self.config_path or not os.path.exists(self.config_path):
            return False
        return not (os.stat(self.config_path).st_mode & stat.S_IWRITE)

    @pyqtSlot(bool)
    def setConfigLocked(self, locked):
        """Read-only flag on videoconfig.txt so the game can't overwrite it"""
        if not self.config_path or not os.path.exists(self.config_path):
            self.showErrorNotification.emit("Connect your Apex folder first.\nUse the folder icon in the top bar.")
            return
        try:
            mode = os.stat(self.config_path).st_mode
            if locked:
                os.chmod(self.config_path, mode & ~stat.S_IWRITE)
            else:
                os.chmod(self.config_path, mode | stat.S_IWRITE)
            self.selectSetting("config_lock")
            self.extrasChanged.emit()
            self.settingsChanged.emit()
        except Exception as e:
            self.showErrorNotification.emit(f"Couldn't change the lock.\n{e}")

    # ==================== FILE LOCATIONS (shown on the Extras tab) ====================

    @pyqtSlot(result=str)
    def getRootFolder(self):
        return (self.apex_root_folder or "").replace("/", "\\")

    @pyqtSlot(result=str)
    def getGameExePath(self):
        return (self.game_exe_path or "").replace("/", "\\")

    @pyqtSlot(result=bool)
    def autoDetectGame(self):
        """Search common Steam / EA app / Origin install locations for r5apex.exe"""
        detected = self._auto_detect_game_path()
        if detected:
            self.game_exe_path = detected
            self._save_app_state()
            self.extrasChanged.emit()
            self.showSuccessNotification.emit(f"Found the game:\n{detected}")
            return True
        self.showErrorNotification.emit("Couldn't find r5apex.exe in the usual places.\nUse Change to locate it.")
        return False

    @pyqtSlot(result=str)
    def getGamePlatform(self):
        p = (self.game_exe_path or "").lower()
        if not p:
            return ""
        if self._is_steam_install(self.game_exe_path):
            return "Steam"
        if "origin" in p:
            return "Origin"
        if "ea games" in p or "electronic arts" in p or "ea app" in p:
            return "EA app"
        return "Custom"

    @pyqtSlot()
    def resetApp(self):
        """Forget everything the editor remembers, like a fresh install (config files are not touched)"""
        try:
            if os.path.exists(self.app_state_file):
                os.remove(self.app_state_file)
        except Exception as e:
            self.showErrorNotification.emit(f"Couldn't reset.\n{e}")
            return
        self.apex_root_folder = None
        self.config_path = None
        self.profile_cfg_path = None
        self.settings_cfg_path = None
        self.game_exe_path = None
        self._config_connected = False
        self.extras = {
            "novid": True, "lobby_uncap": True, "render_thread": False, "stretched": False,
            "fps_cap": 0, "reticle_color": "255 255 255", "reflex": False, "reflex_boost": False,
            "update_check": True,
            # "editor" = this app adds the launch options when it starts Apex.
            # "external" = the user keeps them in Steam or the EA app, so we add nothing.
            "launch_mode": "editor",
            "audio_unfocused": False, "telemetry_off": False,
            "hide_hud": False, "hide_hud_key": "F8",
        }
        self.fov_value = 90
        self.has_applied = False
        self.welcome_dismissed = False
        self._mode_override = ""
        self.screen_choice = ""
        self._set_disk_changed([])
        self._load_default_preset()
        self.current_preset = "Competitive"
        self.configConnectedChanged.emit(False)
        self.currentPresetChanged.emit(self.current_preset)
        self.extrasChanged.emit()
        self.settingsChanged.emit()
        self.switchTab("graphics")
        self.selectSetting("ssao_quality")
        # No toast here: welcome_dismissed was just cleared, so the Welcome panel
        # reappears and says the same thing. Two notices at once read as a glitch.

    # ==================== RUNNING GAME CHECK ====================

    # Apex rewrites videoconfig.txt when it closes, so a write made while it is open can be
    # quietly undone. The EA app is deliberately not watched: tested with it open and the
    # write stuck, so warning about it would be a warning about nothing.
    WATCHED_PROCESSES = ("r5apex.exe", "r5apex_dx12.exe")

    @staticmethod
    def _running_process_names():
        """Names of the processes running right now. Nothing is read from them."""
        if os.name != 'nt':
            return set()
        try:
            import ctypes
            from ctypes import wintypes

            class PROCESSENTRY32(ctypes.Structure):
                _fields_ = [
                    ("dwSize", wintypes.DWORD),
                    ("cntUsage", wintypes.DWORD),
                    ("th32ProcessID", wintypes.DWORD),
                    ("th32DefaultHeapID", ctypes.POINTER(ctypes.c_ulong)),
                    ("th32ModuleID", wintypes.DWORD),
                    ("cntThreads", wintypes.DWORD),
                    ("th32ParentProcessID", wintypes.DWORD),
                    ("pcPriClassBase", ctypes.c_long),
                    ("dwFlags", wintypes.DWORD),
                    ("szExeFile", ctypes.c_char * 260),
                ]

            kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
            kernel32.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
            kernel32.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
            kernel32.Process32First.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESSENTRY32)]
            kernel32.Process32Next.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESSENTRY32)]
            kernel32.CloseHandle.argtypes = [wintypes.HANDLE]

            TH32CS_SNAPPROCESS = 0x00000002
            INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value
            snapshot = kernel32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
            if not snapshot or snapshot == INVALID_HANDLE_VALUE:
                return set()
            names = set()
            try:
                entry = PROCESSENTRY32()
                entry.dwSize = ctypes.sizeof(PROCESSENTRY32)
                more = kernel32.Process32First(snapshot, ctypes.byref(entry))
                while more:
                    names.add(entry.szExeFile.decode("utf-8", "replace").lower())
                    more = kernel32.Process32Next(snapshot, ctypes.byref(entry))
            finally:
                kernel32.CloseHandle(snapshot)
            return names
        except Exception as err:
            print(f"Process check skipped: {err}")
            return set()

    @pyqtSlot(result=bool)
    def isGameRunning(self):
        """True while Apex is open, so Apply can warn before writing"""
        running = self._running_process_names()
        return any(name in running for name in self.WATCHED_PROCESSES)

    # ==================== VERSION / UPDATE CHECK ====================

    @pyqtSlot(result=str)
    def appVersion(self):
        return APP_VERSION

    @staticmethod
    def _version_tuple(v):
        try:
            return tuple(int(x) for x in re.findall(r"\d+", str(v))[:3])
        except Exception:
            return (0,)

    @pyqtSlot()
    def checkForUpdate(self):
        """Fetch UPDATE_URL in the background; emits updateAvailable if it's newer than APP_VERSION.

        Turning the startup check off in Extras stops this before any request is made.
        """
        if not self.extras.get("update_check", True):
            return
        import threading
        def worker():
            try:
                # Link and text are cleaned in parse_update_info before the UI sees them
                info = fetch_update_info()
                if info and info[0] and self._version_tuple(info[0]) > self._version_tuple(APP_VERSION):
                    self.updateAvailable.emit(*info)
            except Exception as e:
                print(f"Update check skipped: {e}")
        threading.Thread(target=worker, daemon=True).start()

    @pyqtSlot(str)
    def openUrl(self, url):
        """Open the update link, only if it is https on the project's own sites."""
        import webbrowser
        link = safe_update_link(url)
        if link:
            webbrowser.open(link)
        elif url:
            print("Update link refused: not an https link to the project's sites")

    # ==================== ONBOARDING ====================

    @pyqtSlot(result=bool)
    def isGameExeSet(self):
        return bool(self.game_exe_path and os.path.exists(self.game_exe_path))

    @pyqtSlot(result=bool)
    def hasAppliedOnce(self):
        return self.has_applied

    @pyqtSlot(result=bool)
    def isWelcomeDismissed(self):
        return self.welcome_dismissed

    @pyqtSlot()
    def dismissWelcome(self):
        self.welcome_dismissed = True
        self._save_app_state()
        self.extrasChanged.emit()

    # ==================== PROFILES (named snapshots) ====================

    @property
    def _profiles_file(self):
        return os.path.join(os.path.expanduser("~"), ".apex_config_editor_profiles.json")

    def _read_profiles(self):
        try:
            if os.path.exists(self._profiles_file):
                with open(self._profiles_file, 'r', encoding='utf-8') as f:
                    return json.load(f)
        except Exception as e:
            print(f"Could not read profiles: {e}")
        return {}

    def _write_profiles(self, profiles):
        try:
            with open(self._profiles_file, 'w', encoding='utf-8') as f:
                json.dump(profiles, f, indent=2)
        except Exception as e:
            self.showErrorNotification.emit(f"Couldn't save profiles.\n{e}")

    @pyqtSlot(result=QVariant)
    def getProfileNames(self):
        return sorted(self._read_profiles().keys(), key=str.lower)

    @pyqtSlot(str)
    def saveProfile(self, name):
        name = name.strip()[:40]
        if not name:
            self.showErrorNotification.emit("Give the profile a name first")
            return
        profiles = self._read_profiles()
        profiles[name] = {
            "settings": dict(self.current_settings),
            "fov": self.fov_value,
            "extras": dict(self.extras),
            "preset": self.current_preset,
        }
        self._write_profiles(profiles)
        self.profilesChanged.emit()
        self.showSuccessNotification.emit(f"Profile saved: {name}")

    @pyqtSlot(str)
    def loadProfile(self, name):
        profiles = self._read_profiles()
        p = profiles.get(name)
        if not p:
            return
        self.current_settings = dict(p.get("settings", {}))
        self.current_settings.setdefault("configversion", "10")
        self.current_settings.setdefault("new_shadow_settings", "1")
        self.fov_value = int(p.get("fov", 90))
        for k, v in p.get("extras", {}).items():
            if k in self.extras:
                self.extras[k] = v
        self.current_preset = self._detect_preset()
        self.currentPresetChanged.emit(self.current_preset)
        self.extrasChanged.emit()
        self.settingsChanged.emit()
        self._save_app_state()
        self.showSuccessNotification.emit(f"Profile loaded: {name}\nPress Apply to write it to the game.")

    @pyqtSlot(str)
    def deleteProfile(self, name):
        profiles = self._read_profiles()
        if name in profiles:
            del profiles[name]
            self._write_profiles(profiles)
            self.profilesChanged.emit()

    # ==================== CONFIG FILE OPERATIONS ====================
    
    @pyqtProperty(bool, notify=configConnectedChanged)
    def isConfigConnected(self):
        return self._config_connected
    
    @pyqtSlot(str, result=str)
    def setRootFolder(self, folder_path):
        """Set the Apex root folder. Returns empty string on success, error message on failure."""
        if not os.path.isdir(folder_path):
            return "Folder does not exist."

        self.apex_root_folder = folder_path
        self._resolve_paths_from_root()

        errors = []
        if not self.config_path:
            errors.append("videoconfig.txt not found in local/ subfolder")
        if not self.profile_cfg_path:
            errors.append("profile.cfg not found in profile/ or local/ subfolder")

        if errors:
            self.apex_root_folder = None
            self.config_path = None
            self.profile_cfg_path = None
            self.settings_cfg_path = None
            return "\n".join(errors)

        self._config_connected = True
        self.configConnectedChanged.emit(True)
        self.loadConfig()
        self._parse_profile_cfg()
        self.current_preset = self._detect_preset()
        self.currentPresetChanged.emit(self.current_preset)
        self._save_app_state()
        return ""
    
    @staticmethod
    def _same_value(a, b):
        """Equal as text or as numbers, since the game rewrites "2" as "2.000000"."""
        if a == b:
            return True
        try:
            return float(a) == float(b)
        except (ValueError, TypeError):
            return False

    def _detect_preset(self):
        """Return the preset name whose values match current_settings, else 'Custom'."""
        for name, preset in PRESETS.items():
            if all(self._same_value(self.current_settings.get(k, ""), v)
                   for k, v in preset.items() if k not in self.NON_PRESET_KEYS):
                return name
        return "Custom"

    # ==================== UNSAVED CHANGES ====================

    # Apply copies these from the file on disk as it writes, so a difference in memory
    # is never something the user queued
    UNSAVED_IGNORED_KEYS = {"last_display_width", "last_display_height"}

    def _profile_state(self):
        """Everything Apply writes to profile.cfg, in a form that can be compared."""
        state = {
            "cl_fovScale": f"{self._fov_to_scale(self.fov_value):.3f}",
            "reticle_color": self.extras.get("reticle_color", "255 255 255"),
        }
        for key in self.PROFILE_TOGGLES:
            state[key] = "on" if self.extras.get(key) else "off"
        return state

    def _settings_state(self):
        """Everything Apply writes to settings.cfg, in a form that can be compared."""
        return {
            "gfx_nvnUseLowLatency": "1" if self.extras.get("reflex") else "0",
            "gfx_nvnUseLowLatencyBoost": "1" if self.extras.get("reflex_boost") else "0",
            # The key only reaches the file while the bind is on
            "hide_hud": (self.extras.get("hide_hud_key") or "F8").upper() if self.extras.get("hide_hud") else "off",
        }

    def _mark_saved(self, video=True, profile=True, settings=True):
        """Take what is in memory as what the files now hold."""
        if video:
            self._saved_video = dict(self.current_settings)
        if profile:
            self._saved_profile = self._profile_state()
        if settings:
            self._saved_settings = self._settings_state()
        self._remember_disk()
        self._refresh_unsaved()

    def _collect_unsaved(self):
        """One line per value Apply would change, as 'key: on disk -> queued'."""
        if not self._config_connected or self._saved_video is None:
            return []
        changes = []
        saved, current = self._saved_video, self.current_settings
        for key in sorted((set(saved) | set(current)) - self.UNSAVED_IGNORED_KEYS):
            before, after = saved.get(key), current.get(key)
            if before is None or after is None or not self._same_value(before, after):
                changes.append(f"{key}: {'(not set)' if before is None else before} → "
                               f"{'(removed)' if after is None else after}")
        if self.profile_cfg_path and self._saved_profile is not None:
            for key, after in self._profile_state().items():
                before = self._saved_profile.get(key)
                if not self._same_value(before, after):
                    changes.append(f"{key}: {before} → {after}")
        if (self.settings_cfg_path or self.profile_cfg_path) and self._saved_settings is not None:
            for key, after in self._settings_state().items():
                before = self._saved_settings.get(key)
                if not self._same_value(before, after):
                    changes.append(f"{key}: {before} → {after}")
        return changes

    def _refresh_unsaved(self):
        changes = self._collect_unsaved()
        items = self._collect_review_items()
        if changes != self._unsaved_changes or items != self._unsaved_items:
            self._unsaved_changes = changes
            self._unsaved_items = items
            self.unsavedChangesChanged.emit()

    @pyqtProperty(bool, notify=unsavedChangesChanged)
    def hasUnsavedChanges(self):
        return bool(self._unsaved_changes)

    @pyqtProperty(int, notify=unsavedChangesChanged)
    def unsavedChangeCount(self):
        """Settings a person changed, so Shadow Quality counts once, not as three keys."""
        return len(self._unsaved_items)

    @pyqtProperty('QVariantList', notify=unsavedChangesChanged)
    def unsavedChanges(self):
        return list(self._unsaved_changes)

    @pyqtProperty('QVariantList', notify=unsavedChangesChanged)
    def unsavedChangeItems(self):
        return [dict(item) for item in self._unsaved_items]

    # ---------- Review: readable names and per-change undo ----------

    # Keys one control writes together, shown in Review as that control
    REVIEW_GROUPS = {
        "shadow_depth_dimen_min": "shadow_quality", "shadow_depth_upres_factor_max": "shadow_quality",
        "shadow_maxdynamic": "shadow_quality",
        "fullscreen": "display_mode", "nowindowborder": "display_mode",
        "defaultres": "resolution", "defaultresheight": "resolution",
        "dvs_gpuframetime_min": "dvs_target_fps", "dvs_gpuframetime_max": "dvs_target_fps",
    }
    PROFILE_REVIEW_NAMES = {"cl_fovScale": "Field of View", "reticle_color": "Reticle Color",
                            "audio_unfocused": "Audio When Tabbed Out", "telemetry_off": "Telemetry Opt-Out"}
    SETTINGS_REVIEW_NAMES = {"gfx_nvnUseLowLatency": "NVIDIA Reflex",
                             "gfx_nvnUseLowLatencyBoost": "Reflex Boost", "hide_hud": "Hide HUD Hotkey"}

    def _db_setting(self, db_key):
        for tab_settings in SETTINGS_DATABASE.values():
            if db_key in tab_settings:
                return tab_settings[db_key]
        return None

    def _db_key_for(self, config_key):
        """The settings database entry that writes a raw videoconfig key, if there is one."""
        if self._db_by_config_key is None:
            found = {}
            for tab_settings in SETTINGS_DATABASE.values():
                for db_key, setting in tab_settings.items():
                    ck = setting.get("config_key", db_key)
                    if setting.get("type") != "extra" and ck and ck != "Custom" and ck not in found:
                        found[ck] = db_key
            self._db_by_config_key = found
        return self._db_by_config_key.get(config_key)

    def _review_group(self, key):
        return self.REVIEW_GROUPS.get(key) or self._db_key_for(key) or key

    def _review_label(self, group, values):
        """A readable value for one control, from the raw values it writes."""
        if all(v is None for v in values.values()):
            return "Not set"
        if group == "resolution":
            width, height = values.get("defaultres"), values.get("defaultresheight")
            return f"{width} x {height}" if width and height else "Not set"
        if group == "dvs_target_fps":
            return self.targetFpsFor(values.get("dvs_gpuframetime_min"),
                                     values.get("dvs_gpuframetime_max"))["label"]
        setting = self._db_setting(group)
        choices = setting.get("values") if setting else None
        if isinstance(choices, dict):
            for label, value in choices.items():
                if isinstance(value, dict):
                    if all(self._same_value(values.get(k), str(v)) for k, v in value.items()):
                        return label
                elif len(values) == 1 and self._same_value(next(iter(values.values())), value):
                    return label
        return ", ".join(str(v) for v in values.values() if v is not None)

    def _collect_review_items(self):
        """What Apply would change, one entry per setting, in the order the files are written."""
        if not self._config_connected or self._saved_video is None:
            return []
        items = []
        saved, current = self._saved_video, self.current_settings
        groups = {}
        for key in sorted((set(saved) | set(current)) - self.UNSAVED_IGNORED_KEYS):
            before, after = saved.get(key), current.get(key)
            if before is None or after is None or not self._same_value(before, after):
                groups.setdefault(self._review_group(key), []).append(key)
        for group, keys in groups.items():
            members = [k for k, g in self.REVIEW_GROUPS.items() if g == group] or keys
            setting = self._db_setting(group)
            name = "Resolution" if group == "resolution" else (setting.get("name") if setting else group)
            items.append({
                "id": "video:" + group, "file": "videoconfig.txt", "name": name,
                "detail": ", ".join(keys),
                "before": self._review_label(group, {k: saved.get(k) for k in members}),
                "after": self._review_label(group, {k: current.get(k) for k in members}),
            })
        if self.profile_cfg_path and self._saved_profile is not None:
            for key, after in self._profile_state().items():
                before = self._saved_profile.get(key)
                if self._same_value(before, after):
                    continue
                if key == "cl_fovScale":
                    try:
                        labels = (str(self._scale_to_fov(float(before))), str(self.fov_value))
                    except (TypeError, ValueError):
                        labels = (str(before), str(self.fov_value))
                    detail = "cl_fovScale"
                elif key in self.PROFILE_TOGGLES:
                    labels = ("On" if before == "on" else "Off", "On" if after == "on" else "Off")
                    detail = self.PROFILE_TOGGLES[key][0][0]
                else:
                    labels, detail = (str(before), str(after)), key
                items.append({"id": "profile:" + key, "file": "profile.cfg",
                              "name": self.PROFILE_REVIEW_NAMES.get(key, key), "detail": detail,
                              "before": labels[0], "after": labels[1]})
        if (self.settings_cfg_path or self.profile_cfg_path) and self._saved_settings is not None:
            for key, after in self._settings_state().items():
                before = self._saved_settings.get(key)
                if self._same_value(before, after):
                    continue
                if key == "hide_hud":
                    labels = ("Off" if before == "off" else f"On, {before}", "Off" if after == "off" else f"On, {after}")
                    detail = "bind_US_standard"
                else:
                    labels = ("On" if before == "1" else "Off", "On" if after == "1" else "Off")
                    detail = key
                items.append({"id": "settings:" + key,
                              "file": "settings.cfg" if self.settings_cfg_path else "profile.cfg",
                              "name": self.SETTINGS_REVIEW_NAMES.get(key, key), "detail": detail,
                              "before": labels[0], "after": labels[1]})
        return items

    @pyqtSlot(str)
    def revertUnsavedChange(self, change_id):
        """Put one queued change back to what the file holds, leaving the rest queued."""
        kind, _, name = change_id.partition(":")
        if kind == "video" and self._saved_video is not None:
            keys = [k for k in set(self._saved_video) | set(self.current_settings)
                    if self._review_group(k) == name]
            for key in keys:
                if key in self._saved_video:
                    self.current_settings[key] = self._saved_video[key]
                else:
                    self.current_settings.pop(key, None)
            if name == "resolution":
                self._mode_override = ""
            self.current_preset = self._detect_preset()
            self.currentPresetChanged.emit(self.current_preset)
        elif kind == "profile" and self._saved_profile is not None:
            before = self._saved_profile.get(name)
            if name == "cl_fovScale":
                try:
                    self.fov_value = self._scale_to_fov(float(before))
                except (TypeError, ValueError):
                    pass
            elif name == "reticle_color":
                self.extras["reticle_color"] = before
            elif name in self.PROFILE_TOGGLES:
                self.extras[name] = before == "on"
        elif kind == "settings" and self._saved_settings is not None:
            before = self._saved_settings.get(name)
            if name == "gfx_nvnUseLowLatency":
                self.extras["reflex"] = before == "1"
            elif name == "gfx_nvnUseLowLatencyBoost":
                self.extras["reflex_boost"] = before == "1"
            elif name == "hide_hud":
                self.extras["hide_hud"] = before != "off"
                if before != "off":
                    self.extras["hide_hud_key"] = before
        else:
            return
        self.extrasChanged.emit()
        self.settingsChanged.emit()

    @pyqtSlot()
    def discardChanges(self):
        """Throw away everything queued and show what the config files hold right now."""
        if not self.config_path or not os.path.exists(self.config_path):
            return
        self._saved_dependent_values = {}
        self.loadConfig()
        self.current_preset = self._detect_preset()
        self.currentPresetChanged.emit(self.current_preset)
        self.extrasChanged.emit()
        self.showSuccessNotification.emit("Changes discarded.\nSettings reloaded from your config files.")

    # ==================== CHANGES MADE OUTSIDE THE EDITOR ====================

    # Apex rewrites videoconfig.txt when it closes, so the files can change under an open
    # editor. Size and modified time are checked on a timer, then confirmed by content.
    DISK_CHECK_INTERVAL_MS = 1500

    def _disk_paths(self):
        return [p for p in (self.config_path, self.profile_cfg_path, self.settings_cfg_path) if p]

    @staticmethod
    def _disk_signature(path):
        try:
            st = os.stat(path)
            return (st.st_mtime_ns, st.st_size)
        except OSError:
            return None

    @staticmethod
    def _read_bytes(path):
        try:
            with open(path, 'rb') as f:
                return f.read()
        except OSError:
            return None

    def _remember_disk(self):
        """Record the files as the editor last read or wrote them."""
        paths = self._disk_paths()
        self._disk_signatures = {p: self._disk_signature(p) for p in paths}
        self._disk_contents = {p: self._read_bytes(p) for p in paths}
        self._set_disk_changed([])

    def _set_disk_changed(self, names):
        if names != self._disk_changed_files:
            self._disk_changed_files = names
            self.diskChangedChanged.emit()

    def _check_disk(self):
        if not self._config_connected:
            return
        changed = []
        for path, before in self._disk_signatures.items():
            now = self._disk_signature(path)
            if now == before:
                continue
            self._disk_signatures[path] = now
            if self._read_bytes(path) != self._disk_contents.get(path):
                changed.append(os.path.basename(path))
        if not changed:
            return
        if not self._unsaved_changes:
            # Nothing queued to lose, so show what the files hold now
            self.loadConfig()
            self.current_preset = self._detect_preset()
            self.currentPresetChanged.emit(self.current_preset)
            self.extrasChanged.emit()
            self.showSuccessNotification.emit(
                f"{' and '.join(changed)} changed on disk.\nReloaded, you had no unsaved changes.")
            return
        # Edits are queued, so the user decides: see keepPendingEdits and discardChanges
        self._set_disk_changed(sorted(set(self._disk_changed_files) | set(changed)))

    @pyqtProperty(bool, notify=diskChangedChanged)
    def hasDiskChange(self):
        return bool(self._disk_changed_files)

    @pyqtProperty('QVariantList', notify=diskChangedChanged)
    def diskChangedFiles(self):
        return list(self._disk_changed_files)

    @pyqtSlot()
    def keepPendingEdits(self):
        """Keep what is queued, and count it against the files as they are now."""
        content = self._read_bytes(self.config_path) if self.config_path else None
        if content is not None:
            saved = self._parse_config(content.decode('utf-8', errors='replace'))
            saved.setdefault("configversion", "10")
            saved.setdefault("new_shadow_settings", "1")
            self._saved_video = saved
        # Reading profile.cfg overwrites the live extras and FOV, so put them back after
        extras, fov = dict(self.extras), self.fov_value
        self._parse_profile_cfg()
        self._saved_profile = self._profile_state()
        self._saved_settings = self._settings_state()
        self.extras, self.fov_value = extras, fov
        self._remember_disk()
        self._refresh_unsaved()

    def loadConfig(self):
        """Load settings from the connected config file"""
        if not self.config_path or not os.path.exists(self.config_path):
            return
        
        was_already_loading = self._loading_config
        self._loading_config = True
        
        try:
            with open(self.config_path, 'r') as f:
                config_text = f.read()
            
            settings = self._parse_config(config_text)
            # Ensure required keys are always present (game resets config without these)
            settings.setdefault("configversion", "10")
            settings.setdefault("new_shadow_settings", "1")
            self.current_settings = settings
            # The resolution mode follows the file again, not a Custom pick from before
            self._mode_override = ""
            self._parse_profile_cfg()
            self._mark_saved()
            self.settingsChanged.emit()
        except Exception as e:
            print(f"✗ Error loading config: {e}")
        finally:
            if not was_already_loading:
                self._loading_config = False
    
    # ==================== SHARE ====================

    SHARE_PREFIX = "CE1:"
    # A share code carries the graphics settings someone would copy from someone else.
    # Resolution, display mode, volume, gamma and bookkeeping keys stay with this PC.
    SHARE_EXCLUDED_KEYS = {"defaultres", "defaultresheight", "last_display_width", "last_display_height",
                           "fullscreen", "nowindowborder", "sound_volume", "gamma",
                           "configversion", "new_shadow_settings"}
    SHARE_MAX_CODE = 8000
    SHARE_MAX_JSON = 64000

    def _share_keys(self):
        keys = set()
        for preset in PRESETS.values():
            keys.update(preset)
        return sorted(keys - self.SHARE_EXCLUDED_KEYS)

    def _share_value(self, key, value):
        """The value to store for an imported key, or None if the key cannot take it.

        Accepted: a value some control in the editor writes for that key, or a number inside
        the key's known range. A number written differently ("2.000000") is stored the way the
        editor writes it.
        """
        value = str(value).strip()
        if not value or len(value) > 16:
            return None
        allowed = set()
        for tab_settings in SETTINGS_DATABASE.values():
            for db_key, setting in tab_settings.items():
                choices = setting.get("values")
                if not isinstance(choices, dict):
                    continue
                for choice in choices.values():
                    if isinstance(choice, dict):
                        if key in choice:
                            allowed.add(str(choice[key]))
                    elif setting.get("config_key", db_key) == key:
                        allowed.add(str(choice))
        for preset in PRESETS.values():
            if key in preset:
                allowed.add(str(preset[key]))
        if value in allowed:
            return value
        try:
            number = float(value)
        except ValueError:
            return None
        for option in allowed:
            try:
                if float(option) == number:
                    return option
            except ValueError:
                continue
        bounds = self.TYPED_RANGES.get(key) or SLIDER_RANGES.get(key)
        if bounds and bounds[0] <= number <= bounds[1]:
            return value
        return None

    @pyqtSlot(result=str)
    def getShareCode(self):
        payload = {
            "v": 1,
            "settings": {k: self.current_settings[k] for k in self._share_keys() if k in self.current_settings},
            "fov": self.fov_value,
            "reticle": self.extras.get("reticle_color", "255 255 255"),
        }
        raw = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
        return self.SHARE_PREFIX + base64.urlsafe_b64encode(zlib.compress(raw, 9)).decode("ascii").rstrip("=")

    @pyqtSlot()
    def copyShareCode(self):
        QGuiApplication.clipboard().setText(self.getShareCode())
        self.showSuccessNotification.emit("Settings code copied.\nAnyone with Config Editor can paste it with Share > Paste code.")

    @pyqtSlot(str, result=bool)
    def saveShareFile(self, file_path):
        try:
            lines = [
                "# Config Editor settings",
                f"# Saved by Config Editor {APP_VERSION}. Open it with Share > Open file,",
                "# or copy the CE1: line and use Share > Paste code.",
                "# Resolution, display mode, volume and gamma are not included.",
                "",
                self.getShareCode(),
                "",
            ]
            with open(file_path, "w", encoding="utf-8", newline="\n") as f:
                f.write("\n".join(lines))
            self.showSuccessNotification.emit("Settings saved.\n" + os.path.basename(file_path))
            return True
        except Exception as e:
            self.showErrorNotification.emit(f"Could not save the file.\n{e}")
            return False

    def _decode_share_code(self, text):
        """The payload inside a share code. Raises ValueError with a reason a person can act on."""
        match = re.search(r"CE1:([A-Za-z0-9_-]+)", text or "")
        if not match:
            raise ValueError("That isn't a Config Editor settings code. It should start with CE1:")
        blob = match.group(1)
        if len(blob) > self.SHARE_MAX_CODE:
            raise ValueError("That settings code is far longer than a real one.")
        try:
            data = base64.urlsafe_b64decode(blob + "=" * (-len(blob) % 4))
            inflater = zlib.decompressobj()
            raw = inflater.decompress(data, self.SHARE_MAX_JSON)
            if inflater.unconsumed_tail:
                raise ValueError("too large")
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            raise ValueError("That settings code is damaged. Copy the whole CE1: line again and paste it.")
        if not isinstance(payload, dict) or payload.get("v") != 1 or not isinstance(payload.get("settings"), dict):
            raise ValueError("That settings code is from a version this editor doesn't understand.")
        return payload

    def _import_share_values(self, settings, fov=None, reticle=None):
        """Queue imported values as unsaved changes. Nothing is written to disk here."""
        accepted, skipped = 0, 0
        share_keys = set(self._share_keys())
        for key, value in settings.items():
            stored = self._share_value(key, value) if key in share_keys else None
            if stored is None:
                skipped += 1
                continue
            self.current_settings[key] = stored
            accepted += 1
        if fov is not None:
            if isinstance(fov, (int, float)) and 70 <= fov <= 120:
                self.fov_value = int(round(fov))
                accepted += 1
            else:
                skipped += 1
        if reticle is not None:
            if isinstance(reticle, str) and len(reticle) <= 16:
                self.extras["reticle_color"] = self._clamp_reticle(reticle)
                accepted += 1
            else:
                skipped += 1
        if not accepted:
            return {"ok": False, "count": 0, "skipped": skipped, "changes": self.unsavedChangeCount,
                    "error": "Nothing in it is a setting Config Editor can import."}
        self.current_preset = self._detect_preset()
        self.currentPresetChanged.emit(self.current_preset)
        self.extrasChanged.emit()
        self.settingsChanged.emit()
        return {"ok": True, "count": accepted, "skipped": skipped, "changes": self.unsavedChangeCount, "error": ""}

    @pyqtSlot(str, result=QVariant)
    def importShareCode(self, text):
        try:
            payload = self._decode_share_code(text)
        except ValueError as e:
            return {"ok": False, "count": 0, "skipped": 0, "changes": self.unsavedChangeCount, "error": str(e)}
        return self._import_share_values(payload["settings"], payload.get("fov"), payload.get("reticle"))

    @pyqtSlot(str, result=QVariant)
    def importSettingsFile(self, file_path):
        """A file saved by Share, or an Export from an older version (a VideoConfig block)."""
        try:
            if os.path.getsize(file_path) > 256000:
                return {"ok": False, "count": 0, "skipped": 0, "changes": self.unsavedChangeCount,
                        "error": "That file is too large to be a settings file."}
            with open(file_path, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError as e:
            return {"ok": False, "count": 0, "skipped": 0, "changes": self.unsavedChangeCount,
                    "error": f"Could not read that file.\n{e}"}
        if "CE1:" in text:
            return self.importShareCode(text)
        settings = self._parse_config(text)
        if not settings:
            return {"ok": False, "count": 0, "skipped": 0, "changes": self.unsavedChangeCount,
                    "error": "That file has no Config Editor settings and no VideoConfig lines."}
        return self._import_share_values(settings)

    @pyqtSlot(result=bool)
    def applyConfig(self):
        """Apply current settings to game config file. True once videoconfig.txt is written."""
        if not self.config_path or not self.current_settings:
            return False
        
        try:
            if os.path.exists(self.config_path):
                with open(self.config_path, 'r') as f:
                    existing = self._parse_config(f.read())
                for key in ['last_display_width', 'last_display_height']:
                    if key in existing:
                        self.current_settings[key] = existing[key]
            
            self._ensure_backup()
            config_text = self._generate_config_text()
            st = os.stat(self.config_path) if os.path.exists(self.config_path) else None
            was_locked = bool(st) and not (st.st_mode & stat.S_IWRITE)
            if was_locked:
                os.chmod(self.config_path, st.st_mode | stat.S_IWRITE)
            with open(self.config_path, 'w') as f:
                f.write(config_text)
            if was_locked:
                os.chmod(self.config_path, st.st_mode)

            # Write FOV + extras to profile.cfg
            profile_written = True
            if self.profile_cfg_path:
                profile_written = self._write_profile_cvars()
            settings_written = self._write_settings_cfg()
            # A file that failed to write keeps its edits showing as unsaved
            self._mark_saved(profile=profile_written, settings=settings_written)

            self.has_applied = True
            self._save_app_state()
            self.extrasChanged.emit()
            return True

        except Exception as e:
            print(f"✗ Error applying config: {e}")
            return False
    
    @pyqtSlot(result=str)
    def getDefaultConfigFolder(self):
        """Get the default Apex root folder path for the folder dialog"""
        if os.name == 'nt':
            apex_path = os.path.join(
                os.path.expanduser("~"),
                "Saved Games", "Respawn"
            )
            if os.path.isdir(apex_path):
                return apex_path.replace("\\", "/")
        return os.path.expanduser("~").replace("\\", "/")

    @pyqtSlot(result=str)
    def getDefaultGameFolder(self):
        """Get the default Apex game install folder for the exe dialog"""
        if os.name == 'nt':
            candidates = [
                r"C:\Program Files (x86)\Steam\steamapps\common\Apex Legends",
                r"C:\Program Files\Steam\steamapps\common\Apex Legends",
                r"D:\SteamLibrary\steamapps\common\Apex Legends",
                r"E:\SteamLibrary\steamapps\common\Apex Legends",
                r"C:\Program Files (x86)\Origin Games\Apex",
                r"C:\Program Files (x86)\EA Games\Apex Legends",
            ]
            for path in candidates:
                if os.path.isdir(path):
                    return path.replace("\\", "/")
            # Fallback to Program Files
            pf = r"C:\Program Files (x86)"
            if os.path.isdir(pf):
                return pf.replace("\\", "/")
        return os.path.expanduser("~").replace("\\", "/")
    
    @pyqtSlot()
    def openDiscordLink(self):
        """Open Discord invite link"""
        import webbrowser
        webbrowser.open("https://discord.gg/KSdJpRMt93")
    
    def _parse_config(self, content):
        """Parse VideoConfig content"""
        settings = {}
        for line in content.strip().split('\n'):
            line = line.strip()
            if line.startswith('"setting.'):
                parts = line.split('"')
                if len(parts) >= 4:
                    key = parts[1].replace('setting.', '')
                    value = parts[3]
                    settings[key] = value
        return settings
    
    def _generate_config_text(self):
        """Generate VideoConfig text"""
        lines = ['"VideoConfig"', '{']
        
        key_order = [
            "cl_gib_allow", "cl_particle_fallback_base", "cl_particle_fallback_multiplier",
            "cl_ragdoll_maxcount", "cl_ragdoll_self_collision", "mat_forceaniso", "mat_mip_linear",
            "stream_memory", "mat_picmip", "particle_cpu_level", "r_createmodeldecals", "r_decals",
            "r_lod_switch_scale", "shadow_enable", "shadow_depth_dimen_min", "shadow_depth_upres_factor_max",
            "shadow_maxdynamic", "dvs_enable", "dvs_gpuframetime_min", "dvs_gpuframetime_max",
            "sound_volume", "last_display_width", "last_display_height", "nowindowborder", "fullscreen",
            "defaultres", "defaultresheight", "volumetric_lighting", "volumetric_fog", "mat_vsync_mode",
            "mat_backbuffer_count", "mat_antialias_mode", "csm_enabled", "csm_coverage", "csm_cascade_res",
            "fadeDistScale", "new_shadow_settings", "dynamic_streaming_budget", "gamma", "configversion",
            "map_detail_level", "ssao_quality"
        ]
        
        for key in key_order:
            if key in self.current_settings:
                lines.append(f'\t"setting.{key}"\t\t"{self.current_settings[key]}"')
        
        for key, value in self.current_settings.items():
            if key not in key_order:
                lines.append(f'\t"setting.{key}"\t\t"{value}"')
        
        lines.append('}')
        return '\n'.join(lines)
    
    # ==================== GAME LAUNCH ====================
    
    def _auto_detect_game_path(self):
        """Try to auto-detect r5apex.exe from common install locations"""
        common_paths = [
            r"C:\Program Files (x86)\Steam\steamapps\common\Apex Legends\r5apex.exe",
            r"D:\SteamLibrary\steamapps\common\Apex Legends\r5apex.exe",
            r"E:\SteamLibrary\steamapps\common\Apex Legends\r5apex.exe",
            r"C:\Program Files\EA Games\Apex Legends\r5apex.exe",
            r"C:\Program Files (x86)\EA Games\Apex Legends\r5apex.exe",
            r"C:\Program Files (x86)\Origin Games\Apex\r5apex.exe",
            r"C:\Program Files\Epic Games\ApexLegends\r5apex.exe",
        ]
        # Every drive letter: Steam library folders and EA app default locations
        for drive in "CDEFGH":
            common_paths += [
                rf"{drive}:\SteamLibrary\steamapps\common\Apex Legends\r5apex.exe",
                rf"{drive}:\Steam\steamapps\common\Apex Legends\r5apex.exe",
                rf"{drive}:\Games\Apex Legends\r5apex.exe",
                rf"{drive}:\EA Games\Apex Legends\r5apex.exe",
                rf"{drive}:\Program Files\EA Games\Apex Legends\r5apex.exe",
            ]
        # EA app / Origin register the install dir in the registry
        if os.name == 'nt':
            try:
                import winreg
                for hive, key in ((winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Respawn\Apex"),
                                  (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Respawn\Apex")):
                    try:
                        with winreg.OpenKey(hive, key) as k:
                            inst, _ = winreg.QueryValueEx(k, "Install Dir")
                            common_paths.insert(0, os.path.join(inst, "r5apex.exe"))
                    except OSError:
                        pass
            except Exception:
                pass
        for drive in "CDEFGH":
            common_paths += [
                rf"{drive}:\Program Files\EA Games\Apex\r5apex.exe",
                rf"{drive}:\Program Files (x86)\EA Games\Apex\r5apex.exe",
                rf"{drive}:\EA Games\Apex\r5apex.exe",
                rf"{drive}:\Games\Apex\r5apex.exe",
            ]
        # Steam library list (libraryfolders.vdf) — catches libraries on unusual paths
        try:
            vdf = r"C:\Program Files (x86)\Steam\steamapps\libraryfolders.vdf"
            if os.path.exists(vdf):
                with open(vdf, 'r', encoding='utf-8', errors='replace') as f:
                    for m in re.finditer(r'"path"\s+"([^"]+)"', f.read()):
                        lib = m.group(1).replace("\\\\", "\\")
                        common_paths.append(os.path.join(lib, "steamapps", "common", "Apex Legends", "r5apex.exe"))
        except Exception:
            pass

        seen = set()
        for path in common_paths:
            if path in seen:
                continue
            seen.add(path)
            if os.path.exists(path):
                return path
            alt = path.replace("r5apex.exe", "r5apex_dx12.exe")
            if os.path.exists(alt):
                return alt
        return None
    
    def _steam_exe(self):
        """steam.exe, from where Steam registers itself, then its default folders (Windows only)"""
        if os.name != 'nt':
            return None
        candidates = []
        try:
            import winreg
            for hive, key, value, is_dir in (
                    (winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam", "SteamExe", False),
                    (winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam", "SteamPath", True),
                    (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath", True),
                    (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Valve\Steam", "InstallPath", True)):
                try:
                    with winreg.OpenKey(hive, key) as k:
                        found, _ = winreg.QueryValueEx(k, value)
                    found = str(found).replace("/", "\\")
                    candidates.append(os.path.join(found, "steam.exe") if is_dir else found)
                except OSError:
                    pass
        except Exception:
            pass
        candidates += [r"C:\Program Files (x86)\Steam\steam.exe", r"C:\Program Files\Steam\steam.exe"]
        for c in candidates:
            if c and os.path.exists(c):
                return c
        return None

    STEAM_APP_ID = "1172470"

    @classmethod
    def _is_steam_install(cls, exe_path):
        """True when the game sits in a Steam library.

        Steam keeps every library's games under a folder named steamapps. The path is also
        checked after resolving links, so a junction or shortcut folder pointing into a
        Steam library still counts. Erring toward Steam is the safe side: a Steam copy is
        never started directly, which would run Apex outside Steam."""
        if not exe_path:
            return False
        for path in (exe_path, os.path.realpath(exe_path)):
            if "steamapps" in os.path.normpath(path).lower():
                return True
        return False

    @pyqtSlot(str)
    def setGameExePath(self, path):
        """Set game exe path from file dialog"""
        if os.path.exists(path) and path.lower().endswith('.exe'):
            self.game_exe_path = path
            self._save_app_state()
            self.showSuccessNotification.emit(f"Game path saved: {os.path.basename(path)}")
        else:
            self.showErrorNotification.emit("That file can't be used to launch the game.\nPick r5apex.exe in your Apex install folder.")
    
    @pyqtSlot(str)
    def launchGame(self, launch_args=""):
        """Launch Apex Legends"""
        # Steam / EA launch options mean Apex is started from Steam or the EA app, where
        # those options live. Starting it from here would quietly do something else.
        if self.launchesExternally():
            self.showInfoNotification.emit("Start Apex from Steam or the EA app.\nYou chose Steam / EA launch options in Extras.")
            return
        if not self.game_exe_path or not os.path.exists(self.game_exe_path):
            detected_path = self._auto_detect_game_path()
            if detected_path:
                self.game_exe_path = detected_path
                self._save_app_state()
            else:
                self.showErrorNotification.emit("Locate the game first.\nPick r5apex.exe in Extras, or right-click Launch.")
                self.requestGamePath()
                return
        
        try:
            args = []
            if launch_args:
                args.extend(launch_args.split())
            # Verified 2026-09-16: the EA app injects its own saved arguments into this
            # launch even though we start r5apex.exe directly, and Apex takes the first
            # occurrence of a repeated cvar. Adding ours on top of a store's copy is what
            # produces two values for one option, so in external mode we add nothing.
            if not self.launchesExternally():
                args.extend(self.getLaunchOptions().split())
            if self._is_steam_install(self.game_exe_path):
                steam = self._steam_exe()
                if not steam:
                    # Never fall back to starting a Steam copy's exe directly: that would
                    # run Apex outside Steam. Fail closed and say what to do instead.
                    self.showErrorNotification.emit("Steam wasn't found.\nStart Apex from Steam, or reinstall Steam.")
                    return
                # Steam install: let Steam start it (handles EAC) and pass the options through
                cmd = [steam, "-applaunch", self.STEAM_APP_ID] + args
            else:
                # EA app / Origin: r5apex.exe brings the EA app up itself
                cmd = [self.game_exe_path] + args
            
            if os.name == 'nt':
                subprocess.Popen(cmd,
                               creationflags=subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP,
                               close_fds=True)
            else:
                subprocess.Popen(cmd, start_new_session=True)
            
            self.showSuccessNotification.emit("Launching Apex.")
            self.gameLaunched.emit()
        except Exception as e:
            self.showErrorNotification.emit(f"Couldn't launch Apex.\n{e}")
    
    @pyqtSlot()
    def requestGamePath(self):
        """Request QML to open file dialog for game exe"""
        self.gamePathRequested.emit()


def main():
    """Main entry point"""
    # Mirror Qt/QML warnings to a log file in local app data (helps debugging frozen builds)
    from PyQt6.QtCore import qInstallMessageHandler
    log_path = log_file_path()
    try:
        os.makedirs(os.path.dirname(log_path), exist_ok=True)
        _log = open(log_path, "w", encoding="utf-8")
    except Exception:
        _log = None
    def _msg_handler(mode, context, message):
        line = f"[{mode.name if hasattr(mode, 'name') else mode}] {message}"
        print(line)
        if _log:
            _log.write(line + "\n"); _log.flush()
    qInstallMessageHandler(_msg_handler)

    app = QGuiApplication(sys.argv)
    # Window / taskbar icon (the .ico is bundled next to the frozen app)
    from PyQt6.QtGui import QIcon
    icon_path = os.path.join(BASE_DIR, "app_icon.ico")
    if os.path.exists(icon_path):
        app.setWindowIcon(QIcon(icon_path))
    backend = ConfigBackend()

    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("backend", backend)

    script_dir = Path(BASE_DIR)
    qml_file = script_dir / "Desktop_1_ui.qml"
    engine.load(QUrl.fromLocalFile(str(qml_file)))

    if not engine.rootObjects():
        print("Error: Failed to load QML")
        sys.exit(-1)

    window = engine.rootObjects()[0]
    backend._window = window
    # Fit the layout to this screen before the first frame, so a small or scaled
    # display never shows a window wider than the desktop.
    backend._fit_window_to_screen()
    # Drag the app to a different monitor and both the detected resolution and the
    # scale follow it
    try:
        def _screen_changed(_screen):
            # On the next turn of the event loop, not inside this signal: it fires while
            # the move that crossed screens is still being applied, and that move's old
            # size would otherwise land after the new one and undo it
            QTimer.singleShot(0, backend._fit_window_to_screen)
            backend.settingsChanged.emit()
        window.screenChanged.connect(_screen_changed)
    except Exception as err:
        print(f"Screen change tracking unavailable: {err}")

    sys.exit(app.exec())


if __name__ == "__main__":
    main()
