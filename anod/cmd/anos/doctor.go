package main

import (
	"bytes"
	"debug/elf"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"

	"ano/anod/internal/ai/acp"
	"ano/anod/internal/ai/sandbox"
	"ano/anod/internal/config"
	"ano/anod/internal/desktoptheme"
	"ano/anod/internal/game"
	"ano/anod/internal/gpu"
	"ano/anod/internal/ipc"
	"ano/anod/internal/keybinds"
	"ano/anod/internal/overrides"
	"ano/anod/internal/shelllog"
	"ano/anod/internal/supervisor"
)

// feature: binaries the shell spawns for it, checked when When is true.
type feature struct {
	Name string
	When string // config bool path that enables it, or path=value for a string (a|b: any of them); "" = always on
	Bins []string
}

// Built from the binaries the shell actually spawns (grep of modules/ services/ scripts/).
var features = []feature{
	{"notifications from scripts", "", []string{"notify-send"}},
	{"network panel (ip: which wired/tether link carries traffic)", "", []string{"nmcli", "ip"}},
	{"watchers (nmcli monitor, wlsunset, cava, udevadm) end with the shell", "", []string{"setpriv"}},
	{"clipboard history", "", []string{"cliphist", "wl-copy"}},
	{"wallpaper + dynamic colours", "", []string{"awww", "matugen"}},
	{"Theme studio (schemes from your own colours)", "", []string{"matugen"}},
	{"launcher calculator", "search.plugins.calculator.enable", []string{"qalc"}},
	{"launcher package search", "search.plugins.packages.enable", []string{"paru|yay"}},
	{"translator (else AI fallback)", "", []string{"trans"}},
	{"AI sidebar pi engine, chat and work (optional; anod also finds ~/.local/bin/pi; log in with pi auth)", "", []string{"pi"}},
	{"screen recording", "", []string{"gpu-screen-recorder|wl-screenrec|wf-recorder"}},
	{"recording extras (finish thumbnail, discard to trash, system + mic mix)", "", []string{"ffmpeg", "gio", "pactl"}},
	{"Broadsheet desktop theme: the wallpaper printed in halftone (anod renders it)", "desktopTheme.id=broadsheet", []string{"ffmpeg"}},
	{"screenshots (Hyprland and other wlroots; niri uses its own)", "", []string{"grim", "slurp"}},
	{"text recognition (Super+Shift+X; language data: tesseract-data-*)", "", []string{"tesseract"}},
	{"picture search (Super+Shift+G; files: zenity, pasted images: wl-paste, image links: curl)", "", []string{"tesseract", "zenity", "wl-paste", "curl", "file"}},
	{"screenshot editor (Copy; Delete to the trash: gio or trash-cli)", "", []string{"wl-copy", "gio|trash-put"}},
	{"screenshot editor satty (optional; else the built-in one)", "screenshot.editor=satty", []string{"satty"}},
	{"screenshot editor swappy (optional; else the built-in one)", "screenshot.editor=swappy", []string{"swappy"}},
	{"scratchpad (copy, failed-command notices)", "scratchpad.enable", []string{"wl-copy", "notify-send"}},
	{"dropdown terminal (Super+Shift+T; a terminal that sets its window class)", "", []string{"kitty|foot|alacritty|ghostty|wezterm"}},
	{"brightness", "", []string{"brightnessctl"}},
	{"brightness of external monitors (DDC/CI)", "", []string{"ddcutil"}},
	{"colour scripts and terminal colours (pkill recolours running kitty/Ghostty)", "", []string{"jq", "pkill"}},
	{"lyrics (LRCLIB / NetEase lookups, local .lrc files)", "lyrics.enable", []string{"curl", "find"}},
	{"audio spectrum", "", []string{"cava"}},
	{"volume bar module and audio device pickers", "", []string{"pipewire", "wireplumber"}},
	{"sound effects and battery sounds", "sounds.battery|sounds.login|sounds.notifications|sounds.panels|sounds.alerts", []string{"pw-play"}},
	{"startup applications (anod; else setsid)", "", []string{"systemd-run|setsid"}},
	{"alarm and timer sound (Clock panel)", "clock.alarmSound", []string{"pw-play"}},
	{"weather", "bar.weather.enable", []string{"curl"}},
	{"public holidays", "calendar.holidays.enable", []string{"curl"}},
	{"calendar sync", "calendar.externalSync.enable", []string{"curl"}},
	{"VPN (NetBird)", "vpn.enable", []string{"netbird"}},
	{"KDE Connect (kdeconnectd must be running; file picker: zenity)", "kdeConnect.enable", []string{"kdeconnectd", "busctl", "gdbus", "setpriv"}},
	{"lock screen fingerprint (also needs an enrolled print: fprintd-enroll)", "lock.fingerprint.enable", []string{"fprintd-list"}},
	{"device event pills: USB", "deviceEvents.usb", []string{"udevadm", "setpriv"}},
	{"music recognition", "musicRecognition.enable", []string{"songrec", "pw-record", "notify-send", "wl-copy"}},
	{"package updates (bar module updates)", "updates.enable", []string{"checkupdates"}},
	{"AnoShell updates (Settings → Updates, anos update; new-version notice)", "updates.autoCheck", []string{"git", "notify-send"}},
	{"EasyEffects quick toggle and presets", "audio.easyEffects.enable", []string{"easyeffects"}},
	{"game mode (and performance mode during games)", "gameMode.enable", []string{"gamemoded", "dbus-monitor", "busctl"}},
	{"night light (Hyprland: hyprsunset; elsewhere: wlsunset)", "nightLight.enable", []string{nightLightTool()}},
	{"location by IP address (automatic, when GeoClue gives nothing; GeoClue itself is the geoclue package)", "location.enable", []string{"curl"}},
	{"location from nearby Wi-Fi (beaconDB, before the IP address)", "location.wifi", []string{"nmcli", "jq", "curl"}},
	{"corner revolver: Lock (loginctl, systemd-logind)", "revolver.enable", []string{"loginctl"}},
	{"desktop pet sounds", "pet.sound", []string{"pw-play"}},
	{"terminal looks (a supported terminal: kitty, foot, Ghostty or Alacritty)", "terminal.enable", []string{"jq", "kitty|foot|ghostty|alacritty"}},
	{"terminal font list (fixed-width families)", "terminal.enable", []string{"fc-list"}},
	{"prompt styles (git branch in Segments; Starship draws them when installed)", "terminal.prompt=segments|terminal.prompt=minimal", []string{"jq", "git"}},
	// Scrolling rules go through anod's managed file (+ hyprctl eval / niri's reload / mango's socket); the infinite
	// desktop moves windows over the same IPC (sway: swaymsg). labwc and Umbriel can't: Settings says so.
	{"scrolling workspaces and the infinite desktop (the compositor's own IPC)", "", []string{"hyprctl|niri|swaymsg|mango"}},
	{"disk use of / (sidebar system section, Bubble Monitor, system piece; the Bubble Monitor's processes need anod)", "", []string{"df"}},
	{"Bioma organism pieces (weather: curl; media band: cava; disks: df)", "pieces.enable", []string{"curl", "cava", "df"}},
	{"palette piece (copy) and world clock piece (zone offsets)", "pieces.enable", []string{"wl-copy", "date"}},
	{"opening files and folders (downloads, drives)", "", []string{"xdg-open"}},
	{"actions: open-file/URL and shell-command steps", "", []string{"xdg-open", "sh"}},
	{"Qt apps in the palette (the qt6ct platform theme; kvantum for appearance.theme.qt \"kvantum\")", "", []string{"qt6ct"}},
	{"power profile restore", "powerProfiles.restoreOnStart", []string{"powerprofilesctl"}},
	{"anime reader playback", "reader.enable", []string{"mpv"}},
	{"keybinds: cheatsheet and migration (reads Lua configs)", "", []string{"lua"}},
	{"apps in their own session (else systemd-run)", "", []string{"setsid"}},
	{"password prompt (polkit) details", "polkit.enable", []string{"pkaction", "pgrep", "ps"}},
	{"removable drives (bar module drives)", "", []string{"udisksctl", "lsblk", "udevadm"}},
	{"lock screen: locking on loginctl lock-session", "lock.locker=shell", []string{"gdbus"}},
	{"launcher plugin clipboard history (bundled)", "", []string{"cliphist"}},
	{"launcher plugin files (bundled)", "", []string{"fd"}},
	{"launcher plugins kaomoji, unicode, keybinds (bundled; copy)", "", []string{"wl-copy"}},
	{"screen-share picker (Hyprland; region: slurp; fallback: hyprland-share-picker)", "sharePicker.enable", []string{"hyprland-share-picker", "slurp"}},
}

