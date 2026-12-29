#!/usr/bin/env bash
# test-installer.sh — runs anod/installer/install.sh and uninstall.sh for real in a
# throwaway HOME (every XDG_* path, XDG_RUNTIME_DIR and TMPDIR inside it), with
# sudo, the package managers, gsettings, qs, hyprctl and swaymsg stubbed on PATH
# and no D-Bus session. The checkout is cloned from this repository's HEAD
# (commit first). Checks:
#   - the docs site serves these same scripts;
#   - --dry-run changes nothing;
#   - the dependency step asks the package manager for the right packages;
#   - install with one compositor, again (idempotent), with several, with all six;
#   - the bundled configs, the generated binds and anod's managed files pass the
#     compositors' own checkers (scripts/dev/check-compositor-configs.sh);
#   - uninstall puts every file back as it was (backups it made are kept), the
#     newest backup per path, after an install that died halfway too, and leaves
#     a config alone whose AnoShell lines you removed yourself;
#   - your compositor additions ($XDG_CONFIG_HOME/anoshell/compositors): seeded
#     once from the templates, an edited one left alone on reinstall, the old
#     sway local.conf and the checkout's edited external/hyprland/custom moved
#     there once, every config valid with them absent, commented and active
#     (a broken line in each fails its checker: they're loaded), kept by
#     uninstall and removed by --purge;
#   - with only HOME and XDG_* moved (runtime paths the real session's), no
#     systemctl, gsettings or qs call is made and the skips are named.
#   usage: scripts/dev/test-installer.sh [--keep]   (--keep: leave the sandbox for a look)
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
keep=0; [[ "${1:-}" == --keep ]] && keep=1
T="$(mktemp -d "${TMPDIR:-/tmp}/ano-installer-test.XXXXXX")"
cleanup() { if (( keep )); then echo "sandbox kept: $T"; else rm -rf "${T:?}"; fi; }
trap cleanup EXIT
H="$T/home"; C="$H/.config"
mkdir -p "$H" "$T/run" "$T/tmp" "$T/stubs" "$T/log"; chmod 700 "$T/run"
fails=0
ok() { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; fails=$((fails + 1)); }

# ── Stubs: nothing reaches the real system ────────────────────────────────
stub() { # stub NAME BODY
    printf '#!/usr/bin/env bash\necho "%s $*" >> "%s/log/calls"\n%s\n' "$1" "$T" "$2" > "$T/stubs/$1"
    chmod +x "$T/stubs/$1"
}
stub sudo 'exec "$@"'
stub pacman 'case "$1" in -Si) exit 0 ;; -S) echo "$*" >> "'"$T"'/log/pacman-install" ;; esac; exit 0'
for s in paru yay apt-get apt-cache dnf zypper; do stub "$s" 'exit 1'; done
stub gsettings '[[ "$1" == get ]] && echo "'"'"'Adwaita'"'"'"; exit 0'
for s in qs hyprctl swaymsg loginctl systemd-run notify-send; do stub "$s" 'exit 1'; done
# systemctl: logs every call; is-enabled answers yes once $T/enabled exists, is-active never.
stub systemctl 'for a; do case "$a" in is-enabled) [[ -e "'"$T"'/enabled" ]]; exit ;; is-active) exit 3 ;; esac; done; exit 0'
# A PATH without ~/.local/bin (the real anos/anod) and with the stubs first.
P="$T/stubs:$H/.local/bin:$(printf '%s' "$PATH" | tr ':' '\n' | grep -vx "$HOME/.local/bin" | paste -sd:)"
sb() { # sb CMD… — run in the sandbox
    env -i HOME="$H" USER="${USER:-ano}" LOGNAME="${USER:-ano}" PATH="${SB_PATH:-$P}" TERM=dumb LANG=C.UTF-8 \
        XDG_CONFIG_HOME="$C" XDG_STATE_HOME="$H/.local/state" XDG_DATA_HOME="$H/.local/share" \
        XDG_CACHE_HOME="$H/.cache" XDG_RUNTIME_DIR="$T/run" TMPDIR="$T/tmp" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=$T/run/no-bus" \
        GOCACHE="$(go env GOCACHE)" GOMODCACHE="$(go env GOMODCACHE)" GOPATH="$(go env GOPATH)" GOTOOLCHAIN=local GOFLAGS=-mod=mod \
        ANO_REPO="$T/origin.git" "$@"
}
# The tree as a list of path, type and content hash (links: their target).
snap() {
    (cd "$H" && find . -mindepth 1 \( -path ./.cache -o -path ./.local/state/ano -o -path ./.config/go -o -path ./.config/quickshell/ano/.git \) -prune -o -print | LC_ALL=C sort | while IFS= read -r f; do
        if [[ -L "$f" ]]; then printf '%s -> %s\n' "$f" "$(readlink "$f")"
        elif [[ -d "$f" ]]; then printf '%s/\n' "$f"
        else printf '%s %s\n' "$f" "$(sha256sum < "$f" | cut -c1-16)"; fi
    done)
}

