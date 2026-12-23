"""
Complete settings database for Apex Legends Config Editor
Compiled from in-game testing and community config documentation.
"""

SETTINGS_DATABASE = {
    # Graphics Tab
    "graphics": {
        "ssao_quality": {
            "name": "SSAO",
            "description": "Soft shading in corners and crevices where surfaces meet. Costs moderate FPS. Off keeps dark areas easier to see.",
            "short": "Soft shading in corners and where surfaces meet",
            "type": "toggle",
            "config_key": "ssao_quality",
            "values": {"Off": "0", "On": "4"}
        }
    },

    # Textures Tab
    "textures": {
        "stream_memory": {
            "name": "Texture Streaming Budget",
            "description": "Video memory (VRAM) set aside for loading textures. Higher means less pop-in and sharper surfaces. Pick your graphics card's VRAM or one step below.",
            "short": "Video memory set aside for textures",
            "type": "multi_choice",
            "config_key": "stream_memory",
            "options": ["None", "2GB", "3GB", "4GB", "6GB", "8GB"],
            "values": {
                "None": "0",
                "2GB": "160000",
                "3GB": "600000",
                "4GB": "1000000",
                "6GB": "2000000",
                "8GB": "3000000"
            }
        },
        "mat_picmip": {
            "name": "Texture Detail",
            "description": "Sharpness of every surface, weapon and character. Lower saves video memory, higher looks much sharper.",
            "short": "How sharp surfaces, weapons and characters look",
            "type": "multi_choice",
            "config_key": "mat_picmip",
            "options": ["High", "Medium", "Low"],
            "values": {"High": "0", "Medium": "2", "Low": "4"}
        },
        "mat_forceaniso": {
            "name": "Anisotropic Filtering",
            "description": "Keeps textures sharp when you see them at a steep angle, like a floor stretching into the distance.",
            "short": "Keeps textures sharp at steep angles",
            "type": "multi_choice",
            "config_key": "mat_forceaniso",
            "options": ["Off", "2x", "8x", "16x"],
            "values": {"Off": "0", "2x": "2", "8x": "8", "16x": "16"}
        },
        "mat_mip_linear": {
            "name": "Trilinear Filtering",
            "description": "Smooths the switch between texture detail levels so it is less noticeable. Almost no FPS cost.",
            "short": "Smooths the switch between texture detail levels",
            "type": "toggle",
            "config_key": "mat_mip_linear",
            "values": {"Off": "0", "On": "1"}
        },
        "dynamic_streaming_budget": {
            "name": "Dynamic Texture Streaming",
            "description": "Lets the game adjust texture quality on the fly to reduce pop-in and stutter. Needs a Texture Streaming Budget above None.",
            "short": "Adjusts texture quality on the fly",
            "type": "toggle",
            "config_key": "dynamic_streaming_budget",
            "values": {"Off": "0", "On": "1"},
            "depends_on": {
                "stream_memory": {"condition": "not_equal", "value": "0"}
            }
        }
    },

    # Shadows Tab
    "shadows": {
        "shadow_enable": {
            "name": "Dynamic Shadows",
            "description": "Shadows cast by moving artificial lights, not by players or the sun. Current Apex shows little or no difference either way, so Off is a free FPS pick.",
            "short": "Shadows from moving artificial lights",
            "type": "toggle",
            "config_key": "shadow_enable",
            "values": {"Off": "0", "On": "1"}
        },
        "shadow_quality": {
            "name": "Shadow Quality",
            "description": "Detail of the shadows from moving artificial lights, and how many lights cast them. Needs Dynamic Shadows on. Little or no visible difference in current Apex.",
            "short": "Detail of shadows from moving lights",
            "type": "multi_choice",
            "config_key": "Custom",
            "options": ["Low", "Medium", "High"],
            "values": {
                "Low": {"shadow_depth_dimen_min": "256", "shadow_depth_upres_factor_max": "1", "shadow_maxdynamic": "1"},
                "Medium": {"shadow_depth_dimen_min": "256", "shadow_depth_upres_factor_max": "2", "shadow_maxdynamic": "2"},
                "High": {"shadow_depth_dimen_min": "512", "shadow_depth_upres_factor_max": "3", "shadow_maxdynamic": "4"}
            },
            "depends_on": {
                "shadow_enable": {"condition": "equal", "value": "1"}
            }
        },
        "csm_enabled": {
            "name": "Sun Shadows",
            "description": "Shadows cast by sunlight on buildings and terrain. Expensive outdoors. Recent game versions may ignore Off and keep them on.",
            "short": "Shadows from sunlight on buildings and terrain",
            "type": "toggle",
            "config_key": "csm_enabled",
            "values": {"Off": "0", "On": "1"}
        },
        "csm_coverage": {
            "name": "Sun Shadow Coverage",
            "description": "How far from the camera sun shadows are drawn. Needs Sun Shadows on.",
            "short": "How far away sun shadows are drawn",
            "type": "multi_choice",
            "config_key": "csm_coverage",
            "options": ["Low", "High"],
            "values": {"Low": "1", "High": "2"},
            "depends_on": {
                "csm_enabled": {"condition": "equal", "value": "1"}
            }
        },
        "csm_cascade_res": {
            "name": "Sun Shadow Resolution",
            "description": "How sharp sun shadow edges are. Lower looks blocky but saves GPU work. Needs Sun Shadows on. Apex's own menu calls this Sun Shadow Detail, and its Low and High are Medium and High here; Low here is below anything that menu offers.",
            "short": "How sharp sun shadow edges are",
            "type": "multi_choice",
            "config_key": "csm_cascade_res",
            "options": ["Low", "Medium", "High"],
            "values": {"Low": "128", "Medium": "512", "High": "1024"},
            "depends_on": {
                "csm_enabled": {"condition": "equal", "value": "1"}
            }
        }
    },

    # Effects Tab
    "effects": {
        "particle_cpu_level": {
            "name": "Particle Detail (CPU)",
            "description": "How dense smoke, sparks and explosions are. Lower means less visual clutter and less CPU work.",
            "short": "Amount of smoke, sparks and explosion effects",
            "type": "multi_choice",
            "config_key": "particle_cpu_level",
            "options": ["Low", "Medium", "High"],
            "values": {"Low": "0", "Medium": "1", "High": "2"}
        },
        "cl_particle_fallback_base": {
            "name": "Particle Fallback Base",
            "description": "How far effects are allowed to simplify when the game is under load. Lower holds FPS better.",
            "short": "How simple effects may get under load",
            "type": "multi_choice",
            "config_key": "cl_particle_fallback_base",
            "options": ["Very Low", "Low", "Medium", "High"],
            "values": {"High": "0", "Medium": "2", "Low": "3", "Very Low": "4"}
        },
        "cl_particle_fallback_multiplier": {
            "name": "Particle Fallback Multiplier",
            "description": "How soon effects simplify when your FPS drops. Aggressive simplifies early, Gentle keeps full quality longer.",
            "short": "How early effects simplify when FPS drops",
            "type": "multi_choice",
            "config_key": "cl_particle_fallback_multiplier",
            "options": ["Aggressive", "Balanced", "Gentle"],
            "values": {"Aggressive": "3", "Balanced": "2", "Gentle": "1"}
        },
        "cl_gib_allow": {
            "name": "Breakable Debris",
            "description": "Debris fragments when doors and other objects break. Cosmetic only.",
            "short": "Pieces that fly off when doors and objects break",
            "type": "toggle",
            "config_key": "cl_gib_allow",
            "values": {"Off": "0", "On": "1"}
        },
        "volumetric_lighting": {
            "name": "Volumetric Lighting",
            "description": "Visible beams of light through windows and gaps. One of the more expensive effects. Off looks cleaner and runs faster.",
            "short": "Visible beams of light through windows and gaps",
            "type": "toggle",
            "config_key": "volumetric_lighting",
            "values": {"Off": "0", "On": "1"}
        },
        "volumetric_fog": {
            "name": "Volumetric Fog",
            "description": "Fog and haze in the air. Off gives clearer sightlines and a moderate FPS gain.",
            "short": "Haze and fog in the air",
            "type": "toggle",
            "config_key": "volumetric_fog",
            "values": {"Off": "0", "On": "1"}
        },
        "r_createmodeldecals": {
            "name": "Surface Decals",
            "description": "Bullet holes and scorch marks on walls and floors. Very small FPS cost.",
            "short": "Bullet holes and scorch marks on surfaces",
            "type": "toggle",
            "config_key": "r_createmodeldecals",
            "values": {"Off": "0", "On": "1"}
        },
        "r_decals": {
            "name": "Decal Limit",
            "description": "How many bullet holes and scorch marks stay on screen at once. Higher means they last longer. Needs Surface Decals on.",
            "short": "How many marks stay before old ones go",
            "type": "multi_choice",
            "config_key": "r_decals",
            "options": ["Off", "Low", "Medium", "High"],
            "values": {"Off": "0", "Low": "64", "Medium": "128", "High": "256"},
            "depends_on": {
                "r_createmodeldecals": {"condition": "equal", "value": "1"}
            }
        }
    },

    # Performance Tab
    "performance": {
        "r_lod_switch_scale": {
            "name": "LOD Distance Scale",
            "description": "How far away objects switch to simpler models. Lower gains FPS outdoors, higher keeps distant things detailed. Apex's own menu calls this Model Detail: Low is 0.6, Medium 0.8, High 1.0, Very High 2.0.",
            "short": "How far away objects switch to simpler models",
            "type": "slider",
            "config_key": "r_lod_switch_scale",
            "range": {"min": 0.6, "max": 2.0, "step": 0.1, "default": 1.0}
        },
        "fadeDistScale": {
            "name": "Fade Distance Scale",
            "description": "How far small props stay visible before fading out. Near cuts clutter and gains FPS, Far keeps the world fuller.",
            "short": "How far small props stay visible",
            "type": "multi_choice",
            "config_key": "fadeDistScale",
            "options": ["Near", "Far"],
            "values": {"Near": "1", "Far": "2"}
        },
        "map_detail_level": {
            "name": "Map Detail",
            "description": "Detail of terrain and buildings. Low simplifies them for a small FPS gain. The difference is hard to see in current versions.",
            "short": "Detail of terrain and buildings",
            "type": "multi_choice",
            "config_key": "map_detail_level",
            "options": ["Low", "High"],
            "values": {"Low": "1", "High": "2"}
        },
        "cl_ragdoll_maxcount": {
            "name": "Ragdoll Count",
            "description": "Most ragdoll bodies on screen at once. Set it to 0 to remove bodies straight away. Low FPS cost.",
            "short": "How many bodies stay on screen at once",
            "type": "slider",
            "config_key": "cl_ragdoll_maxcount",
            "range": {"min": 0, "max": 8, "step": 1, "default": 4}
        },
        "cl_ragdoll_self_collision": {
            "name": "Ragdoll Self Collision",
            "description": "Ragdoll limbs bump into each other instead of passing through.",
            "short": "Stops ragdoll limbs passing through each other",
            "type": "toggle",
            "config_key": "cl_ragdoll_self_collision",
            "values": {"Off": "0", "On": "1"}
        },
        "dvs_enable": {
            "name": "Dynamic Resolution",
            "description": "Lowers the render resolution when your GPU can't keep up, then raises it again. Keeps framerate steadier.",
            "short": "Lowers resolution when FPS drops below target",
            "type": "toggle",
            "config_key": "dvs_enable",
            "values": {"Off": "0", "On": "1"}
        },
        "dvs_target_fps": {
            "name": "Target FPS",
            "description": "The framerate Dynamic Resolution tries to hold by lowering the render size. It is not a framerate cap. Apex's own menu allows 30 to 100.",
            "short": "The FPS Dynamic Resolution tries to hold",
            "type": "multi_choice",
            "config_key": "dvs_gpuframetime_min",
            "options": ["60", "75", "100", "Custom"],
            "values": {
                "60": "60",
                "75": "75",
                "100": "100"
            },
            "depends_on": {
                "dvs_enable": {"condition": "equal", "value": "1"}
            }
        }
    },

    # Display Tab
    "display": {
        "resolution": {
            "name": "Resolution",
            "description": "Native uses your screen's own resolution. Stretched draws a narrower picture that fills the screen; the ratio decides how stretched it looks, and sizes within one ratio only change how many pixels are drawn. Custom takes any size.",
            "type": "number_input",
            "config_key": "defaultres",
            "default": 1920
        },
        "defaultres": {
            "name": "Resolution Width",
            "description": "Horizontal size in pixels. Higher is sharper and costs more FPS.",
            "type": "number_input",
            "config_key": "defaultres",
            "default": 1920
        },
        "defaultresheight": {
            "name": "Resolution Height",
            "description": "Vertical size in pixels. Keep it matched to the width so the picture isn't stretched.",
            "type": "number_input",
            "config_key": "defaultresheight",
            "default": 1080
        },
        "display_mode": {
            "name": "Display Mode",
            "description": "Fullscreen is fastest. Borderless Windowed lets you alt-tab instantly for a small cost. Windowed runs in a window you can resize.",
            "short": "Fullscreen, borderless or in a window",
            "type": "multi_choice",
            "config_key": "display_mode",
            "options": ["Fullscreen", "Borderless Windowed", "Windowed"],
            "values": {
                "Fullscreen": {"fullscreen": "1", "nowindowborder": "1"},
                "Borderless Windowed": {"fullscreen": "0", "nowindowborder": "1"},
                "Windowed": {"fullscreen": "0", "nowindowborder": "0"}
            }
        },
        "mat_vsync_mode": {
            "name": "V-Sync",
            "description": "Stops screen tearing by syncing to your monitor, at the cost of input delay. Most competitive players leave it off.",
            "short": "Stops screen tearing but adds input delay",
            "type": "multi_choice",
            "config_key": "mat_vsync_mode",
            "options": ["Off", "Double Buffered", "Triple Buffered"],
            "values": {"Off": "0", "Double Buffered": "1", "Triple Buffered": "2"}
        },
        "mat_backbuffer_count": {
            "name": "Backbuffer Count",
            "description": "How many frames the GPU queues ahead. Smoother queues more, which adds input delay.",
            "short": "Lower delay, or smoother frames",
            "type": "multi_choice",
            "config_key": "mat_backbuffer_count",
            "options": ["Low Latency", "Smoother"],
            "values": {"Low Latency": "1", "Smoother": "2"}
        },
        "mat_antialias_mode": {
            "name": "Anti-Aliasing",
            "description": "Smooths jagged edges on fences and wires and stops them shimmering. Makes the picture slightly softer.",
            "short": "Smooths jagged edges on fences and wires",
            "type": "multi_choice",
            "config_key": "mat_antialias_mode",
            "options": ["Off", "TSAA"],
            "values": {"Off": "0", "TSAA": "12"}
        },
        "gamma": {
            "name": "Gamma",
            "description": "Overall image brightness. No FPS impact. Adjust until dark areas are visible but not washed out.",
            "short": "Overall brightness",
            "type": "slider",
            "config_key": "gamma",
            "range": {"min": 0.25, "max": 1.75, "step": 0.01, "default": 1.0}
        },
        "sound_volume": {
            "name": "Sound Volume",
            "description": "Master volume for all game sound. No FPS impact.",
            "short": "Master volume for all game sound",
            "type": "slider",
            "config_key": "sound_volume",
            "range": {"min": 0.0, "max": 1.0, "step": 0.01, "default": 1.0}
        },
        "cl_fov": {
            "name": "Field of View (FOV)",
            "description": "Higher shows more around you, but distant targets look smaller. 110 is the in-game maximum; this goes up to 120.",
            "short": "See more around you. In-game max is 110",
            "type": "slider",
            "config_key": "cl_fov",
            "range": {"min": 70, "max": 120, "step": 1, "default": 90},
            "profile_cfg": True
        }
    }
}