// Other wallpaper rotators fight anod/awww over the wallpaper.
var rotators = []string{"awww_randomize", "swww_randomize", "wpaperd", "variety", "waypaper"}

type check struct {
	Level string `json:"level"` // ok | info | warn | fail
	Name  string `json:"name"`
	Msg   string `json:"message"`
}

func doctor(args []string) int {
	systemctlTimeout = 2 * time.Second // a report, not a start decision
	fs := flag.NewFlagSet("doctor", flag.ExitOnError)
	asJSON := fs.Bool("json", false, "machine-readable output")
	fs.Parse(args)
	checks := runChecks()
	failed := false
	for _, c := range checks {
		failed = failed || c.Level == "fail"
	}
	if *asJSON {
		b, _ := json.MarshalIndent(checks, "", "  ")
		fmt.Println(string(b))
	} else {
		for _, c := range checks {
			fmt.Printf("%-4s  %-28s %s\n", strings.ToUpper(c.Level), c.Name, c.Msg)
		}
	}
	if failed {
		return 1
	}
	return 0
}

// anyBool: one of the |-separated bool paths is true.
func anyBool(m map[string]any, paths string) bool {
	for _, p := range strings.Split(paths, "|") {
		if k, v, ok := strings.Cut(p, "="); ok {
			if config.String(m, k, "") == v {
				return true
			}
		} else if config.Bool(m, p, false) {
			return true
		}
	}
	return false
}

// have reports whether bin is on PATH ("a|b": either).
func have(bin string) bool {
	for _, b := range strings.Split(bin, "|") {
		if _, err := exec.LookPath(b); err == nil {
			return true
		}
	}
	return false
}

// otherBackend picks sway, mango, labwc or umbriel in CompositorService's
// order: the desktop name, then the session's own variables, SWAYSOCK last
// (sway exports it, and labwc LABWC_PID, to the activation environment, so a
// later session of another compositor can inherit them).
func otherBackend() (name, bin string) {
	label := map[string][2]string{
		"sway":    {"sway", "swaymsg"},    // tree and keyboard layouts
		"mango":   {"mango", ""},          // its socket; no binary needed
		"labwc":   {"labwc", "labwc"},     // labwc --exit
		"umbriel": {"umbriel", "umbriel"}, // umbriel subscribe / msg
	}
	pick := ""
	for _, d := range []string{"sway", "mango", "labwc", "umbriel"} {
		if desktopIs(d) {
			pick = d
			break
		}
	}
	switch {
	case pick != "":
	case os.Getenv("UMBRIEL_SOCKET") != "":
		pick = "umbriel"
	case os.Getenv("MANGO_INSTANCE_SIGNATURE") != "":
		pick = "mango"
	case os.Getenv("LABWC_PID") != "":
		pick = "labwc"
	case os.Getenv("SWAYSOCK") != "":
		pick = "sway"
	default:
		return "generic (experimental)", ""
	}
	return label[pick][0], label[pick][1]
}

// nightLightTool is the program services/NightLight.qml warms this session with.
func nightLightTool() string {
	if desktopIs("hyprland") {
		return "hyprsunset"
	}
	return "wlsunset"
}