# ── The origin: this repository's HEAD as main and dev ────────────────────
git clone --quiet --bare --no-hardlinks "$repo" "$T/origin.git"
head="$(git -C "$repo" rev-parse HEAD)"
git -C "$T/origin.git" update-ref refs/heads/main "$head"
git -C "$T/origin.git" update-ref refs/heads/dev "$head"
[[ -z "$(git -C "$repo" status --porcelain -- anod external scripts)" ]] || echo "  note: uncommitted changes are not in the test checkout"

# ── The docs site serves these scripts ────────────────────────────────────
echo "docs site"
grep -q 'dir: fileURLToPath(new URL("../anod/installer"' "$repo/docs-site/nuxt.config.ts" && ok "the site's installer assets are anod/installer" || bad "docs-site/nuxt.config.ts serverAssets isn't anod/installer"
for r in i:install.sh install.sh:install.sh u:uninstall.sh uninstall.sh:uninstall.sh; do
    grep -q "serveInstaller(\"${r#*:}\")" "$repo/docs-site/server/routes/${r%%:*}.ts" 2>/dev/null && ok "/${r%%:*} serves ${r#*:}" || bad "/${r%%:*} doesn't serve ${r#*:}"
done
# The site changes only the channel line.
grep -c '^ANO_SITE_CHANNEL=' "$repo/anod/installer/install.sh" | grep -qx 1 && ok "install.sh has one ANO_SITE_CHANNEL line" || bad "install.sh's ANO_SITE_CHANNEL line"

# ── Your own configs before AnoShell ──────────────────────────────────────
mkdir -p "$C"/{hypr,niri,sway,mango,labwc,umbriel,kitty}
printf -- '-- my hyprland\nhl.config({ general = { gaps_in = 3 } })\n' > "$C/hypr/hyprland.lua"
printf '// my niri\nprefer-no-csd\n' > "$C/niri/config.kdl"
printf '# my sway\nset $mod Mod4\n' > "$C/sway/config"
printf '# my mango\nborder_px=2' > "$C/mango/config.conf"   # no final newline
printf '<?xml version="1.0"?>\n<labwc_config/>\n' > "$C/labwc/rc.xml"
printf '# my umbriel\n' > "$C/umbriel/config.toml"
printf '# my sway additions\nfor_window [app_id="^mine$"] floating enable\n' > "$C/sway/local.conf"   # the old optional file
printf '# my kitty\nfont_size 11\n' > "$C/kitty/kitty.conf"
mkdir -p "$H/.claude"   # an agent that's set up
before="$(snap)"

# ── --dry-run changes nothing ─────────────────────────────────────────────
echo "dry run"
sb bash "$repo/anod/installer/install.sh" --dry-run --no-deps --compositor niri > "$T/log/dry.txt" 2>&1 || bad "install --dry-run exited $?"
[[ "$(snap)" == "$before" ]] && ok "install --dry-run left the tree alone" || bad "install --dry-run changed files: $(diff <(echo "$before") <(snap) | head -5)"

# ── Dependencies: a PATH without them asks pacman for exactly the table ───
echo "dependencies"
sys="$T/sysbin"; mkdir -p "$sys"
skip=" qs awww matugen jq brightnessctl nmcli cliphist wl-copy curl openssl ip notify-send python3 xdg-open"
skip+=" wpctl pw-play grim slurp wf-recorder ffmpeg cava ddcutil zenity trans qalc wlsunset hyprsunset qt6ct udisksctl tesseract bwrap fd lua gio checkupdates pi "
for f in /usr/bin/*; do n="${f##*/}"; [[ "$skip" == *" $n "* ]] || ln -s "$f" "$sys/$n"; done
mkdir -p "$T/pm"; ln -sf "$T/stubs/sudo" "$T/stubs/pacman" "$T/pm/"
SB_PATH="$T/pm:$sys" sb bash "$repo/anod/installer/install.sh" --dry-run --yes --no-compositor --no-includes > "$T/log/deps.txt" 2>&1 || true
want="quickshell awww matugen jq brightnessctl networkmanager cliphist wl-clipboard curl openssl iproute2 libnotify python xdg-utils"
pkgs() { grep -o 'sudo pacman -S --needed .*' "$1" | sed 's/.*--needed //; s/\x1b\[[0-9;]*m//g'; }
got="$(pkgs "$T/log/deps.txt")"
[[ "$got" == "$want" ]] && ok "pacman gets: $got" || bad "pacman gets '$got', want '$want'"
# --recommended: the README's Recommended/Optional rows and the integration map (pi: a note, no package)
SB_PATH="$T/pm:$sys" sb bash "$repo/anod/installer/install.sh" --dry-run --yes --recommended --no-compositor --no-includes > "$T/log/deps-rec.txt" 2>&1 || true
want_rec="wireplumber pipewire grim slurp wf-recorder ffmpeg cava ddcutil zenity translate-shell libqalculate wlsunset hyprsunset qt6ct udisks2 tesseract bubblewrap fd lua glib2 pacman-contrib"
got="$(pkgs "$T/log/deps-rec.txt" | sed -n 2p)"
[[ "$got" == "$want_rec" ]] && ok "--recommended: pacman also gets: $got" || bad "--recommended: pacman gets '$got', want '$want_rec'"
grep -q "pi (the AI sidebar" "$T/log/deps-rec.txt" && ok "--recommended points to docs/ai.md for pi" || bad "--recommended says nothing about pi"