# Extras Tab: launch options, profile.cfg cvars, config safety. type "extra" = handled by backend.extras
SETTINGS_DATABASE["extras"] = {
    "launch_mode": {
        "name": "Steam / EA Launch Options",
        "description": "Which program adds your launch options. Launching from here means Config Editor adds them. Launching from Steam or the EA app means you keep them there, and Config Editor adds nothing, so the same option is never set in two places at once.",
        "short": "Paste launch options into Steam or the EA app yourself, and start Apex from there",
        "type": "extra", "config_key": "", "where": "Not written to any game file"
    },
    "launch_options": {
        "name": "Launch Options",
        "description": "The string built from the toggles above. Config Editor adds it for you when you launch from here. If you start Apex from Steam or the EA app instead, this is what you paste there.",
        "short": "Paste into Steam → Properties → Launch Options, or EA app → Advanced Launch Options. The same commands work in both",
        "type": "extra", "config_key": "", "where": "Steam / EA launch options"
    },
    "novid": {
        "name": "Skip Intro Video",
        "description": "Adds -novid. Skips the EA / Respawn intro so the game boots straight to the lobby.",
        "short": "Boot straight to the lobby (-novid)",
        "type": "extra", "config_key": "-novid", "where": "Steam / EA launch options"
    },
    "lobby_uncap": {
        "name": "Uncap Lobby FPS",
        "description": "The lobby is normally capped at 60 FPS. This removes the cap.",
        "short": "Lobby runs above 60 FPS (+lobby_max_fps 0)",
        "type": "extra", "config_key": "+lobby_max_fps 0", "where": "Steam / EA launch options"
    },
    "fps_cap": {
        "name": "FPS Cap",
        "description": "Caps your framerate. A cap a little under what your PC can hold gives steadier frametimes. 0 means uncapped.",
        "short": "Cap the game's framerate (+fps_max). 0 = uncapped, engine max is 300",
        "type": "extra", "config_key": "+fps_max", "where": "Steam / EA launch options"
    },
    "render_thread": {
        "name": "Render Thread Fix",
        "description": "On CPUs with 6 or more cores this can smooth out frametime spikes. Results vary, so try it both ways.",
        "short": "Smoother frametimes on 6+ core CPUs (-no_render_on_input_thread)",
        "type": "extra", "config_key": "-no_render_on_input_thread", "where": "Steam / EA launch options"
    },
    "stretched": {
        "name": "Stretched Resolution",
        "description": "Stretches the picture sideways to fill the screen, so there are no black bars and everything looks slightly wider. Pick the resolution on the Display tab first.",
        "short": "Stretches the picture to fill the screen, no black bars at the sides",
        "type": "extra", "config_key": "+mat_letterbox_aspect_min 1.0  +mat_letterbox_aspect_threshold 0  +mat_wide_pillarbox 0", "where": "Steam / EA launch options"
    },
    "reticle_color": {
        "name": "Reticle Color",
        "description": "Any RGB color for your crosshair, not just the in-game presets. Bright green, cyan and magenta stand out best.",
        "short": "Any crosshair color, not just the in-game presets",
        "type": "extra", "config_key": "reticle_color", "file": "profile.cfg"
    },
    "reflex": {
        "name": "NVIDIA Reflex",
        "description": "NVIDIA's low-latency mode. Cuts input delay on GeForce cards and does nothing on AMD.",
        "short": "Lower input delay on NVIDIA GeForce cards",
        "type": "extra", "config_key": "gfx_nvnUseLowLatency", "file": "settings.cfg"
    },
    "reflex_boost": {
        "name": "Reflex Boost",
        "description": "Keeps GPU clocks high for the lowest latency, at the cost of power and heat. Needs Reflex on.",
        "short": "Lowest delay, at the cost of power and heat (needs Reflex)",
        "type": "extra", "config_key": "gfx_nvnUseLowLatencyBoost", "file": "settings.cfg"
    },
    "audio_unfocused": {
        "name": "Audio When Tabbed Out",
        "description": "Keeps game sound playing while you are in another window, so you still hear the lobby or the Firing Range.",
        "short": "Keeps game sound on while you're in another window",
        "type": "extra", "config_key": "sound_without_focus", "file": "profile.cfg"
    },
    "telemetry_off": {
        "name": "Telemetry Opt-Out",
        "description": "Sets pin_opt_in to 0 in profile.cfg. EA doesn't say what this flag covers, so treat it as a privacy preference, not a performance tweak. Config Editor collects nothing either way.",
        "short": "Turns off Apex's own opt-in flag. Unrelated to this app",
        "type": "extra", "config_key": "pin_opt_in", "file": "profile.cfg"
    },
    "hide_hud": {
        "name": "Hide HUD Hotkey",
        "description": "Binds a key that hides the HUD, for screenshots and clips. In game: hold the key, press Esc, then let go. When you leave the menu the HUD is gone. Saved in settings.cfg; if another key already hides the HUD, it is replaced.",
        "short": "In game: hold the key, press Esc, then let go",
        "type": "extra", "config_key": "bind_US_standard", "file": "settings.cfg"
    },
    "launch_check": {
        "name": "Compare Existing Launch Options",
        "description": "Paste whatever is in Steam or the EA app and this compares it, as text, against what Extras builds. Nothing is read from Steam and nothing is changed.",
        "short": "Paste the launch options Steam or the EA app already has to see what differs. Nothing is read from them",
        "type": "extra", "config_key": "", "where": "Not saved anywhere"
    },
    "config_lock": {
        "name": "Lock Config File",
        "description": "Makes videoconfig.txt read-only so the game cannot rewrite it. The editor can still apply changes while locked.",
        "short": "Stops the game overwriting videoconfig.txt",
        "type": "extra", "config_key": "", "file": "videoconfig.txt"
    },
    "update_check": {
        "name": "Check For Updates",
        "description": "Looks for a newer version when the app opens. Turn it off and the editor makes no network requests.",
        "short": "Looks for a newer version when the app opens",
        "type": "extra", "config_key": "update_check", "where": "~/.apex_config_editor_state.json"
    },
    "config_folder": {
        "name": "Apex Config Folder",
        "description": "The Respawn\\Apex folder in Saved Games, where videoconfig.txt, profile.cfg and settings.cfg live.",
        "short": "Saved Games → Respawn → Apex, where your config files live",
        "type": "extra", "config_key": "", "where": "Config Editor's own settings"
    },
    "game_exe": {
        "name": "Game Executable",
        "description": "r5apex.exe in your Apex install folder. Steam copies are launched through Steam so Easy Anti-Cheat stays happy. Your launch options are applied either way.",
        "short": "r5apex.exe in your Apex install folder. The Launch button uses it with your launch options applied",
        "type": "extra", "config_key": "", "where": "Config Editor's own settings"
    },
    "profiles": {
        "name": "Saved Profiles",
        "description": "Named snapshots of every setting here, including FOV, crosshair and launch options. Load one, then press Apply.",
        "short": "Save every setting under a name and switch between them",
        "type": "extra", "config_key": "", "where": "~/.apex_config_editor_profiles.json"
    },
    "app_reset": {
        "name": "Reset Config Editor",
        "description": "Forgets the connected folder, game path and launch options. Your game files are not touched.",
        "short": "Forgets the folder, game path and launch options. Game files aren't touched",
        "type": "extra", "config_key": "", "where": "~/.apex_config_editor_state.json"
    },
    "config_backup": {
        "name": "Restore Original Files",
        "description": "Puts back the copies of your config files saved the first time you pressed Apply, undoing every change the editor made.",
        "type": "extra", "config_key": "*.apexeditor.bak", "file": "videoconfig.txt, profile.cfg, settings.cfg"
    }
}