// desktopIs reports whether XDG_CURRENT_DESKTOP (colon-separated) names d.
func desktopIs(d string) bool {
	for _, x := range strings.Split(strings.ToLower(os.Getenv("XDG_CURRENT_DESKTOP")), ":") {
		if x == d {
			return true
		}
	}
	return false
}

func runChecks() []check {
	var out []check
	add := func(level, name, format string, a ...any) {
		out = append(out, check{level, name, fmt.Sprintf(format, a...)})
	}

	// Compositor and the binaries the shell can't run without.
	comp, compBin := "generic (experimental)", ""
	switch {
	// Before Hyprland: umbriel nested in Hyprland passes HYPRLAND_INSTANCE_SIGNATURE on.
	case os.Getenv("UMBRIEL_SOCKET") != "" && desktopIs("umbriel"):
		comp, compBin = otherBackend()
	case os.Getenv("HYPRLAND_INSTANCE_SIGNATURE") != "":
		comp, compBin = "hyprland", "hyprctl"
	case os.Getenv("NIRI_SOCKET") != "":
		comp, compBin = "niri", "niri"
	default:
		comp, compBin = otherBackend()
	}
	add("info", "compositor", "%s", comp)
	for _, b := range []string{"qs", compBin} {
		if b == "" {
			continue
		}
		if have(b) {
			add("ok", "required: "+b, "found")
		} else {
			add("fail", "required: "+b, "not found in PATH")
		}
	}
	// The power menu asks logind's CanHibernate through busctl (modules/session/SessionScreen.qml).
	if have("busctl") {
		add("ok", "power menu: busctl", "found")
	} else {
		add("warn", "power menu: busctl", "not found: hibernate can't be offered in power menu packages")
	}

	// pi work mode in the AI sidebar needs AnoShell's approval extension (it ships with the shell).
	if gate := filepath.Join(config.ShellDir(), "ai", "pi", "anoshell-approvals.ts"); fileExists(gate) {
		add("ok", "AI sidebar: pi work mode approvals", "%s", gate)
	} else {
		add("warn", "AI sidebar: pi work mode approvals", "%s is missing: pi work chats refuse to run (chat mode still works)", gate)
	}

	// Fonts of the lock screens, desktop themes and launcher faces ported from dhrruvsharma that their
	// packages can't bundle.
	for _, f := range lockFonts {
		out = append(out, fontCheck(f[0], f[1]))
	}
	for _, g := range lockFontSets {
		out = append(out, fontSetCheck(g.name, g.families))
	}

	// Shell and daemon.
	if res, err := shellCall("compositor", "status"); err == nil {
		var cs struct {
			Backend      string
			Experimental bool
		}
		json.Unmarshal([]byte(res), &cs)
		if cs.Experimental {
			add("ok", "shell", "running, backend %s (experimental: some features may be missing)", cs.Backend)
		} else {
			add("ok", "shell", "running, backend %s", cs.Backend)
		}
	} else {
		add("warn", "shell", "not running (%v)", err)
	}
	if r, err := shelllog.Errors(0); err == nil && r.Total > 0 {
		add("warn", "shell errors", "%d QML warning(s)/error(s) since the shell started (%d distinct, %d errors): see Settings → Home → Errors or %s",
			r.Total, len(r.Entries)+r.Dropped, r.Errors, r.Log)
	}
	sock := ipc.DefaultSocketPath()
	anodSupervising := false
	if st, ok := anodStatus(); ok && st.Supervisor != nil {
		anodSupervising = true
	}
	if res, err := ipc.Call(sock, "version", nil); err == nil {
		add("ok", "anod", "running at %s %s", sock, res)
		out = append(out, aiDaemonChecks(func(method string) (json.RawMessage, error) {
			return ipc.CallTimeout(sock, method, nil, 5*time.Second)
		})...)
	} else if strings.Contains(err.Error(), ipc.CodeVersion) {
		add("fail", "anod", "%v", err)
	} else {
		add("warn", "anod", "not running (%s): daemon features unavailable", sock)
	}
	out = append(out, serviceCheck(anodSupervising)...)
	if st, err := openHistory().stats(); err == nil && st.Enable {
		if st.Error != "" {
			add("warn", "notification history", "can't write %s: %s (notifications.history.path)", st.Dir, st.Error)
		} else {
			add("ok", "notification history", "%d kept in %s", st.Count, st.Dir)
		}
	}

	// Game progress: read directly, since Store.Load would move a corrupt file aside.
	stateHome := os.Getenv("XDG_STATE_HOME")
	if stateHome == "" {
		home, _ := os.UserHomeDir()
		stateHome = filepath.Join(home, ".local", "state")
	}
	gamePath := filepath.Join(stateHome, "anoshell", "game.json")
	if b, err := os.ReadFile(gamePath); errors.Is(err, os.ErrNotExist) {
		add("warn", "game", "no progress yet (%s)", gamePath)
	} else if err != nil {
		add("warn", "game", "can't read %s: %v", gamePath, err)
	} else if gs := (game.State{}); json.Unmarshal(b, &gs) != nil {
		add("warn", "game", "%s is corrupt (anod starts over from game.json.bak)", gamePath)
	} else {
		add("ok", "game", "level %d, %d XP", game.LevelFor(gs.XP), gs.XP)
	}

	// Config.
	eff := map[string]any{}
	if s, err := config.LoadSchema(); err != nil {
		add("fail", "config schema", "%v", err)
	} else if user, err := config.Load(config.UserPath()); err != nil {
		add("fail", "config", "%s: %v", config.UserPath(), err)
	} else {
		var errs, unknown []string
		for _, is := range s.Validate(user) {
			if is.Level == "error" {
				errs = append(errs, is.Key+" ("+is.Msg+")")
			} else {
				unknown = append(unknown, is.Key)
			}
		}
		switch {
		case len(errs) > 0:
			add("fail", "config", "%s", strings.Join(errs, "; "))
		case len(unknown) > 0:
			add("warn", "config", "unknown keys: %s (anos config migrate --prune-unknown)", strings.Join(unknown, ", "))
		case !fileExists(config.UserPath()):
			add("ok", "config", "%s not written yet (defaults)", config.UserPath())
		default:
			add("ok", "config", "%s valid", config.UserPath())
		}
		if bundled, err := config.Load(config.BundledPath()); err == nil {
			eff = config.Merge(bundled, user)
		} else {
			eff = user
		}
	}

	// The desktop theme (desktopTheme.id): its package, and what of its window
	// styling this compositor takes (anod's managed file; docs/compositors.md).
	if p, err := desktoptheme.Active(eff, desktoptheme.Dirs()); err != nil {
		add("warn", "desktop theme", "%v: no theme", err)
	} else if p != nil {
		windows := map[string]string{"hyprland": "glow, shadows, dimming and borders", "niri": "glow and borders (niri can't dim)",
			"sway": "border colours", "mango": "shadow, dimming and border colours",
			"umbriel": "border colours and shadow (runtime overrides)"}[comp]
		if windows == "" {
			windows = "none on this compositor"
		}
		if p.WindowErr != nil {
			windows = p.WindowErr.Error()
		}
		add("ok", "desktop theme", "%s (%s); window styling: %s", p.Name, p.Dir, windows)
	}

	// Optional dependencies of enabled features.
	for _, f := range features {
		if f.When != "" && !anyBool(eff, f.When) {
			continue
		}
		var missing []string
		for _, b := range f.Bins {
			if !have(b) {
				missing = append(missing, b)
			}
		}
		if len(missing) > 0 {
			add("warn", "optional: "+f.Name, "missing %s", strings.Join(missing, ", "))
		}
	}

	out = append(out, sessionChecks(comp, config.Bool(eff, "polkit.enable", true))...)

	// The AI sidebar's own harnesses (ACP agents): each configured one's program,
	// then the presets found on PATH.
	hv, _ := config.Get(eff, "ai.harnesses")
	harnesses := acp.ParseAgents(hv)
	for _, a := range harnesses {
		if have(a.Argv[0]) {
			add("ok", "AI sidebar agent: "+a.Name, "%s found", a.Argv[0])
		} else {
			add("warn", "AI sidebar agent: "+a.Name, "%s not found: its chats can't start (fix its command in Settings → Services → AI: your agents)", a.Argv[0])
		}
	}
	var onPath []string
	for _, a := range acp.Available(harnesses)[len(harnesses):] {
		onPath = append(onPath, a.Name+" ("+strings.Join(a.Argv, " ")+")")
	}
	if len(onPath) > 0 {
		add("info", "AI sidebar agents on PATH", "%s", strings.Join(onPath, ", "))
	} else if len(harnesses) == 0 {
		add("info", "AI sidebar agents", "none set up or found (optional: claude-code-acp, gemini, codex-acp, opencode)")
	}

	// The AI sidebar's security wall (ai.protection "wall"): bwrap present and able to start a
	// sandbox here (`bwrap --ro-bind / / true`; no agent, no network), and the kernel's Landlock ABI.
	if err := sandbox.Available(); err == nil {
		add("ok", "AI sidebar: security wall (bubblewrap)", "bwrap works; Landlock ABI %d (needs %d; %d+ also blocks path sockets without a walk of home)", sandbox.ABI(), sandbox.MinABI, sandbox.ResolveUnixABI)
		if bin, err := anodPath(); err == nil && !staticELF(bin) {
			add("warn", "AI sidebar: security wall helper", "%s is dynamically linked: anod runs itself inside the sandbox as its Landlock helper; rebuild it with CGO_ENABLED=0 (install.sh does)", bin)
		}
	} else if config.String(eff, "ai.protection", "net") == "wall" {
		add("warn", "AI sidebar: security wall (bubblewrap)", "%s Work chats set to the wall refuse to run.", strings.TrimPrefix(err.Error(), sandbox.Unavailable))
	} else {
		add("info", "AI sidebar: security wall (bubblewrap)", "optional, unavailable: %s", strings.TrimPrefix(err.Error(), sandbox.Unavailable))
	}

	// GPU figures: AMD and Intel come from sysfs and /proc; NVIDIA needs nvidia-smi.
	for _, c := range (&gpu.Sampler{}).Cards(time.Now()) {
		switch {
		case c.Vendor == "NVIDIA" && !have("nvidia-smi"):
			add("warn", "GPU figures", "%s: no figures (install nvidia-utils for nvidia-smi)", c.Name)
		case c.Shown:
			add("ok", "GPU figures", "%s (%s)", c.Name, c.Driver)
		}
	}

	// Screen-share picker: the portal only runs it once xdph.conf names it.
	if comp == "hyprland" && config.Bool(eff, "sharePicker.enable", true) {
		switch st, cur := xdphPickerStatus(xdphConfPath(), defaultPickerPath()); st {
		case "ano":
			add("ok", "screen-share picker", "xdph.conf uses %s", cur)
		case "other":
			add("info", "screen-share picker", "xdph.conf uses another picker (%s); Settings → Services → Screen sharing sets AnoShell's", cur)
		default:
			add("info", "screen-share picker", "not set in xdph.conf (stock picker); Settings → Services → Screen sharing, or anos share-pick install")
		}
	}

	// Text recognition: the language data screenshot.ocrLanguages names.
	if have("tesseract") {
		if missing := missingOcrLanguages(eff); len(missing) > 0 {
			add("warn", "optional: text recognition", "no tesseract data for %s (install tesseract-data-%s)", strings.Join(missing, ", "), strings.Join(missing, ", tesseract-data-"))
		}
	}

	// Palette cursor/icon themes: drawn only once one is chosen.
	if strings.HasPrefix(config.String(eff, "cursor.theme", ""), "anoshell-") || strings.HasPrefix(config.String(eff, "icons.theme", ""), "anoshell-") {
		var missing []string
		for _, b := range []string{"rsvg-convert", "magick"} {
			if !have(b) {
				missing = append(missing, b)
			}
		}
		if len(missing) > 0 {
			add("warn", "palette cursors/icons", "missing %s (librsvg, imagemagick)", strings.Join(missing, ", "))
		}
	}

	// Reader: its backend lives in anod; a source on the Python fallback needs the interpreter.
	if config.Bool(eff, "reader.enable", false) {
		if res, err := ipc.Call(sock, "reader.status", nil); err == nil {
			var st struct {
				Error string `json:"error"`
			}
			json.Unmarshal(res, &st)
			if st.Error != "" {
				add("warn", "reader", "%s", st.Error)
			} else {
				add("ok", "reader", "backend available (starts when a panel opens)")
			}
		} else {
			add("warn", "reader", "needs anod, which is not running")
		}
		for _, id := range []string{"freewebnovel", "weebcentral", "allanime"} {
			if config.String(eff, "reader.providers."+id+".backend", "go") != "python" {
				continue
			}
			if py := config.String(eff, "reader.python", "python3"); !have(py) {
				add("warn", "reader: "+id, "set to the Python backend, but %s is not found", py)
			}
		}
	}

	// Last crash.
	if p := supervisor.QuickshellCrashReport(time.Time{}); p != "" {
		fi, _ := os.Stat(p)
		age := time.Since(fi.ModTime()).Round(time.Minute)
		level := "info"
		if age < 24*time.Hour {
			level = "warn"
		}
		add(level, "last crash", "%s (%s ago)", p, age)
	} else {
		add("ok", "last crash", "none recorded")
	}

	// The clock shows the system time: an unsynchronised clock drifts.
	if have("timedatectl") {
		if o, err := exec.Command("timedatectl", "show", "-p", "NTPSynchronized", "--value").Output(); err == nil {
			if strings.TrimSpace(string(o)) == "yes" {
				add("ok", "system clock", "synchronised")
			} else {
				add("warn", "system clock", "not synchronised, so the clock can drift — `sudo timedatectl set-ntp true` turns on systemd-timesyncd")
			}
		}
	}

	// Secret Service: AnoShell starts no keyring; apps (browsers, mail, Git
	// credential helpers) want one. oo7 is the suggested one.
	out = append(out, secretServiceCheck())
	if c, ok := jsHeapCheck(); ok {
		out = append(out, c)
	}

	out = append(out, overridesChecks(configHome(), config.ShellDir())...)
	// The session compositor's own checker over its config and your files.
	if comp := keybinds.SessionCompositor(); comp != "" {
		if ran, ok, msg := compCheck(comp, configHome(), 10*time.Second); ran && ok {
			add("ok", comp+" config check", "valid, with your additions")
		} else if ran {
			add("warn", comp+" config check", "%s (fix it: a broken file can keep the compositor from loading your config at the next login)", lastLines(msg, 3))
		}
	}

	// Competing wallpaper rotators.
	if found := runningMatching(rotators); len(found) > 0 {
		// anod applies and rotates wallpapers now: another rotator changes the
		// wallpaper behind its back (and can run twice).
		copies := len(rotatorPIDs())
		add("warn", "wallpaper rotator", "also running: %s (%d process(es)) — run `anos wallpaper migrate` to hand rotation to anod", strings.Join(found, ", "), copies)
	}
	return out
}