# ── Install: one compositor, again, several, all six ──────────────────────
install() { sb bash "$repo/anod/installer/install.sh" --no-deps "$@" >> "$T/log/install.txt" 2>&1 || bad "install $* exited $?"; }
echo "install"
install --compositor niri
[[ "$(readlink "$C/niri/config.kdl")" == */external/niri/ano.kdl ]] && ok "niri config linked" || bad "niri config not linked"
for f in hypr/hyprland.lua sway/config mango/config.conf; do
    n="$(grep -c 'ano-managed' "$C/$f" || true)"; [[ "$n" == 1 ]] && ok "$f has the include once" || bad "$f has $n include lines"
done
[[ -x "$H/.local/bin/anos" && -x "$H/.local/bin/anod" ]] && ok "anos and anod in ~/.local/bin" || bad "anos/anod not installed"
[[ -L "$H/.claude/skills/anoshell" ]] && ok "agent skill linked" || bad "agent skill not linked"
OV="$C/anoshell/compositors"
n_tpl="$(cd "$repo/external/templates" && find . -type f | wc -l)"
n_ov="$(cd "$OV" 2>/dev/null && find . -type f | wc -l)"
[[ "$n_ov" == "$n_tpl" ]] && ok "your compositor additions seeded ($n_ov files, README included)" || bad "seeded $n_ov files in $OV, want $n_tpl"
cmp -s "$OV/hyprland/keybinds.lua" "$repo/external/templates/hyprland/keybinds.lua" && ok "hyprland/keybinds.lua from its template" || bad "hyprland/keybinds.lua isn't the template"
cmp -s "$OV/sway/custom.conf" "$C/sway/local.conf" && ok "sway/local.conf moved to sway/custom.conf (and left where it was)" || bad "sway/custom.conf isn't the old local.conf"
[[ -e "$C/hypr/Ano" ]] && bad "~/.config/hypr/Ano linked (a folder users edited, in the checkout)" || ok "no ~/.config/hypr/Ano link"
printf '// mine\nspawn-at-startup "true"\n' > "$OV/niri/custom.kdl"   # edited: a reinstall leaves it
rm "$OV/mango/custom.conf"                                            # deleted: it stays deleted
cp "$repo/external/templates/sway/custom.conf" "$OV/sway/custom.conf"  # reset: local.conf isn't copied again
first="$(snap)"; m1="$(wc -l < "$H/.local/state/anoshell/install-manifest")"
install --compositor niri
[[ "$(cat "$OV/niri/custom.kdl")" == $'// mine\nspawn-at-startup "true"' ]] && ok "reinstall left your edited niri/custom.kdl alone" || bad "reinstall changed niri/custom.kdl"
[[ ! -e "$OV/mango/custom.conf" ]] && ok "a deleted addition stays deleted" || bad "reinstall recreated mango/custom.conf"
cmp -s "$OV/sway/custom.conf" "$repo/external/templates/sway/custom.conf" && ok "the old sway/local.conf is copied once" || bad "sway/local.conf copied again"
[[ "$(snap | grep -v '\.ano-backup-')" == "$(echo "$first" | grep -v '\.ano-backup-')" ]] && ok "reinstall changed nothing" || bad "reinstall changed: $(diff <(echo "$first") <(snap) | head -8)"
m2="$(wc -l < "$H/.local/state/anoshell/install-manifest")"
[[ "$m1" == "$m2" ]] && ok "manifest unchanged on reinstall ($m1 lines)" || bad "manifest grew $m1 → $m2 lines on reinstall"
install --compositor sway --compositor mango
for f in sway/config mango/config.conf; do [[ -L "$C/$f" ]] && ok "$f linked" || bad "$f not linked"; done
install --compositor hyprland --compositor niri --compositor sway --compositor mango --compositor labwc --compositor umbriel
for f in hypr/hyprland.lua niri/config.kdl sway/config mango/config.conf labwc/rc.xml labwc/autostart labwc/shutdown labwc/environment umbriel/config.toml; do
    [[ -L "$C/$f" ]] || bad "$f not linked after installing all six"
