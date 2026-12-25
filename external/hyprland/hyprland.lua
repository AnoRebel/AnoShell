-- ╔═══════════════════════════════════════════════════════════════════════════╗
-- ║                                ANO CONFIG                                ║
-- ║     A standalone Hyprland config with AnoShell                           ║
-- ║                                                                          ║
-- ║   Lua rewrite of the previous hyprlang setup (hyprlang deprecated as of  ║
-- ║   Hyprland 0.55). All Ano-specific keybinds and the QuickShell IPC       ║
-- ║   integration preserved 1:1.                                             ║
-- ║                                                                          ║
-- ║   Your own additions: ~/.config/anoshell/compositors/hyprland/*.lua      ║
-- ║   ($XDG_CONFIG_HOME/anoshell/…), loaded at the very end.                 ║
-- ║                                                                          ║
-- ║   Starts the shell with `anos start`. The binds are AnoShell's shared   ║
-- ║   set (Settings → Keybinds), loaded from ano-managed-binds.lua at the   ║
-- ║   end: the same chords as on niri, sway, mango, labwc and Umbriel.      ║
-- ║   Docs: https://anoshell.anorebel.net · check deps with `anos doctor`.    ║
-- ╚═══════════════════════════════════════════════════════════════════════════╝

-- ╶ Locals ────────────────────────────────────────────────────────────────────

-- QuickShell config name, stored at ~/.config/quickshell/<name>/. Every ano
-- IPC call below resolves via `qs -c QS_CONFIG ipc call <target> <method>`.
local QS_CONFIG = "ano"
-- `anos` from PATH, else where anod/install.sh puts it (startup PATH may lack it).
local ANO = 'A=$(command -v anos || echo "$HOME/.local/bin/anos")'
local ANO_START = ANO .. '; [ -x "$A" ] && exec "$A" start; '
	.. "ulimit -Sn 65536 2>/dev/null || ulimit -Sn $(ulimit -Hn); exec qs -c " .. QS_CONFIG

-- Primary modifier key for window-management binds.
local MAIN_MOD = "SUPER"

-- pypr CLI for scratchpad / minimized / lost-windows dispatchers (pyprland,
-- optional): its binds do nothing without it.
local PYPR = "[ -x /usr/bin/pypr-client ] && /usr/bin/pypr-client"

-- A program that isn't one of AnoShell's dependencies: run only when installed.
local function if_installed(cmd)
	return "command -v " .. cmd:match("^%S+") .. " >/dev/null && exec " .. cmd
end

-- Concise IPC-call builder.
local function qs_ipc(target, ...)
	local parts = { "qs", "-c", QS_CONFIG, "ipc", "call", target }
	for _, v in ipairs({ ... }) do
		table.insert(parts, v)
	end
	return table.concat(parts, " ")
end

-- ╶ Monitor ───────────────────────────────────────────────────────────────────
-- See https://wiki.hypr.land/Configuring/Basics/Monitors/

hl.monitor({
	output = "",
	mode = "preferred",
	position = "auto",
	scale = "auto",
})

-- ╶ Catchall submap ───────────────────────────────────────────────────────────
-- Required for `quickshell:searchToggleRelease` and friends — the QS shell
-- binds globally-named dispatchers and Hyprland sends events only while the
-- active submap is `global`.

hl.on("hyprland.start", function()
	hl.exec_cmd("hyprctl dispatch submap global")
end)

-- Alt+Tab switcher: tell the shell when Alt goes down and up. (A release bind
-- on Alt_L never fires after Alt+Tab, since Alt was part of a combo.)
-- XKB keycodes 64 = Alt_L, 108 = Alt_R; state 1 pressed, 0 released.
-- Two plain global shortcuts (altDown / altUp); pcall keeps a bad event from
-- raising an error notification on every key.
hl.on("input.keyboard.key", function(code, _, state)
	if (code ~= 64 and code ~= 108) or (state ~= 0 and state ~= 1) then return end
	pcall(hl.dispatch, hl.dsp.global(state == 1 and "quickshell:altDown" or "quickshell:altUp"))
end)

-- ╶ Environment variables ─────────────────────────────────────────────────────
-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Environment-variables/

-- Wayland
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
hl.env("_JAVA_AWT_WM_NONREPARENTING", "1")
hl.env("SDL_VIDEODRIVER", "wayland,x11,windows")
hl.env("CLUTTER_BACKEND", "wayland")

-- Flatpak XDG_DATA_DIRS
hl.env(
	"XDG_DATA_DIRS",
	-- Built here: hl.env doesn't expand $VARS, and a literal "${XDG_DATA_DIRS...}"
	-- leaves apps without /usr/share (GTK apps then abort: no GSettings schemas).
	-- Each part once, so a config reload doesn't prepend them again.
	(function()
		local cur = os.getenv("XDG_DATA_DIRS") or ""
		if cur == "" then cur = "/usr/local/share:/usr/share" end
		local out, seen = {}, {}
		for _, d in ipairs({ (os.getenv("HOME") or "") .. "/.local/share/flatpak/exports/share", "/var/lib/flatpak/exports/share" }) do
			out[#out + 1] = d; seen[d] = true
		end
		for d in cur:gmatch("[^:]+") do
			if not seen[d] then out[#out + 1] = d; seen[d] = true end
		end
		return table.concat(out, ":")
	end)()
)

-- Theming
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("XCURSOR_SIZE", "16")
hl.env("XCURSOR_THEME", "Qogir")

-- XDG specs
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-- Defaults
hl.env("TERMINAL", "kitty")
hl.env("BROWSER", "zen-browser")
hl.env("EDITOR", "avim")

-- ╶ Autostart (exec-once equivalents) ─────────────────────────────────────────

hl.on("hyprland.start", function()
	-- XDG portal + Wayland integration
	hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
	hl.exec_cmd("dbus-update-activation-environment --systemd --all")
	hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
	hl.exec_cmd("sleep 1 && dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")

	-- The shell: `anos start` runs anod (docs/anod.md), which starts `qs -c ano`,
	-- restarts it after crashes and raises its open-file limit. Without ano
	-- installed, just the shell (with more than the default 1024 open files).
	-- With the systemd user units on (anos setup service enable) it starts
	-- those instead (with this session's environment), or does nothing if they run.
	-- Legacy bars/notifiers out of the way (as in the other bundled configs): a
	-- second notification daemon would take org.freedesktop.Notifications.
	hl.exec_cmd("pkill -x waybar; pkill -x swaync; pkill -x swayosd; true")
	hl.exec_cmd(ANO_START)

	-- Core components
	-- No keyring is started here: use your Secret Service (oo7: systemctl --user
	-- enable --now oo7-daemon.service). `anos doctor` checks one answers.
	-- hypridle: with the shell locking, its hypridle.conf wants
	--   general { lock_cmd = qs -c ano ipc call lock lock; before_sleep_cmd = loginctl lock-session }
	-- (loginctl lock-session reaches the shell too).
	-- hl.exec_cmd("hypridle")
	-- Screen rotation from the accelerometer (iio-sensor-proxy is a system
	-- service that D-Bus starts).
	hl.exec_cmd(if_installed("iio-hyprland"))
	hl.exec_cmd("hyprpm reload")

	-- Authentication agent
	-- hl.exec_cmd("/usr/lib/mate-polkit/polkit-mate-authentication-agent-1") -- used for user sudo graphical elevation
	-- the shell is the polkit agent (polkit.enable); a second agent takes the prompts first. With polkit.enable off, start one here:
	-- hl.exec_cmd("systemctl --user start hyprpolkitagent")

	-- Clipboard history with QuickShell integration
	hl.exec_cmd(
		"wl-paste --type text  --watch bash -c 'cliphist store && " .. qs_ipc("cliphistService", "update") .. "'"
	)
	hl.exec_cmd(
		"wl-paste --type image --watch bash -c 'cliphist store && " .. qs_ipc("cliphistService", "update") .. "'"
	)

	-- Cursor theme
	hl.exec_cmd("hyprctl setcursor Qogir 16")
	hl.exec_cmd("gsettings set org.gnome.desktop.interface cursor-theme 'Qogir'")

	-- Wallpaper engine (awww — swww successor)
	hl.exec_cmd("awww-daemon")
	-- Rotation, colours and hooks: anod (background.randomize / background.hooks;
	-- `anos wallpaper next`). A separate randomize script would fight it.

	-- System tray apps
	hl.exec_cmd(if_installed("nm-applet --indicator"))

	-- Notifications: ano is the notification daemon (a second daemon such as
	-- swaync would take org.freedesktop.Notifications first).
	-- FocusTime's tracker is started and stopped by ano itself (focusTime.enable).

	-- Extras, when installed: pyprland (minimize, lost windows) and KDE Connect
	-- for AnoShell's Phone module (kdeConnect.enable). Other startup apps:
	-- Settings → Services → Autostart.
	hl.exec_cmd(if_installed("pypr"))
	hl.exec_cmd(if_installed("kdeconnectd"))
end)

-- ╶ General / layout / decoration / animations / input / misc ─────────────────
-- See https://wiki.hypr.land/Configuring/Basics/Variables/

hl.config({
	general = {
		gaps_in = 4,
		gaps_out = 5,
		gaps_workspaces = 50,
		border_size = 2,
		resize_on_border = true,
		hover_icon_on_border = true,
		no_focus_fallback = true,
		allow_tearing = true,
		layout = "dwindle",

		snap = {
			enabled = true,
			window_gap = 4,
			monitor_gap = 5,
			respect_gaps = true,
		},
	},

	dwindle = {
		preserve_split = true,
		smart_split = false,
		smart_resizing = false,
	},

	master = {
		new_status = "master",
	},

	decoration = {
		rounding_power = 2.4,
		rounding = 18,

		blur = {
			enabled = true,
			xray = true,
			special = false,
			size = 10,
			passes = 3,
			brightness = 1,
			noise = 0.05,
			contrast = 0.89,
			vibrancy = 0.5,
			vibrancy_darkness = 0.5,
			popups = true, -- blur bar hover popups / menus (PopupWindow surfaces)
			input_methods = true,
			input_methods_ignorealpha = 0.8, -- 0.56 key (the "input_methods:ignorealpha" spelling is rejected)
		},

		shadow = {
			enabled = true,
			range = 50,
			offset = "0 4",
			render_power = 4, -- 1–4 (Hyprland 0.57 refuses more)
			color = "rgba(00000027)",
		},

		dim_inactive = true,
		dim_strength = 0.05,
		dim_special = 0.07,
	},

	input = {
		kb_layout = "us",
		numlock_by_default = true,
		repeat_delay = 250,
		repeat_rate = 35,
		follow_mouse = 1,
		off_window_axis_events = 2,
		sensitivity = 0,

		touchpad = {
			natural_scroll = true,
			disable_while_typing = true,
			clickfinger_behavior = true,
			scroll_factor = 0.7,
		},
	},

	misc = {
		disable_hyprland_logo = true,
		disable_splash_rendering = true,
		disable_autoreload = false,
		mouse_move_enables_dpms = true,
		key_press_enables_dpms = true,
		animate_manual_resizes = false,
		animate_mouse_windowdragging = false,
		enable_swallow = false,
		swallow_regex = "(foot|kitty|allacritty|Alacritty|ghostty|Ghostty)",
		on_focus_under_fullscreen = 2,
		allow_session_lock_restore = true,
		session_lock_xray = true,
		initial_workspace_tracking = false,
		focus_on_activate = true,
	},

	binds = {
		scroll_event_delay = 0,
		hide_special_on_workspace_change = true,
	},

	cursor = {
		zoom_factor = 1,
		zoom_rigid = false,
		hotspot_padding = 1,
	},

	xwayland = {
		force_zero_scaling = true,
	},

	ecosystem = {
		enforce_permissions = false,
	},
})

-- ╶ Bezier curves + animations (expressive MD3-style) ─────────────────────────

hl.curve("expressiveFastSpatial", { type = "bezier", points = { { 0.42, 1.67 }, { 0.21, 0.90 } } })
hl.curve("expressiveSlowSpatial", { type = "bezier", points = { { 0.39, 1.29 }, { 0.35, 0.98 } } })
hl.curve("expressiveDefaultSpatial", { type = "bezier", points = { { 0.38, 1.21 }, { 0.22, 1.00 } } })
hl.curve("emphasizedDecel", { type = "bezier", points = { { 0.05, 0.7 }, { 0.1, 1 } } })
hl.curve("emphasizedAccel", { type = "bezier", points = { { 0.3, 0 }, { 0.8, 0.15 } } })
hl.curve("standardDecel", { type = "bezier", points = { { 0, 0 }, { 0, 1 } } })
hl.curve("menu_decel", { type = "bezier", points = { { 0.1, 1 }, { 0, 1 } } })
hl.curve("menu_accel", { type = "bezier", points = { { 0.52, 0.03 }, { 0.72, 0.08 } } })
hl.curve("stall", { type = "bezier", points = { { 1, -0.1 }, { 0.7, 0.85 } } })
hl.curve("specialWorkSwitch", { type = "bezier", points = { { 0.05, 0.7 }, { 0.1, 1 } } })
hl.curve("standard", { type = "bezier", points = { { 0.2, 0 }, { 0, 1 } } })

hl.config({
	animations = {
		enabled = true,
		workspace_wraparound = true,
	},
})

-- Windows
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3, bezier = "emphasizedDecel", style = "popin 80%" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 3, bezier = "emphasizedDecel" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2, bezier = "emphasizedDecel", style = "popin 90%" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 2, bezier = "emphasizedDecel" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3, bezier = "emphasizedDecel", style = "slide" })
hl.animation({ leaf = "border", enabled = true, speed = 10, bezier = "emphasizedDecel" })

-- Layers
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.7, bezier = "emphasizedDecel", style = "popin 93%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 2.4, bezier = "menu_accel", style = "popin 94%" })

-- Fade
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 0.5, bezier = "menu_decel" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 2.7, bezier = "stall" })

-- Workspaces
hl.animation({ leaf = "workspaces", enabled = true, speed = 7, bezier = "menu_decel", style = "slide" })
hl.animation({
	leaf = "specialWorkspaceIn",
	enabled = true,
	speed = 2.8,
	bezier = "emphasizedDecel",
	style = "slidevert",
})
hl.animation({
	leaf = "specialWorkspaceOut",
	enabled = true,
	speed = 1.2,
	bezier = "emphasizedAccel",
	style = "slidevert",
})

-- ╶ Gestures (touchpad) ───────────────────────────────────────────────────────

-- Which gestures are set, here and in your files: Settings → Gestures (loaded at
-- the end) frees the ones it replaces, and freeing one that isn't there is an error.
ANO_GESTURES = {}
do
	local set = hl.gesture
	hl.gesture = function(g)
		if type(g) == "table" and not g.mods then
			ANO_GESTURES[tostring(g.fingers) .. " " .. tostring(g.direction)] = g.action ~= "unset" or nil
		end
		return set(g)
	end
end

hl.gesture({ fingers = 3, direction = "swipe", action = "move" })
hl.gesture({ fingers = 3, direction = "pinch", action = "float" })
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
-- The Lua API has no "dispatcher" gesture action: dispatch from a function.
hl.gesture({
	fingers = 4,
	direction = "up",
	action = function() -- Overview
		hl.dispatch(hl.dsp.exec_cmd("qs -c ano ipc call anoview open"))
	end,
})
hl.gesture({
	fingers = 4,
	direction = "down",
	action = function() -- Close the overview
		hl.dispatch(hl.dsp.exec_cmd("qs -c ano ipc call anoview close"))
	end,
})

hl.config({
	gestures = {
		workspace_swipe_distance = 700,
		workspace_swipe_cancel_ratio = 0.2,
		workspace_swipe_min_speed_to_force = 5,
		workspace_swipe_direction_lock = true,
		workspace_swipe_direction_lock_threshold = 10,
		workspace_swipe_create_new = true,
	},
})

-- ╶ Plugins ───────────────────────────────────────────────────────────────────

-- Per the wiki, plugin config values go through hl.config({ plugin = {...} }).
-- Each block is guarded with `if hl.plugin.<name> ~= nil` so Hyprland does not
-- error when the plugin has not been loaded yet (hyprpm reload runs at startup).

if hl.plugin and hl.plugin.dynamic_cursors then
	hl.config({
		plugin = {
			dynamic_cursors = {
				enabled = true,
				mode = "rotate",
				shake = {
					enabled = true,
					ipc = true,
				},
				hyprcursor = {
					enabled = true,
				},
			},
		},
	})
end

if hl.plugin and hl.plugin.scrolloverview then
	hl.plugin.scrolloverview.configure({
		gesture_distance = 300, -- how far is the "max" for the gesture
		scale = 0.6, -- preferred overview scale
		workspace_gap = 80,
		wallpaper = 0, -- 0: global only, 1: per-workspace only, 2: both
		blur = false, -- blur only the main overview wallpaper

		shadow = {
			enabled = true,
			range = 50,
			render_power = 3,
			color = "rgba(00000027)", -- the window shadow's colour (decoration.shadow)
		},
	})
end

if hl.plugin and hl.plugin.hyprexpo then
	hl.config({
		plugin = {
			hyprexpo = {
				columns = 3,
				gap_size = 5,
				bg_col = "rgb(111111)",
				workspace_method = "first 1",
				enable_gesture = false,
				gesture_distance = 300,
				gesture_positive = false,
			},
		},
	})
end

if hl.plugin and hl.plugin.hyprgrass then
	hl.config({
		plugin = {
			hyprgrass = {
				-- The default sensitivity is probably too low on tablet screens,
				-- I recommend turning it up to 4.0
				sensitivity = 3.0,

				-- in milliseconds
				long_press_delay = 400,

				-- resize windows by long-pressing on window borders and gaps.
				-- If general:resize_on_border is enabled, general:extend_border_grab_area is
				-- used for floating windows
				resize_on_border_long_press = true,

				-- in pixels, the distance from the edge that is considered an edge
				edge_margin = 10,
			},
		},
		gestures = {
			workspace_swipe_touch = true,
			workspace_swipe_cancel_ratio = 0.15,
		},
	})
  hl.plugin.hyprgrass.bind {
    pattern = {kind = "pinch", fingers = 3, direction = "pinchin"},
    action = hl.dsp.window.float({ action = "set" }),
  }
  hl.plugin.hyprgrass.bind {
    pattern = {kind = "pinch", fingers = 3, direction = "pinchout"},
    action = hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set" }), -- mode: maximized | fullscreen and action: set | unset | toggle
  }
  if hl.plugin.scrolloverview then
    hl.plugin.hyprgrass.gesture {
      pattern = {kind = "swipe", fingers = 3, direction = "down"},
      action = hl.plugin.scrolloverview.overview("on"),
    }
  end
end

-- ╶ Colors (Appearance theme will override at runtime) ────────────────────────

hl.config({
	general = {
		col = {
			active_border = "rgb(cdd6f4)",
			inactive_border = "rgba(595959aa)",
		},
	},
})

-- ╶ Window + layer rules ──────────────────────────────────────────────────────
-- See https://wiki.hypr.land/Configuring/Basics/Window-Rules/

-- File-picker dialogs — center + float
local fileDialogTitles = {
	"^(Open File)(.*)$",
	"^(Select a File)(.*)$",
	"^(Open Folder)(.*)$",
	"^(Save As)(.*)$",
	"^(Choose Files)$",
	"^(File Upload)(.*)$",
	"^(.*)(wants to save)$",
	"^(.*)(wants to open)$",
}
for _, t in ipairs(fileDialogTitles) do
	hl.window_rule({ match = { title = t }, float = true, center = true })
end

-- System utilities (each picks float / size / center to taste)
hl.window_rule({
	match = { class = "^(pavucontrol)$" },
	float = true,
	size = "(monitor_w*.45) (monitor_h*.45)",
	center = true,
})
hl.window_rule({
	match = { class = "^(org.pulseaudio.pavucontrol)$" },
	float = true,
	size = "(monitor_w*.45) (monitor_h*.45)",
	center = true,
})
hl.window_rule({ match = { class = "^(blueman-manager)$" }, float = true, opacity = "0.80 0.70" })
hl.window_rule({
	match = { class = "^(nm-connection-editor)$" },
	float = true,
	size = "(monitor_w*.45) (monitor_h*.45)",
	center = true,
})
hl.window_rule({ match = { class = "^(nm-applet)$" }, float = true })
hl.window_rule({ match = { title = "^(btop)$" }, float = true })
hl.window_rule({
	match = { class = "^(nwg-look)$" },
	float = true,
	size = "50% 60%",
	center = true,
	opacity = "0.80 0.80",
})
hl.window_rule({ match = { class = "^(qt5ct|qt6ct)$" }, float = true, opacity = "0.80 0.80" })
hl.window_rule({ match = { class = "^(stacer)$" }, float = true, center = true })

-- kitty running nmtui
hl.window_rule({ match = { class = "kitty", title = "nmtui" }, float = true, size = "60% 70%", center = true })

-- AnoShell's standalone Settings (its own app id and icon)
hl.window_rule({ match = { class = "^(anoshell-settings)$" }, float = true, center = true })

-- GNOME Settings
hl.window_rule({ match = { class = [[org\.gnome\.Settings]] }, float = true, size = "70% 80%", center = true })

-- yad icon browser (pavucontrol has its own rule above: one size, centred)
hl.window_rule({
	match = { class = [[^yad-icon-browser$]] },
	float = true,
	size = "60% 70%",
	center = true,
})

-- Authentication agents
hl.window_rule({
	match = { class = "^(org.kde.polkit-kde-authentication-agent-1)$" },
	float = true,
	opacity = "0.80 0.70",
})
hl.window_rule({
	match = { class = "^(polkit-gnome-authentication-agent-1)$" },
	float = true,
	opacity = "0.80 0.70",
})

-- Allow tearing for games that ask for it
hl.window_rule({ match = { class = "^(cs2)$" }, immediate = true })
hl.window_rule({ match = { class = "^(steam_app_.*)$" }, immediate = true })

-- Picture-in-Picture
hl.window_rule({ match = { title = "^(Picture-in-Picture)$" }, float = true, pin = true, size = "25% 25%" })
hl.window_rule({ match = { title = "^(Picture in picture)$" }, float = true, pin = true, size = "25% 25%" })

-- Misc — XDG portals
hl.window_rule({ match = { class = "^(xdg-desktop-portal-gtk)$" }, float = true })
hl.window_rule({ match = { class = "^(org.freedesktop.impl.portal.desktop.gtk)$" }, float = true })

-- QuickShell layer rules — blur + entry animation for every Ano layer surface.
-- NOTE: the QML surfaces use WlrLayershell.namespace = "quickshell:*" (e.g.
-- "quickshell:sidebarRight", "quickshell:bar:0"), so the match patterns must
-- target that prefix. The old "ano.*" patterns matched nothing, so no surface
-- was ever blurred.
hl.layer_rule({ match = { namespace = "^quickshell.*" }, blur = true })
-- blur_popups: hover popups are layer-surface popups; decoration:blur:popups
-- only blurs window popups, so this is needed to blur them.
hl.layer_rule({ match = { namespace = "^quickshell.*" }, blur_popups = true })
hl.layer_rule({ match = { namespace = "^quickshell.*" }, ignore_alpha = 0.1 })
-- The connected-corner frame (AnoScreen) is a full-screen, click-through,
-- almost-entirely-transparent decorative layer: it paints only the rounded
-- screen corners, the frame band, and the surfaces fused into them. Blurring the
-- whole layer produces a misplaced blur strip across the screen, and the
-- `ignorealpha = 0.1` rule above would additionally blur the soft alpha gradient
-- of its elevation shadow — a dark halo around every edge. Exclude it from the
-- rule blur. Its blur comes from the shaped ext-background-effect region
-- instead, and Hyprland gates that by ignore_alpha too, so this must be 0
-- (the same rule the shell applies at runtime; a `hyprctl reload` drops that).
hl.layer_rule({ match = { namespace = "^quickshell:anoScreen$" }, blur = false })
hl.layer_rule({ match = { namespace = "^quickshell:anoScreen$" }, ignore_alpha = 0 })
-- The pill's window is a fixed envelope larger than the pill (so it animates
-- without resizing): blur only where it actually paints.
hl.layer_rule({ match = { namespace = "^quickshell:anospot$" }, ignore_alpha = 0.3 })
-- No compositor blur on shell layers that are opaque cards or draw their own
-- shapes: the blur can't be seen there, yet every animated frame paid for it
-- (3 passes). Measured on an iGPU: control panel open/close went from p90
-- 33 ms per frame (half rate) to 17 ms with its layer unblurred. Translucent
-- surfaces (bar, sidebars, dock, pill) keep their blur.
hl.layer_rule({ match = { namespace = "^quickshell:(controlPanel|networkOrbit|media|hud|weather|calendar|cheatsheet|wallpaper|clipboard|search|settings|osd|altSwitcher|taskview|anoview|session|lock|lockShot|lockEditor|recordingOsd|familyTransition|greeter|infiniteDesktopNotice|frameExclusion|freeze|anospot:(edgePicker|peek|wspreview|stash))$" }, blur = false })
-- Notification cards request their own rounded blur (BackgroundEffect.blurRegion);
-- the rectangular rule blur would show as a square halo around them.
hl.layer_rule({ match = { namespace = "^quickshell:notifPopup$" }, blur = false })
-- Polkit prompt with polkit.blur off: dimmed only.
hl.layer_rule({ match = { namespace = "^quickshell:polkitPlain$" }, blur = false })
hl.layer_rule({ match = { namespace = "^quickshell.*" }, xray = false })
hl.layer_rule({ match = { namespace = "^quickshell.*" }, animation = "popin 93%" })
-- Shell surfaces that animate themselves (slides, springs, fades): no compositor
-- map/unmap animation on top, or two animations fight on every open and close.
hl.layer_rule({ match = { namespace = "^quickshell:(sidebarLeft|sidebarRight|anospot|anospot:.*|osd|notifPopup|search|clipboard|controlPanel|media|session|settings|weather|anoview|wallpaper|bar:.*|dock|anoScreen|altSwitcher|taskview|networkOrbit|customize|displayConfirm|polkit|polkitPlain|screenshot|familyTransition|greeter|infiniteDesktopNotice|background|wallpaperDim|corner:.*|frameExclusion|topLayer|lock|lockShot|lockEditor)$" }, no_anim = true })
-- rofi: its rounded corners are alpha 0, and one launcher theme is deliberately
-- black/10% (alpha 0.1). 0.05 blurs that theme and still skips the corners.
hl.layer_rule({ match = { namespace = "rofi" }, blur = true, ignore_alpha = 0.05 })

-- Bar — no entry animation, keep the blur
hl.layer_rule({ match = { namespace = "^quickshell:bar.*" }, no_anim = true })
hl.layer_rule({ match = { namespace = "^quickshell:bar.*" }, blur = true })

-- ╶ Keybinds ──────────────────────────────────────────────────────────────────
-- AnoShell's shared binds, the same chords on every compositor, are anod's
-- file ~/.config/hypr/ano-managed-binds.lua (Settings → Keybinds; the
-- installer seeds it, anod writes it on first start), loaded at the end of
-- this file. Your own: anoshell/compositors/hyprland/keybinds.lua, loaded after it. Only Hyprland's extras stay here,
-- on chords the shared set leaves free. See https://wiki.hypr.land/Configuring/Basics/Binds/

-- Caps Lock / Num Lock OSD and the lock screen's Caps Lock warning: the shell
-- reads the new state from the main keyboard after the key is released.
hl.bind("Caps_Lock", hl.dsp.global("quickshell:lockKeys"), { release = true, locked = true, non_consuming = true })
hl.bind("Num_Lock", hl.dsp.global("quickshell:lockKeys"), { release = true, locked = true, non_consuming = true })
hl.bind(MAIN_MOD .. " + ALT + SPACE", hl.dsp.window.float({ action = "toggle" }))
hl.bind(MAIN_MOD .. " + apostrophe", function() -- only dwindle knows splitratio
	local ws = hl.get_active_special_workspace() or hl.get_active_workspace()
	if ws and ws.tiled_layout == "dwindle" then hl.dispatch(hl.dsp.layout("splitratio +0.1")) end
end, { repeating = true })
hl.bind(MAIN_MOD .. " + P", hl.dsp.exec_cmd(if_installed("celluloid")))
-- pypr (scratchpads, minimize, lost windows)
hl.bind(MAIN_MOD .. " + SHIFT + minus", hl.dsp.exec_cmd(PYPR .. " toggle_special minimized"))
hl.bind("CTRL + " .. MAIN_MOD .. " + L", hl.dsp.exec_cmd(PYPR .. " lost_windows"))

-- ╶ Dynamic scrolling workspaces (modular) ────────────────────────────────────
-- Each entry turns a workspace into a 2D scrolling workspace (built-in
-- `scrolling` layout: horizontal column scroll + vertical intra-column stack).
-- Add rows to enable it on more workspaces; the shared column binds (Super+[ / ],
-- Super+R, Super+Ctrl+F) are layout-aware and act wherever it is used.
--   workspace = id (string);  direction = "right"|"left"|"down"|"up"
local SCROLLING_WORKSPACES = {
	{ workspace = "4", direction = "right" },
}

for _, ws in ipairs(SCROLLING_WORKSPACES) do
	hl.workspace_rule({ workspace = ws.workspace, layout = "scrolling" })
	hl.workspace_rule({ workspace = ws.workspace, layout_opts = { direction = ws.direction } })
end

-- ╶ AnoShell's managed settings (Settings → Displays, cursor, corners) ─────────
-- Written by anod; after the defaults so it wins. Missing until first written: pcall skips it.
pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/ano-managed.lua") -- ano displays and cursor
pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/ano-managed-binds.lua") -- anos keybinds (anos keybinds migrate --revert undoes this)

-- ╶ Your own additions ──────────────────────────────────────────────────────
-- $XDG_CONFIG_HOME/anoshell/compositors/hyprland/{env,execs,general,rules,
-- colors,keybinds}.lua (outside this checkout; the installer and anod create
-- each once from a commented template and never overwrite it). Last, so they
-- win over everything above, AnoShell's managed settings and shared binds
-- included: hl.unbind in keybinds.lua takes a shared chord back. Settings →
-- Keybinds is the way to change a shared bind (on every compositor); startup
-- apps for every compositor: Settings → Services → Autostart.
-- A missing file is skipped. A broken or unreadable one is reported (after the
-- others have loaded, so one mistake doesn't drop the rest): check with
-- `Hyprland --verify-config` after editing. require("name") in them loads
-- name.lua from that folder (the old require("Ano.…") paths are gone).
local ANO_USER = (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/anoshell/compositors/hyprland/"
package.path = ANO_USER .. "?.lua;" .. package.path
local ano_user_errors = {}
for _, name in ipairs({ "env", "execs", "general", "rules", "colors", "keybinds" }) do
	local path = ANO_USER .. name .. ".lua"
	-- io.open's third result is errno: 2 (ENOENT) is a missing file, skipped.
	-- (Sandboxes without io.open, like the keybind importer, just try loadfile.)
	local f, open_err, code = nil, nil, nil
	if io and io.open then
		f, open_err, code = io.open(path)
	end
	if f then
		f:close()
	end
	if f or not (io and io.open) then
		local chunk, err = loadfile(path)
		if chunk then
			local ok, run_err = pcall(chunk)
			if not ok then
				table.insert(ano_user_errors, tostring(run_err))
			end
		elseif f then
			table.insert(ano_user_errors, err) -- a syntax error
		end
	elseif code ~= 2 then
		table.insert(ano_user_errors, open_err) -- unreadable
	end
end

-- ╶ Touchpad gestures set in Settings → Gestures ─────────────────────────────
-- Written by anod; after your files, so one set there takes the place of the
-- same gesture here or in them.
pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/ano-managed-gestures.lua")

if #ano_user_errors > 0 then
	error(table.concat(ano_user_errors, "\n"), 0)
end