// runningMatching returns the rotator names that appear in a running command line.
func runningMatching(names []string) []string {
	seen := map[string]bool{}
	dirs, _ := filepath.Glob("/proc/[0-9]*/cmdline")
	self := fmt.Sprintf("/proc/%d/cmdline", os.Getpid())
	for _, p := range dirs {
		if p == self {
			continue
		}
		b, err := os.ReadFile(p)
		if err != nil || len(b) == 0 {
			continue
		}
		for _, n := range names {
			if cmdlineRuns(strings.Split(strings.TrimRight(string(b), "\x00"), "\x00"), n) {
				seen[n] = true
			}
		}
	}
	found := make([]string, 0, len(seen))
	for n := range seen {
		found = append(found, n)
	}
	sort.Strings(found)
	return found
}

// cmdlineRuns: the program (argv[0], or a script an interpreter runs) is
// name, or name followed by "_", "-" or "." (awww_randomize_multi.sh,
// polkit-gnome-authentication-agent-1); not "nvim ~/.config/mako/config".
func cmdlineRuns(argv []string, name string) bool {
	prog := []string{argv[0]}
	switch filepath.Base(argv[0]) {
	case "sh", "bash", "zsh", "dash", "fish", "python", "python3", "perl":
		for _, a := range argv[1:] {
			if !strings.HasPrefix(a, "-") {
				prog = append(prog, a)
				break
			}
		}
	}
	for _, p := range prog {
		b := filepath.Base(p)
		if b == name || strings.HasPrefix(b, name+"_") || strings.HasPrefix(b, name+"-") || strings.HasPrefix(b, name+".") {
			return true
		}
	}
	return false
}