done
for f in hypr/ano-managed-binds.lua niri/ano-managed-binds.kdl sway/ano-managed-binds.conf mango/ano-managed-binds.conf umbriel/ano-managed-binds.toml; do [[ -f "$C/$f" ]] && ok "$f seeded" || bad "$f not seeded"; done
install --compositor hyprland --compositor niri --compositor sway --compositor mango --compositor labwc --compositor umbriel
[[ "$(grep -c . "$H/.local/state/anoshell/install-manifest")" == "$(sort -u "$H/.local/state/anoshell/install-manifest" | grep -c .)" ]] \
    && ok "manifest has no duplicate lines" || bad "manifest has duplicates"

# ── The configs as installed pass the compositors' checkers ───────────────
echo "compositor checks"
sb "$H/.local/bin/anos" keybinds apply > "$T/log/keybinds.txt" 2>&1 && ok "anos keybinds apply" || bad "anos keybinds apply: $(cat "$T/log/keybinds.txt")"
(cd "$repo/anod" && ANO_MANAGED_OUT="$C" go test ./internal/display -run TestExportManaged -count=1 > "$T/log/managed.txt" 2>&1) && ok "anod's managed files written" || bad "managed files: $(cat "$T/log/managed.txt")"
if sb bash "$repo/scripts/dev/check-compositor-configs.sh" "$H" > "$T/log/check.txt" 2>&1; then ok "every config passes its checker"
else bad "compositor checks:"; sed 's/^/       /' "$T/log/check.txt"; fi
# Your additions: absent, then active (a shared chord taken back on Hyprland
# with hl.unbind, replaced on niri and Umbriel, unbound on sway), then a broken
# line in each, which its checker must catch (so each file is really loaded).
checkcfg() { sb bash "$repo/scripts/dev/check-compositor-configs.sh" "$H" > "$T/log/check-$1.txt" 2>&1; }
mv "$OV" "$T/ov-saved"
checkcfg absent && ok "every config passes its checker without your additions" || { bad "without your additions:"; sed 's/^/       /' "$T/log/check-absent.txt"; }
mkdir -p "$OV"/{hyprland,niri,sway,mango,umbriel,labwc}
printf 'hl.env("ANO_TEST", "1")\n' > "$OV/hyprland/env.lua"
printf 'hl.config({ general = { gaps_in = 2 } })\n' > "$OV/hyprland/general.lua"
printf 'hl.window_rule({ match = { class = "^(mine)$" }, float = true })\n' > "$OV/hyprland/rules.lua"
printf 'hl.unbind("SUPER + Return")\nhl.bind("SUPER + Return", hl.dsp.exec_cmd("foot"))\n' > "$OV/hyprland/keybinds.lua"
printf 'spawn-at-startup "true"\nbinds {\n    Mod+Return { spawn "foot"; }\n}\nwindow-rule {\n    match app-id="^mine$"\n    open-floating true\n}\n' > "$OV/niri/custom.kdl"
printf 'exec true\nunbindsym Mod4+Return\nbindsym Mod4+Return exec foot\nfor_window [app_id="^mine$"] floating enable\n' > "$OV/sway/custom.conf"
printf 'exec_once=true\nbind=SUPER,t,spawn,foot\nwindow_rule=is_floating:1,app_id:^mine$\nenv=ANO_TEST,1\n' > "$OV/mango/custom.conf"
printf '[keybinds]\n"Mod+Return" = "spawn foot"\n\n[environment]\nANO_TEST = "1"\n' > "$OV/umbriel/custom.toml"
printf 'true &\n' > "$OV/labwc/custom-autostart"; printf 'ANO_TEST=1\n' > "$OV/labwc/custom.env"
checkcfg active && ok "every config passes its checker with your additions active" || { bad "with your additions active:"; sed 's/^/       /' "$T/log/check-active.txt"; }
printf 'hl.nope()\n' >> "$OV/hyprland/rules.lua"; printf 'nope\n' >> "$OV/niri/custom.kdl"; printf 'nope\n' >> "$OV/sway/custom.conf"
printf 'nope=1\n' >> "$OV/mango/custom.conf"; printf '[nope]\nx = 1\n' >> "$OV/umbriel/custom.toml"; printf 'if\n' >> "$OV/labwc/custom-autostart"; printf 'not a variable\n' >> "$OV/labwc/custom.env"
checkcfg broken || true
for w in "Hyprland: hypr/hyprland.lua" "niri: niri/config.kdl" "sway: sway/config" "mango: mango/config.conf" "Umbriel: umbriel/config.toml" "labwc: anoshell/compositors/labwc/custom-autostart" "labwc: environment.d/anoshell-custom.env"; do
    c="${w%%:*}"; case "$c" in Umbriel) c=umbriel ;; labwc) c=sh ;; esac
    command -v "$c" >/dev/null || { echo "  (skipped: $c not installed)"; continue; }
    grep -q "^FAIL  $w" "$T/log/check-broken.txt" && ok "a broken line in your file fails $w (it's loaded)" || bad "a broken line in your file didn't fail $w"
