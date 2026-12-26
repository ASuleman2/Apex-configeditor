"""CS2-innstillinger i samme format som Config Editor (MIT, (c) 2026 Config Editor)."""

def _choice(name, key, short, values, kind="multi_choice"):
    return {"name": name, "description": short, "short": short, "type": kind, "config_key": key,
            "options": list(values), "values": values}

def _toggle(name, key, short, off="0", on="1"):
    return _choice(name, key, short, {"Off": off, "On": on}, "toggle")

def _slider(name, key, short, low, high, step, default):
    return {"name": name, "description": short, "short": short, "type": "slider", "config_key": key,
            "range": {"min": low, "max": high, "step": step, "default": default}, "autoexec": True}

def _group(*items):
    return {item["config_key"]: item for item in items}

LEVELS = {"Lav": "0", "Middels": "1", "Høy": "2", "Veldig høy": "3"}
RESOLUTIONS = {
    "4:3": ["1024x768", "1280x960", "1440x1080", "1920x1440"],
    "16:9": ["1280x720", "1600x900", "1920x1080", "2560x1440", "3840x2160"],
    "16:10": ["1280x800", "1440x900", "1680x1050", "1920x1200", "2560x1600"],
    "5:4": ["1280x1024"],
}

SETTINGS_DATABASE = {
    "graphics": _group(
        _choice("Shaderdetaljer", "shaderquality", "Kvalitet på lys og overflater", {"Lav": "0", "Høy": "1"}),
        _choice("Ambient occlusion", "videocfg_ao_detail", "Skygge i hjørner og sprekker",
                {"Av": "0", "Middels": "2", "Høy": "3"}),
        _choice("HDR", "videocfg_hdr_detail", "Fargeoverganger mot ytelse", {"Ytelse": "3", "Kvalitet": "-1"})),
    "textures": _group(
        _choice("Teksturdetaljer", "videocfg_texture_detail", "Skarpheten på vegger og gulv",
                {"Lav": "0", "Middels": "1", "Høy": "2"}),
        _choice("Teksturfiltrering", "r_texturefilteringquality", "Skarphet på skrå flater",
                {"Bilineær": "0", "Trilineær": "1", "Aniso 2x": "2", "Aniso 4x": "3",
                 "Aniso 8x": "4", "Aniso 16x": "5"})),
    "shadows": _group(
        _choice("Skyggekvalitet", "videocfg_shadow_quality", "Detaljnivået i skygger", LEVELS),
        _choice("Dynamiske skygger", "videocfg_dynamic_shadows", "Skygger fra sol eller alle lys",
                {"Kun sol": "0", "Alle": "1"})),
    "effects": _group(
        _choice("Partikler", "videocfg_particle_detail", "Detaljer i røyk og eksplosjoner", LEVELS)),
    "performance": _group(
        _choice("FSR", "videocfg_fsr_detail", "Lavere tegneoppløsning for mer FPS",
                {"Av": "0", "Ultrakvalitet": "2", "Kvalitet": "3", "Balansert": "4", "Ytelse": "5"}),
        _choice("MSAA", "msaa_samples", "Glatter ut kanter", {"Av": "0", "2x": "2", "4x": "4", "8x": "8"}),
        _toggle("CMAA2", "r_csgo_cmaa_enable", "Lett kantutjevning"),
        _toggle("V-Sync", "mat_vsync", "Hindrer riving, gir forsinkelse"),
        _choice("NVIDIA Reflex", "r_low_latency", "Kortere forsinkelse",
                {"Av": "0", "På": "1", "På + boost": "2"}),
        _slider("FPS-grense", "fps_max", "0 betyr ubegrenset", 0, 500, 1, 400)),
    "display": _group(
        {"name": "Oppløsningsbredde", "description": "Bredde i piksler", "type": "number_input",
         "config_key": "defaultres", "default": 1920},
        {"name": "Oppløsningshøyde", "description": "Høyde i piksler", "type": "number_input",
         "config_key": "defaultresheight", "default": 1080},
        _choice("Visningsmodus", "display_mode", "Fullskjerm, kantløst eller vindu", {
            "Fullskjerm": {"fullscreen": "1", "nowindowborder": "0"},
            "Kantløst vindu": {"fullscreen": "0", "nowindowborder": "1"},
            "Vindu": {"fullscreen": "0", "nowindowborder": "0"}}),
        _choice("Sideforhold", "aspectratiomode", "Formen på bildet", {"4:3": "0", "16:9": "1", "16:10": "2"}),
        _slider("Musefølsomhet", "sensitivity", "Hvor raskt siktet flytter seg", 0.1, 8, 0.01, 1.25),
        _slider("Viewmodel FOV", "viewmodel_fov", "Hvor mye av våpenet du ser", 54, 68, 1, 60),
        _slider("Viewmodel X", "viewmodel_offset_x", "Våpen til siden", -2, 2.5, 0.1, 1),
        _slider("Viewmodel Y", "viewmodel_offset_y", "Våpen fram og tilbake", -2, 2, 0.1, 1),
        _slider("Viewmodel Z", "viewmodel_offset_z", "Våpen opp og ned", -2, 2, 0.1, -1),
        dict(_choice("Siktefarge", "cl_crosshaircolor", "Fargen på siktet",
                     {"Rød": "0", "Grønn": "1", "Gul": "2", "Blå": "3", "Turkis": "4", "Egen": "5"}),
             autoexec=True),
        *[_slider(f"Sikte {n}", f"cl_crosshaircolor_{c}", "Brukes med egen farge", 0, 255, 1, 255)
          for c, n in (("r", "rød"), ("g", "grønn"), ("b", "blå"))]),
}

_KEYS = ["videocfg_shadow_quality", "videocfg_dynamic_shadows", "videocfg_texture_detail",
         "r_texturefilteringquality", "shaderquality", "videocfg_particle_detail", "videocfg_ao_detail",
         "videocfg_hdr_detail", "videocfg_fsr_detail", "msaa_samples", "r_csgo_cmaa_enable",
         "mat_vsync", "r_low_latency"]

PRESETS = {name: dict(zip(_KEYS, values.split())) for name, values in {
    "Competitive": "0 1 0 0 0 0 0 3 0 0 0 0 1",
    "Balanced": "2 1 0 3 0 0 0 3 0 4 0 0 1",
    "Ultra": "3 1 2 5 1 3 3 -1 0 8 0 0 1",
}.items()}

PRESET_INFO = {key: {"name": name, "description": text, "config_key": "Preset",
                     "option_label": key, "is_preset": True} for key, name, text in (
    ("Competitive", "Maks FPS", "Lavest mulig grafikk for flest bilder i sekundet."),
    ("Balanced", "Konkurranse", "Gode skygger og 4x MSAA, resten holdes lavt."),
    ("Ultra", "Kvalitet", "Høy grafikk med 8x MSAA."))}