func sortStrings(s []string) { sort.Strings(s) }

func fileExists(p string) bool { _, err := os.Stat(p); return err == nil }

var ocrLang = regexp.MustCompile(`^[A-Za-z_]+$`)

// missingOcrLanguages lists the screenshot.ocrLanguages (default eng) that
// `tesseract --list-langs` doesn't have.
func missingOcrLanguages(eff map[string]any) []string {
	want := []string{"eng"}
	if v, ok := config.Get(eff, "screenshot.ocrLanguages"); ok {
		if l, ok := v.([]any); ok && len(l) > 0 {
			want = want[:0]
			for _, x := range l {
				// The shell's own filter (Screenshot.qml): other entries are dropped.
				if s, ok := x.(string); ok && ocrLang.MatchString(s) {
					want = append(want, s)
				}
			}
		}
	}
	if len(want) == 0 {
		want = []string{"eng"} // what the shell falls back to
	}
	o, err := exec.Command("tesseract", "--list-langs").Output()
	if err != nil {
		return nil
	}
	installed := map[string]bool{}
	for i, line := range strings.Split(string(o), "\n") {
		if i > 0 { // the first line is a heading
			installed[strings.TrimSpace(line)] = true
		}
	}
	var missing []string
	for _, l := range want {
		if !installed[l] {
			missing = append(missing, l)
		}
	}
	return missing
}