done
rm -rf "$OV"; mv "$T/ov-saved" "$OV"
sb "$H/.local/bin/anos" doctor > "$T/log/doctor.txt" 2>&1; echo "  doctor exited $? (log: doctor.txt)"
grep -q "your compositor additions.*hyprland/env.lua" "$T/log/doctor.txt" && ok "doctor lists your compositor additions" || bad "doctor: $(grep -i 'additions' "$T/log/doctor.txt")"
# anod's managed files aren't the installer's: drop them as anod's own removal would.

# ── systemd user services ─────────────────────────────────────────────────
echo "systemd user services"
: > "$T/log/calls"
install --service
U="$C/systemd/user"
[[ -f "$U/anod.service" && -f "$U/anoshell.service" ]] && ok "units written to \$XDG_CONFIG_HOME/systemd/user" || bad "units not written"
grep -q "^ExecStart=$H/.local/bin/anod\$" "$U/anod.service" && ok "anod.service runs the installed anod" || bad "anod.service ExecStart: $(grep ExecStart "$U/anod.service")"
grep -qE '^ExecStart=/.*/qs -c ano$' "$U/anoshell.service" && ok "anoshell.service runs qs -c ano" || bad "anoshell.service ExecStart"
grep -qx 'systemctl --user daemon-reload' "$T/log/calls" && grep -qx 'systemctl --user enable anod.service anoshell.service' "$T/log/calls" \
    && ok "daemon-reload and enable called" || bad "systemctl calls: $(cat "$T/log/calls")"
if command -v systemd-analyze >/dev/null; then
    # verify loads the units offline; ExecStart's binaries must exist (they do, in the sandbox).
    # The system's own socket units complain about the sandbox's long runtime path: only ours count.
    sb env SYSTEMD_LOG_LEVEL=notice systemd-analyze --user verify "$U/anod.service" "$U/anoshell.service" > "$T/log/verify.txt" 2>&1; rc=$?
    v="$(grep -E 'ano(d|shell)\.service' "$T/log/verify.txt" || true)"
    [[ $rc == 0 && -z "$v" ]] && ok "systemd-analyze --user verify: our units are clean" || { bad "systemd-analyze --user verify (exit $rc):"; echo "$v" | sed 's/^/       /'; }
fi
# anos start with the units enabled starts them (with the session's environment), not a second shell.
touch "$T/enabled"; : > "$T/log/calls"
sb env WAYLAND_DISPLAY=wayland-9 XDG_CURRENT_DESKTOP=niri NIRI_SOCKET=/x "$H/.local/bin/anos" start > "$T/log/start.txt" 2>&1 || bad "anos start with the units: $(cat "$T/log/start.txt")"
grep -q 'set-environment .*WAYLAND_DISPLAY=wayland-9.*NIRI_SOCKET=/x' "$T/log/calls" && grep -q 'unset-environment .*HYPRLAND_INSTANCE_SIGNATURE' "$T/log/calls" \
    && grep -qx 'systemctl --user reset-failed anod.service anoshell.service' "$T/log/calls" && grep -qx 'systemctl --user restart anod.service anoshell.service' "$T/log/calls" && ok "anos start hands over the environment, clears and restarts the units" || bad "anos start calls: $(cat "$T/log/calls")"
[[ -z "$(ls "$T/run/ano" 2>/dev/null)" ]] && ok "anos start started no anod of its own" || bad "anos start started anod"
sb "$H/.local/bin/anos" doctor > "$T/log/doctor-service.txt" 2>&1
grep -q 'anoshell.service enabled' "$T/log/doctor-service.txt" && ok "doctor reports the unit state" || bad "doctor: $(grep -i 'start' "$T/log/doctor-service.txt")"
rm -f "$T/enabled"

