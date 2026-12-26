"""Starter Config Editor med CS2-filene: python cs2_main.py"""
from PyQt6.QtCore import pyqtSlot
import main
import cs2_files

class CS2Backend(main.ConfigBackend):
    def __init__(self):
        super().__init__()
        self.extras["update_check"] = False  # ikke spør Apex-siden om oppdateringer
        video = cs2_files.find_video()
        if video:
            self._connect(video)

    # Apex-appens lagrede tilstand skal ikke brukes
    def _load_app_state(self):
        pass

    def _save_app_state(self):
        pass

    def _connect(self, video):
        self.config_path = str(video)
        self.autoexec_path = cs2_files.find_autoexec()
        self._config_connected = True
        self.configConnectedChanged.emit(True)
        self.loadConfig()

    @pyqtSlot(str, result=str)
    def setRootFolder(self, folder_path):
        """Mappen som inneholder cs2_video.txt (eller userdata-mappen over den)."""
        hits = list(main.Path(folder_path).rglob("cs2_video.txt")) if folder_path else []
        if not hits:
            return "Fant ikke cs2_video.txt i mappen."
        self._connect(hits[0])
        return ""

    def loadConfig(self):
        if not self.config_path:
            return
        self.current_settings = cs2_files.load(self.config_path, self.autoexec_path)
        self._mode_override = ""
        self._mark_saved()
        self.settingsChanged.emit()

    @pyqtSlot(result=bool)
    def applyConfig(self):
        if not self.config_path or not self.current_settings:
            return False
        if cs2_files.cs2_running():
            self.showErrorNotification.emit("Lukk CS2 før du lagrer.")
            return False
        try:
            cs2_files.save(self.config_path, self.autoexec_path, self.current_settings)
        except (OSError, ValueError) as e:
            self.showErrorNotification.emit(f"Kunne ikke lagre.\n{e}")
            return False
        self._mark_saved()
        self.showSuccessNotification.emit("Lagret.")
        return True

    @pyqtSlot()
    def restoreBackup(self):
        done = cs2_files.restore(self.config_path, self.autoexec_path)
        self.loadConfig()
        self.showSuccessNotification.emit("Gjenopprettet: " + ", ".join(done) if done else "Ingen sikkerhetskopi ennå.")

    def _check_disk(self):
        pass

main.Path = __import__("pathlib").Path
main.ConfigBackend = CS2Backend

if __name__ == "__main__":
    main.main()