// secretServiceCheck reports who answers org.freedesktop.secrets on the
// session bus: running, activatable on first use, or nobody.
func secretServiceCheck() check {
	const name = "secret service (keyring)"
	if !have("busctl") {
		return check{"info", name, "busctl not found; can't check"}
	}
	if o, err := exec.Command("busctl", "--user", "status", "--no-pager", "org.freedesktop.secrets").Output(); err == nil {
		for l := range strings.SplitSeq(string(o), "\n") {
			if c, ok := strings.CutPrefix(l, "Comm="); ok {
				return check{"ok", name, c + " answers"}
			}
		}
		return check{"ok", name, "running"}
	}
	if o, err := exec.Command("busctl", "--user", "list", "--activatable", "--no-legend", "--no-pager").Output(); err == nil &&
		strings.Contains(string(o), "org.freedesktop.secrets ") {
		return check{"ok", name, "starts on first use"}
	}
	return check{"warn", name, "none: apps can't store passwords. Install oo7 and run: systemctl --user enable --now oo7-daemon.service"}
}

// jsHeapCheck counts the shell's "JSGCHeap (deleted)" mappings: Qt's JS engine
// leaves one (about 0.5 MB) behind for some torn-down components, so a large
// count means memory grew from opening and closing panels; restarting the shell
// (anos restart) gives it back. Found by inir.
func jsHeapCheck() (check, bool) {
	ents, err := os.ReadDir("/proc")
	if err != nil {
		return check{}, false
	}
	for _, e := range ents {
		cmd, err := os.ReadFile("/proc/" + e.Name() + "/cmdline")
		if err != nil || !strings.HasPrefix(string(cmd), "qs\x00") || !strings.Contains(string(cmd), "\x00ano") {
			continue
		}
		maps, err := os.ReadFile("/proc/" + e.Name() + "/maps")
		if err != nil {
			return check{}, false
		}
		n := 0
		for l := range strings.SplitSeq(string(maps), "\n") {
			if strings.Contains(l, "JSGCHeap") && strings.HasSuffix(l, "(deleted)") {
				n++
			}
		}
		const name = "shell memory (Qt JS heap leftovers)"
		if n > 200 {
			return check{"warn", name, fmt.Sprintf("%d leftover JS heap mappings (about %d MB): anos restart gives it back", n, n/2)}, true
		}
		return check{"ok", name, fmt.Sprintf("%d leftover JS heap mappings", n)}, true
	}
	return check{}, false
}

// Optional fonts a bundled lock screen uses that it can't carry itself (the packages bundle
// the rest in their fonts/): {family, what it's for}.
var lockFonts = [][2]string{
	{"ESPACION", "lock screen Astral's (cosmos) display type"},
}

// Packages with several such fonts (lock screens, desktop themes, launcher faces): one row each,
// naming the missing ones (each falls back to one of the shell's own fonts). The CJK faces use the
// system's full Noto CJK fonts: the subsets the lock screens bundle lack most of their lettering.
var lockFontSets = []struct {
	name     string
	families []string
}{
	{"lock screen Black ICE (cyberpunk)", []string{"KogniGear", "Electroharmonix"}},
	{"desktop theme Neon Noir (neon-noir)", []string{"KogniGear", "Electroharmonix"}},
	{"launcher face Neon (neon)", []string{"Noto Sans CJK JP"}},
	{"launcher face Ensō (enso)", []string{"Noto Serif CJK JP"}},
	{"launcher face Luopan (luopan)", []string{"Noto Serif CJK SC"}},
}

// fontSetCheck is fontCheck for a package's set of fonts: ok when fontconfig has them all.
func fontSetCheck(what string, families []string) check {
	name := "fonts: " + what
	if !have("fc-list") {
		return check{"info", name, "fc-list not found; can't check"}
	}
	var missing []string
	for _, f := range families {
		o, err := exec.Command("fc-list", ":family="+f, "family").Output()
		if err != nil || strings.TrimSpace(string(o)) == "" {
			missing = append(missing, f)
		}
	}
	if len(missing) == 0 {
		return check{"ok", name, "found"}
	}
	return check{"info", name, "not installed: " + strings.Join(missing, ", ") + " (the shell's fonts stand in)"}
}

// fontCheck asks fontconfig for one family: info when it's missing (optional, only for one
// lock screen, and Qt falls back), so users of other lock screens see no warning.
func fontCheck(family, use string) check {
	name := "font: " + family
	if !have("fc-list") {
		return check{"info", name, "fc-list not found; can't check"}
	}
	o, err := exec.Command("fc-list", ":family="+family, "family").Output()
	if err == nil && strings.TrimSpace(string(o)) != "" {
		return check{"ok", name, "found"}
	}
	return check{"info", name, "not installed: " + use + " fall back to another font"}
}

// staticELF: no program interpreter (built with CGO_ENABLED=0).
func staticELF(path string) bool {
	f, err := elf.Open(path)
	if err != nil {
		return true // not ours to judge
	}
	defer f.Close()
	for _, p := range f.Progs {
		if p.Type == elf.PT_INTERP {
			return false
		}
	}
	return true
}

// aiDaemonChecks asks a running anod about the AI sidebar: whether it answers,
// the configured providers that still need a key (names only: anod never sends
// a key), and pi's version. pi not found is the features table's row.
func aiDaemonChecks(call func(method string) (json.RawMessage, error)) []check {
	res, err := call("ai.providers")
	if err != nil {
		return []check{{"warn", "AI sidebar (anod)", fmt.Sprintf("anod doesn't answer ai.providers: %v", err)}}
	}
	out := []check{{"ok", "AI sidebar (anod)", "answering"}}
	var provs []struct {
		Name       string
		Configured bool
		HasKey     bool
	}
	json.Unmarshal(res, &provs)
	var noKey []string
	for _, p := range provs {
		if p.Configured && !p.HasKey {
			noKey = append(noKey, p.Name)
		}
	}
	if len(noKey) > 0 {
		out = append(out, check{"warn", "AI sidebar: provider keys", "no key set for " + strings.Join(noKey, ", ") + " (Settings → Services → AI: providers, or /key in a chat)"})
	}
	if res, err := call("ai.status"); err == nil {
		var st struct {
			Pi struct {
				Found         bool
				Path, Version string
			}
		}
		json.Unmarshal(res, &st)
		if st.Pi.Found {
			v := st.Pi.Version
			if v == "" {
				v = "version unknown"
			}
			out = append(out, check{"ok", "AI sidebar: pi", fmt.Sprintf("%s (%s)", st.Pi.Path, v)})
		}
	}
	return out
}