# ── Uninstall ─────────────────────────────────────────────────────────────
echo "uninstall"
sb bash "$repo/anod/installer/uninstall.sh" --dry-run > "$T/log/un-dry.txt" 2>&1 || bad "uninstall --dry-run exited $?"
pre="$(snap)"; [[ "$pre" == "$(snap)" ]] || true
sb bash "$repo/anod/installer/uninstall.sh" --yes > "$T/log/uninstall.txt" 2>&1 || bad "uninstall exited $?"
# What stays by design: your settings and history, and the backups it made.
after="$(snap | grep -vE '^\./\.config/anoshell(/|$)|^\./\.local/state/anoshell(/|$)|^\./\.local/share/anoshell(/|$)|\.ano-backup-')"
want="$(echo "$before" | grep -vE '\.ano-backup-')"
# Folders the installer created and left empty are fine; list the rest.
d="$(diff <(echo "$want") <(echo "$after") | grep '^[<>]' | grep -vE '^> \./[^ ]*/$' || true)"
[[ -z "$d" ]] && ok "uninstall restored every file" || { bad "after uninstall, differs from before:"; echo "$d" | sed 's/^/       /'; }
grep -q 'restored your' "$T/log/uninstall.txt" && ok "backups moved back" || bad "no config restored"
[[ -f "$OV/niri/custom.kdl" && -f "$OV/hyprland/keybinds.lua" ]] && grep -q 'your compositor additions stay' "$T/log/uninstall.txt" && grep -q '  niri/custom.kdl' "$T/log/uninstall.txt" \
    && ok "uninstall keeps your compositor additions and lists them" || bad "uninstall: compositor additions not kept or not listed"
grep -q 'systemctl --user disable --now anoshell.service' "$T/log/calls" && [[ ! -e "$C/systemd/user/anoshell.service" ]] && ok "units disabled and removed" || bad "units not disabled/removed"
grep -c . "$T/log/calls" >/dev/null 2>&1 && grep -E '^(sudo|pacman) ' "$T/log/calls" | grep -v -- '-Si' | sed 's/^/  stub call: /' | head -5 || true

# ── Uninstall edge cases ──────────────────────────────────────────────────
echo "uninstall edge cases"
# A config you replaced after the first install, then reinstalled over: the newest backup comes back.
install --compositor niri
rm -f "$C/niri/config.kdl"; printf '// my niri v2\n' > "$C/niri/config.kdl"
install --compositor niri
sb bash "$repo/anod/installer/uninstall.sh" --yes > "$T/log/un-newest.txt" 2>&1 || bad "uninstall (newest) exited $?"
[[ "$(cat "$C/niri/config.kdl" 2>/dev/null)" == "// my niri v2" ]] && ok "the newest backup is restored" || bad "niri config after uninstall: $(head -2 "$C/niri/config.kdl" 2>&1)"
grep -q "isn't the installer's link" "$T/log/un-newest.txt" && bad "uninstall warned about the older backup" || ok "one restore per path, no stale warning"
# An install that died between moving your config aside and linking ours.
cp "$C/niri/config.kdl" "$T/niri-before"
mkdir -p "$T/failln"; printf '#!/usr/bin/env bash\nfor a; do [[ "$a" == */external/niri/* ]] && exit 1; done\nexec /usr/bin/ln "$@"\n' > "$T/failln/ln"; chmod +x "$T/failln/ln"
SB_PATH="$T/failln:$P" sb bash "$repo/anod/installer/install.sh" --no-deps --compositor niri >> "$T/log/install-died.txt" 2>&1 && bad "install with a failing ln didn't fail"
[[ ! -e "$C/niri/config.kdl" ]] && ok "the half-finished install left no niri config" || bad "half-finished install: niri config still there"
sb bash "$repo/anod/installer/uninstall.sh" --yes > "$T/log/un-died.txt" 2>&1 || bad "uninstall (died) exited $?"
cmp -s "$C/niri/config.kdl" "$T/niri-before" && ok "uninstall restores a config moved aside by an install that died" || bad "niri config not restored after a half-finished install"
# Include lines you removed yourself: the uninstaller leaves the file (and its last newline) alone.
install --compositor niri
grep -v 'ano-managed\|AnoShell' "$C/mango/config.conf" > "$T/m" && cat "$T/m" > "$C/mango/config.conf"
cp "$C/mango/config.conf" "$T/mango-before"
sb bash "$repo/anod/installer/uninstall.sh" --yes > "$T/log/un-newline.txt" 2>&1 || bad "uninstall (newline) exited $?"
cmp -s "$C/mango/config.conf" "$T/mango-before" && ok "no newline trimmed where no AnoShell line was removed" || bad "mango config changed: $(od -c "$C/mango/config.conf" | tail -3)"