# Preset configurations
PRESETS = {
    "Competitive": {
        "cl_gib_allow": "0",
        "cl_particle_fallback_base": "4",
        "cl_particle_fallback_multiplier": "3",
        "cl_ragdoll_maxcount": "0",
        "cl_ragdoll_self_collision": "0",
        "mat_forceaniso": "0",
        "mat_mip_linear": "0",
        "stream_memory": "0",
        "mat_picmip": "4",
        "particle_cpu_level": "0",
        "r_createmodeldecals": "0",
        "r_decals": "0",
        "r_lod_switch_scale": "0.6",
        "shadow_enable": "0",
        "shadow_depth_dimen_min": "0",
        "shadow_depth_upres_factor_max": "0",
        "shadow_maxdynamic": "0",
        "dvs_enable": "0",
        "sound_volume": "0.5",
        "nowindowborder": "1",
        "fullscreen": "1",
        "volumetric_lighting": "0",
        "volumetric_fog": "0",
        "mat_vsync_mode": "0",
        "mat_backbuffer_count": "1",
        "mat_antialias_mode": "0",
        "csm_enabled": "0",
        "csm_coverage": "1",
        "csm_cascade_res": "128",
        "fadeDistScale": "1",
        "dynamic_streaming_budget": "0",
        "gamma": "1.0",
        "map_detail_level": "1",
        "ssao_quality": "0",
        "configversion": "10",
        "new_shadow_settings": "1"
    },
    "Balanced": {
        "cl_gib_allow": "1",
        "cl_particle_fallback_base": "3",
        "cl_particle_fallback_multiplier": "2",
        "cl_ragdoll_maxcount": "2",
        "cl_ragdoll_self_collision": "0",
        "mat_forceaniso": "2",
        "mat_mip_linear": "1",
        "stream_memory": "600000",
        "mat_picmip": "2",
        "particle_cpu_level": "1",
        "r_createmodeldecals": "1",
        "r_decals": "64",
        "r_lod_switch_scale": "0.8",
        "shadow_enable": "1",
        "shadow_depth_dimen_min": "256",
        "shadow_depth_upres_factor_max": "1",
        "shadow_maxdynamic": "1",
        "dvs_enable": "0",
        "sound_volume": "0.75",
        "nowindowborder": "1",
        "fullscreen": "1",
        "volumetric_lighting": "0",
        "volumetric_fog": "0",
        "mat_vsync_mode": "0",
        "mat_backbuffer_count": "1",
        "mat_antialias_mode": "12",
        "csm_enabled": "1",
        "csm_coverage": "1",
        "csm_cascade_res": "128",
        "fadeDistScale": "1",
        "dynamic_streaming_budget": "0",
        "gamma": "1.0",
        "map_detail_level": "2",
        "ssao_quality": "0",
        "configversion": "10",
        "new_shadow_settings": "1"
    },
    "Ultra": {
        "cl_gib_allow": "1",
        "cl_particle_fallback_base": "0",
        "cl_particle_fallback_multiplier": "1",
        "cl_ragdoll_maxcount": "8",
        "cl_ragdoll_self_collision": "1",
        "mat_forceaniso": "16",
        "mat_mip_linear": "1",
        "stream_memory": "3000000",
        "mat_picmip": "0",
        "particle_cpu_level": "2",
        "r_createmodeldecals": "1",
        "r_decals": "256",
        "r_lod_switch_scale": "2.0",
        "shadow_enable": "1",
        "shadow_depth_dimen_min": "512",
        "shadow_depth_upres_factor_max": "3",
        "shadow_maxdynamic": "4",
        "dvs_enable": "0",
        "sound_volume": "1.0",
        "nowindowborder": "1",
        "fullscreen": "1",
        "volumetric_lighting": "1",
        "volumetric_fog": "1",
        "mat_vsync_mode": "2",
        "mat_backbuffer_count": "2",
        "mat_antialias_mode": "12",
        "csm_enabled": "1",
        "csm_coverage": "2",
        "csm_cascade_res": "1024",
        "fadeDistScale": "2",
        "dynamic_streaming_budget": "1",
        "gamma": "1.0",
        "map_detail_level": "2",
        "ssao_quality": "4",
        "configversion": "10",
        "new_shadow_settings": "1"
    }
}

PRESET_INFO = {
    "Competitive": {
        "name": "Competitive Preset",
        "description": "Max FPS, zero distractions. Shadows, fog, lighting effects and SSAO off, textures and LOD at minimum.",
        "config_key": "Preset",
        "option_label": "Competitive",
        "is_preset": True
    },
    "Balanced": {
        "name": "Balanced Preset",
        "description": "Textures at medium with a 3GB streaming budget, shadows on at low quality, anti-aliasing on, volumetric effects off. A good starting point for mid-range hardware.",
        "config_key": "Preset",
        "option_label": "Balanced",
        "is_preset": True
    },
    "Ultra": {
        "name": "Ultra Preset",
        "description": "Everything maxed: full shadows, volumetric lighting, SSAO and 8GB textures. Needs a powerful GPU.",
        "config_key": "Preset",
        "option_label": "Ultra",
        "is_preset": True
    }
}