// serviceCheck: how AnoShell starts (the systemd user units or `anos start`),
// and whether both would run.
func serviceCheck(anodSupervising bool) []check {
	if !serviceInstalled() {
		return []check{{"info", "start", "from the compositor's autostart (`anos start`); `anos setup service enable` for systemd user units"}}
	}
	var out []check
	enabled, active := serviceEnabled(), serviceActive()
	st := map[bool]string{true: "enabled", false: "not enabled"}[enabled] + ", " + map[bool]string{true: "active", false: "inactive"}[active]
	out = append(out, check{"ok", "start: systemd user service", "anoshell.service " + st})
	for _, u := range serviceUnits {
		b, err := os.ReadFile(filepath.Join(unitDir(), u))
		if err != nil {
			continue
		}
		for _, l := range strings.Split(string(b), "\n") {
			if exe, ok := strings.CutPrefix(l, "ExecStart="); ok {
				if f := strings.Fields(exe); len(f) > 0 && !fileExists(f[0]) {
					out = append(out, check{"fail", "start: " + u, f[0] + " doesn't exist: run `anos setup service enable` again"})
				}
			}
		}
	}
	switch {
	case anodSupervising && active:
		// Both running now: a compositor line runs anod itself (anos start defers to the units).
		out = append(out, check{"warn", "start: twice", "anoshell.service is active and anod also runs with --supervise (a compositor line runs anod itself): two shells; keep `anos start` (it defers to the units) and remove the other line, or `anos setup service disable`"})
	case anodSupervising && enabled:
		// Enabled during a session that `anos start` began: the next one uses the units.
		out = append(out, check{"info", "start: systemd user service", "this session's shell runs from anod --supervise; from the next login `anos start` starts the units instead"})
	case !enabled && !active:
		out = append(out, check{"warn", "start: systemd user service", "installed but not enabled: `anos setup service enable` or `anos setup service disable`"})
	}
	return out
}

// sessionChecks: what makes this compositor's session the same AnoShell as on
// the others (docs/compositors.md, "What differs per compositor"): the shared
// binds and anod's managed file loaded, one polkit agent and one notification
// daemon, and a portal for screen sharing.
func sessionChecks(comp string, polkit bool) []check {
	var out []check
	add := func(level, name, format string, a ...any) {
		out = append(out, check{level, name, fmt.Sprintf(format, a...)})
	}
	kp := keybinds.DefaultPaths()
	cfg := filepath.Dir(filepath.Dir(kp.Overrides))
	switch comp {
	case "hyprland", "niri", "sway", "mango", "umbriel":
		if keybinds.Included(kp, comp) {
			add("ok", "session: shared keybinds", "%s loads AnoShell's binds", comp)
		} else {
			add("warn", "session: shared keybinds", "your %s config doesn't load AnoShell's binds (ano-managed-binds): use the bundled config, or `anos keybinds migrate`", comp)
		}
	case "labwc":
		add("info", "session: shared keybinds", "labwc: defaults only, edits don't reach labwc (its rc.xml can't include a file; the bundled one carries the default binds)")
	}
	if main := map[string]string{"hyprland": "hypr/hyprland.lua", "niri": "niri/config.kdl", "sway": "sway/config", "mango": "mango/config.conf"}[comp]; main != "" {
		b, err := os.ReadFile(filepath.Join(cfg, main))
		switch {
		case err != nil:
			add("warn", "session: managed settings", "%s: %v", main, err)
		case managedIncludeRE.Match(b):
			add("ok", "session: managed settings", "%s loads anod's ano-managed file (displays, cursor, layouts, desktop theme)", main)
		default:
			add("warn", "session: managed settings", "%s doesn't load anod's ano-managed file: Settings → Displays, the cursor, keyboard layouts and window styling don't reach %s (the installer adds the line; docs/installation.md)", main, comp)
		}
		if comp == "mango" && err == nil && !strings.Contains(string(b), "ano-managed-outputs.conf") {
			add("warn", "session: monitors", "%s doesn't load anod's ano-managed-outputs.conf: Settings → Displays can't change monitors (add source_optional=~/.config/mango/ano-managed-outputs.conf before your custom.conf, as the bundled config has it)", main)
		}
	}
	// labwc has no output settings of its own (Settings → Displays says so).
	if comp == "labwc" && !have("wlr-randr|kanshi") {
		add("info", "session: monitors", "labwc can't change monitors itself: install wlr-randr (a line like `wlr-randr --output eDP-1 --scale 1.25` in compositors/labwc/custom-autostart) or kanshi (profiles that switch on plug-in); docs/displays.md")
	}
	if polkit {
		if other := runningMatching([]string{"hyprpolkitagent", "polkit-gnome-authentication-agent", "polkit-kde-authentication-agent", "lxqt-policykit-agent", "polkit-mate-authentication-agent"}); len(other) > 0 {
			add("warn", "session: polkit agent", "%s also running: it takes the password prompts before AnoShell's (polkit.enable); remove it from your compositor's autostart", strings.Join(other, ", "))
		}
	}
	if other := runningMatching([]string{"swaync", "mako", "dunst", "fnott", "notification-daemon", "xfce4-notifyd"}); len(other) > 0 {
		add("warn", "session: notifications", "%s running: only one notification daemon gets org.freedesktop.Notifications; AnoShell is one", strings.Join(other, ", "))
	}
	// A D-Bus activation file that claims notifications starts that daemon whenever an
	// app notifies before AnoShell is up (at login), and AnoShell then can't take over.
	for _, f := range []string{"org.erikreider.swaync.service", "fr.emersion.mako.service", "org.knopwob.dunst.service"} {
		sys := "/usr/share/dbus-1/services/" + f
		user := filepath.Join(os.Getenv("HOME"), ".local/share/dbus-1/services", f)
		if fileExists(sys) && !fileExists(user) {
			add("warn", "session: notifications", "%s can start on D-Bus at login and take notifications from AnoShell; override it with an Exec=/bin/false copy in ~/.local/share/dbus-1/services/ (docs: notifications)", f)
		}
	}
	// The portal backend for screen sharing / screenshots, as xdg-desktop-portal picks it.
	if desk := strings.Split(os.Getenv("XDG_CURRENT_DESKTOP"), ":")[0]; desk != "" {
		be, from := portalBackend(cfg, strings.ToLower(desk))
		switch {
		case be == "" && from == "":
			add("info", "session: portal", "no %s-portals.conf: xdg-desktop-portal picks a backend itself", strings.ToLower(desk))
		case be == "":
			add("info", "session: portal", "%s names no ScreenCast or default backend: xdg-desktop-portal picks one itself", from)
		case fileExists("/usr/share/xdg-desktop-portal/portals/" + be + ".portal"):
			add("ok", "session: portal", "screen sharing through xdg-desktop-portal-%s (%s)", be, from)
		default:
			add("warn", "session: portal", "%s wants xdg-desktop-portal-%s for screen sharing and screenshots, which isn't installed", from, be)
		}
	} else if comp != "" && !strings.HasPrefix(comp, "generic") {
		add("warn", "session: XDG_CURRENT_DESKTOP", "not set: portals and the shell's backend choice need it")
	}
	return out
}