# ── Legacy: edits in the checkout's external/hyprland/custom ──────────────
echo "legacy Hyprland custom/"
# An older release tracked external/hyprland/custom/*.lua; yours were edited in place.
L="$T/legacy-co"; git clone --quiet "$T/origin.git" "$L"
mkdir -p "$L/external/hyprland/custom"
cp "$repo"/external/templates/hyprland/*.lua "$L/external/hyprland/custom/"
git -C "$L" add external/hyprland/custom && git -C "$L" -c user.name=t -c user.email=t@t commit --quiet -m "old release: custom/ in the checkout"
rm -f "$OV/hyprland/rules.lua" "$OV/hyprland/colors.lua"
printf -- '-- my rules\n' > "$L/external/hyprland/custom/rules.lua"      # edited
printf -- '-- my colors\n' > "$L/external/hyprland/custom/colors.lua"    # edited, and you already have a copy
printf -- '-- my colors, newer\n' > "$OV/hyprland/colors.lua"
cp "$OV/hyprland/env.lua" "$T/env-before"
sb bash "$repo/anod/installer/install.sh" --no-deps --no-compositor --no-includes --no-agent-skill --dir "$L" > "$T/log/legacy.txt" 2>&1 || bad "install over the legacy checkout exited $?"
[[ "$(cat "$OV/hyprland/rules.lua" 2>/dev/null)" == "-- my rules" ]] && ok "an edited custom/rules.lua moved to your additions" || bad "rules.lua: $(cat "$OV/hyprland/rules.lua" 2>&1)"
[[ "$(cat "$OV/hyprland/colors.lua")" == "-- my colors, newer" ]] && grep -q 'colors.lua differs' "$T/log/legacy.txt" && ok "an existing addition isn't overwritten by the legacy one (warned)" || bad "colors.lua: $(cat "$OV/hyprland/colors.lua")"
cmp -s "$OV/hyprland/env.lua" "$T/env-before" && ok "an unedited legacy file leaves yours alone" || bad "env.lua changed"
[[ "$(git -C "$L" status --porcelain)" == " M external/hyprland/custom/colors.lua" ]] && ok "the moved file is back to the checkout's version; the conflicting one stays" || bad "legacy checkout status: $(git -C "$L" status --porcelain)"
printf -- '-- my rules, edited again\n' > "$L/external/hyprland/custom/rules.lua"
sb bash "$repo/anod/installer/install.sh" --no-deps --no-compositor --no-includes --no-agent-skill --dir "$L" > "$T/log/legacy2.txt" 2>&1
[[ "$(cat "$OV/hyprland/rules.lua")" == "-- my rules" ]] && ok "the migration happens once (your copy wins afterwards)" || bad "rules.lua migrated again"
# Edits an older `anos setup update --force` stashed (then reset the checkout):
# copied from the stash once; uninstall keeps a checkout with a stash.
printf -- '-- my execs\n' > "$L/external/hyprland/custom/execs.lua"
git -C "$L" -c user.name=t -c user.email=t@t stash push --quiet -m "anos setup update --force" -- external/hyprland/custom/execs.lua
rm -f "$OV/hyprland/execs.lua"
sb bash "$repo/anod/installer/install.sh" --no-deps --no-compositor --no-includes --no-agent-skill --dir "$L" > "$T/log/legacy-stash.txt" 2>&1
[[ "$(cat "$OV/hyprland/execs.lua" 2>/dev/null)" == "-- my execs" ]] && grep -q 'git stash' "$T/log/legacy-stash.txt" && ok "an edit in the checkout's git stash is copied to your additions" || bad "execs.lua from the stash: $(cat "$OV/hyprland/execs.lua" 2>&1)"
printf -- '-- mine, changed\n' > "$OV/hyprland/execs.lua"
sb "$H/.local/bin/anos" setup overrides "$L" > /dev/null 2>&1
[[ "$(cat "$OV/hyprland/execs.lua")" == "-- mine, changed" ]] && ok "the stash is copied once" || bad "the stash was copied again"

# ── --purge removes your additions ────────────────────────────────────────
echo "purge"
sb bash "$repo/anod/installer/uninstall.sh" --yes --purge --dir "$L" > "$T/log/purge.txt" 2>&1 || bad "uninstall --purge exited $?"
[[ ! -e "$C/anoshell" ]] && ok "--purge removes ~/.config/anoshell with your compositor additions" || bad "--purge left $(ls "$C/anoshell")"
[[ -d "$L" ]] && grep -q 'stashed changes' "$T/log/purge.txt" && ok "a checkout with a git stash is kept" || bad "the checkout with a stash was removed"

# ── Only HOME and XDG_* moved: nothing reaches the real session ───────────
echo "HOME-only run"
[[ "$(getent passwd "$(id -u)" | cut -d: -f6)" == "$HOME" ]] || { echo "  (skipped: HOME isn't the passwd home here)"; skip_home_only=1; }
if [[ -z "${skip_home_only:-}" ]]; then
H2="$T/home2"; mkdir -p "$H2" "$T/live"
for s in systemctl gsettings qs hyprctl; do
    printf '#!/usr/bin/env bash\necho "%s $*" >> "%s/log/live-calls"\nexit 0\n' "$s" "$T" > "$T/live/$s"; chmod +x "$T/live/$s"
done
: > "$T/log/live-calls"
home_only() { # the caller's environment, HOME and XDG_*_HOME moved; runtime paths untouched
    env HOME="$H2" XDG_CONFIG_HOME="$H2/.config" XDG_STATE_HOME="$H2/.local/state" XDG_DATA_HOME="$H2/.local/share" XDG_CACHE_HOME="$H2/.cache" \
        PATH="$T/live:$H2/.local/bin:$P" GOCACHE="$(go env GOCACHE)" GOMODCACHE="$(go env GOMODCACHE)" GOPATH="$(go env GOPATH)" \
        GOTOOLCHAIN=local GOFLAGS=-mod=mod ANO_REPO="$T/origin.git" ZDOTDIR="${ZDOTDIR:-$HOME}" "$@"
}
home_only bash "$repo/anod/installer/install.sh" --no-deps --no-wizard --compositor niri --service > "$T/log/home-only-install.txt" 2>&1 || bad "HOME-only install exited $?"
mkdir -p "$H2/.config/anoshell"; echo '{}' > "$H2/.config/anoshell/keybinds-migration.json"   # a migration to revert (it reloads the compositor)
home_only bash "$repo/anod/installer/uninstall.sh" --yes > "$T/log/home-only-uninstall.txt" 2>&1 || bad "HOME-only uninstall exited $?"
grep -q 'skipped: anos keybinds migrate --revert' "$T/log/home-only-uninstall.txt" && ok "keybinds revert (and its reload) skipped with only HOME moved" || bad "keybinds revert not skipped"
[[ ! -s "$T/log/live-calls" ]] && ok "no systemctl, gsettings, qs or hyprctl call with only HOME moved" || bad "live calls with only HOME moved: $(cat "$T/log/live-calls")"
grep -q 'skipped: anos setup service enable' "$T/log/home-only-install.txt" && grep -q 'skipped: anos stop' "$T/log/home-only-uninstall.txt" \
    && grep -q 'skipped: gsettings' "$T/log/home-only-uninstall.txt" && ok "the skipped steps are named" || bad "skips not reported"
    # Which environments count as moved, and which may still reach the session.
    ln -sfn "$HOME" "$T/homelink"
    gate() { # gate WANT ENV… — both scripts decide WANT ("moved=… live=…")
        local want="$1"; shift
        for sc in install.sh uninstall.sh; do
            got="$(env "$@" ANO_INSTALLER_GATE=print bash "$repo/anod/installer/$sc" --dry-run 2>/dev/null | tail -1)"
            [[ "$got" == "$want" ]] && ok "$sc: ${*:-the real environment} → $want" || bad "$sc: ${*:-the real environment} → $got, want $want"
        done
    }
    gate "moved=0 live=1"
    gate "moved=0 live=1" HOME="$HOME/"
    gate "moved=0 live=1" HOME="$T/homelink"
    gate "moved=0 live=1" XDG_CONFIG_HOME="$T/x"                                  # where config lives doesn't matter
    gate "moved=0 live=1" XDG_DATA_HOME="$T/x" XDG_STATE_HOME="$T/x" XDG_CACHE_HOME="$T/x"
    gate "moved=0 live=1" DBUS_SESSION_BUS_ADDRESS="unix:abstract=/tmp/dbus-x"    # abstract, the rest real
    gate "moved=0 live=0" XDG_RUNTIME_DIR="$T/run"
    gate "moved=1 live=0" HOME="$H2"
    gate "moved=1 live=1" HOME="$H2" XDG_RUNTIME_DIR="$T/run" DBUS_SESSION_BUS_ADDRESS="unix:path=$T/run/bus"
    gate "moved=1 live=0" HOME="$H2" XDG_RUNTIME_DIR="$T/run" DBUS_SESSION_BUS_ADDRESS="unix:abstract=/tmp/dbus-x"
fi

echo
(( fails == 0 )) && echo "test-installer: all passed" || echo "test-installer: $fails failed (logs in $T/log; --keep keeps them)"
(( fails == 0 ))