var managedIncludeRE = regexp.MustCompile(`ano-managed\.(lua|kdl|con)`)

// portalBackend reads <desktop>-portals.conf (yours first) for the ScreenCast
// backend: its own line, else default's first entry.
func portalBackend(cfg, desk string) (backend, from string) {
	for _, dir := range []string{filepath.Join(cfg, "xdg-desktop-portal"), "/usr/share/xdg-desktop-portal"} {
		f := filepath.Join(dir, desk+"-portals.conf")
		b, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		def := ""
		for _, l := range strings.Split(string(b), "\n") {
			k, v, ok := strings.Cut(strings.TrimSpace(l), "=")
			if !ok {
				continue
			}
			first := strings.TrimSpace(strings.Split(v, ";")[0])
			switch strings.TrimSpace(k) {
			case "org.freedesktop.impl.portal.ScreenCast":
				return first, f
			case "default":
				def = first
			}
		}
		if def == "*" || def == "none" {
			def = ""
		}
		return def, f
	}
	return "", ""
}

// overridesChecks: the user's compositor additions folder, which files are
// there, and edits still in the checkout's old external/hyprland/custom (the
// bundled config no longer loads them; anod copies them over once).
func overridesChecks(cfgHome, shellDir string) []check {
	dir := overrides.Dir(cfgHome)
	var have []string
	for _, wm := range []string{"hyprland", "niri", "sway", "mango", "labwc", "umbriel"} {
		ents, _ := os.ReadDir(filepath.Join(dir, wm))
		for _, e := range ents {
			if !e.IsDir() {
				have = append(have, wm+"/"+e.Name())
			}
		}
	}
	var out []check
	if len(have) == 0 {
		out = append(out, check{"info", "your compositor additions", dir + ": none yet (anod creates them from templates when it starts)"})
	} else {
		out = append(out, check{"ok", "your compositor additions", dir + ": " + strings.Join(have, ", ")})
	}
	tpl := filepath.Join(overrides.Templates(shellDir), "hyprland")
	for _, legacy := range overrides.LegacyHyprland(cfgHome, shellDir)[1:] {
		ents, _ := os.ReadDir(legacy)
		var edited []string
		for _, e := range ents {
			cur, err := os.ReadFile(filepath.Join(legacy, e.Name()))
			if err != nil {
				continue
			}
			// Edited: unlike the committed version (the template where git can't tell).
			t, err := exec.Command("git", "-C", shellDir, "show", "HEAD:"+overrides.LegacyRel(e.Name())).Output()
			if err != nil {
				t, err = os.ReadFile(filepath.Join(tpl, e.Name()))
			}
			if err != nil || !bytes.Equal(cur, t) {
				edited = append(edited, e.Name())
			}
		}
		if len(edited) > 0 {
			out = append(out, check{"warn", "legacy Hyprland custom/", fmt.Sprintf("%s has edits (%s) the bundled config no longer loads: they belong in %s (anod copies each over once); then `git -C %s checkout HEAD -- external/hyprland/custom` lets updates through", legacy, strings.Join(edited, ", "), filepath.Join(dir, "hyprland"), shellDir)})
		}
	}
	// An older `anos setup update --force` stashed them.
	if st := overrides.StashEdits(shellDir); len(st) > 0 {
		var l []string
		for _, e := range st {
			l = append(l, e.Ref+":"+e.Name)
		}
		out = append(out, check{"warn", "legacy Hyprland custom/ in git stash", fmt.Sprintf("edits in %s's git stash (%s): anod copies each to %s once, when that file is missing or still the template; compare, then drop the stash entry (`git -C %s stash drop <ref>`). Uninstalling keeps a checkout with a stash", shellDir, strings.Join(l, ", "), filepath.Join(dir, "hyprland"), shellDir)})
	}
	// mango expands only ~ in source_optional: it reads ~/.config/anoshell/….
	if h, _ := os.UserHomeDir(); filepath.Clean(cfgHome) != filepath.Join(h, ".config") {
		out = append(out, check{"info", "mango additions", "mango reads ~/.config/anoshell/compositors/mango/custom.conf (it doesn't expand $XDG_CONFIG_HOME); link it to " + filepath.Join(dir, "mango", "custom.conf") + " if you use mango"})
	}
	return out
}
