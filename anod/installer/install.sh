#!/usr/bin/env bash
# AnoShell installer. Plain bash; `anos setup` (Bubble Tea) is a front end that
# runs this same script (embedded in `anos`) with the flags below.
#
#   curl -fsSL https://anoshell.anorebel.net/i | bash          # stable (main)
#   curl -fsSL https://anoshell-dev.anorebel.net/i | bash      # development (dev)
#   bash install.sh [flags]
#
# Steps, each asked about on a terminal (answers default to the safe choice):
#   1. dependencies: the missing ones from your package manager (pacman, apt,
#      dnf, zypper), after you confirm; anything your repos don't have is listed
#      with where to get it (no third-party repos are added).
#   2. the shell: a git checkout at ~/.config/quickshell/ano (main, dev or a tag).
#   3. anod + anos into ~/.local/bin (built with Go, or the checksum-verified
#      release binaries), and the AnoShell Settings launcher.
#   4. compositors: for each one installed, optionally its bundled AnoShell
#      config (symlinked; whatever was there is moved aside and restored by
#      uninstall.sh). Default: no.
#   5. `anos doctor`.
# Your own compositor additions live in $XDG_CONFIG_HOME/anoshell/compositors
# (outside the checkout): created once from commented templates, never
# overwritten; edits in the checkout's old external/hyprland/custom are moved
# there.
# Everything it changes outside the checkout is listed in
# $XDG_STATE_HOME/anoshell/install-manifest for uninstall.sh.
#
# Flags:
#   --channel stable|dev   which branch (default: the site's channel, else stable)
#   --version vX.Y.Z       a tagged release instead of a channel
#   --dir PATH             checkout location (default ~/.config/quickshell/ano)
#   --yes                  answer yes to installing dependencies (compositor configs stay opt-in)
#   --no-deps              skip the dependency step
#   --recommended          also install the recommended programs (screenshots,
#                          recording, OCR, the AI security wall, …; asked, default no)
#   --no-recommended       don't ask about them
#   --compositor NAME      install the bundled config for NAME (repeatable:
#                          hyprland, niri, sway, mango, labwc, umbriel)
#   --no-compositor        don't ask about compositor configs
#   --no-includes          don't add AnoShell's include line to the end of your
#                          own compositor configs (added by default, with a backup)
#   --service              start AnoShell with systemd user units (anod.service,
#                          anoshell.service, WantedBy graphical-session.target)
#                          instead of the compositor's autostart
#   --no-service           don't ask: start from the compositor's autostart
#                          (the default without a terminal)
#   --no-agent-skill       don't link the AnoShell agent skill for Claude Code,
#                          Codex, Pi and ~/.agents
#   --no-wizard            plain prompts even on a terminal (no `anos setup` wizard)
#   --dry-run              print what would be done, change nothing
#
# Steps that act on the running session run when HOME, XDG_RUNTIME_DIR and
# DBUS_SESSION_BUS_ADDRESS are all the login's, or all moved (a sandbox); for
# a mix (e.g. only HOME moved) it skips
# systemctl (the service step) and `anos doctor`, and says so.
set -euo pipefail

# The docs site that served this script sets its channel on the next line.
ANO_SITE_CHANNEL=stable

REPO="${ANO_REPO:-https://github.com/AnoRebel/AnoShell.git}"
RELEASES="https://github.com/AnoRebel/AnoShell/releases"
channel="" version="" dir="" yes=0 deps=1 recommended=-1 compositors=() ask_compositors=1 includes=1 service=-1 agentskill=1 wizard=1 dry=0 flagged=0

usage() { sed -n '2,/^set -euo/{/^#/s/^# \{0,1\}//p}' "${BASH_SOURCE[0]:-/dev/null}" 2>/dev/null || true; }
while (( $# )); do
    flagged=1
    case "$1" in
        --channel) channel="${2:-}"; shift ;;
        --version) version="${2:-}"; shift ;;
        --dir) dir="${2:-}"; shift ;;
        --yes|-y) yes=1 ;;
        --no-deps) deps=0 ;;
        --recommended) recommended=1 ;;
        --no-recommended) recommended=0 ;;
        --compositor) compositors+=("${2:-}"); shift ;;
        --no-compositor) ask_compositors=0 ;;
        --no-includes) includes=0 ;;
        --service) service=1 ;;
        --no-service) service=0 ;;
        --no-agent-skill) agentskill=0 ;;
        --no-wizard) wizard=0 ;;
        --dry-run) dry=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "install.sh: unknown flag $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done
channel="${channel:-${ANO_SITE_CHANNEL:-stable}}"
case "$channel" in stable|dev) ;; *) echo "install.sh: --channel is stable or dev" >&2; exit 2 ;; esac
[[ -z "$version" || "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]] || { echo "install.sh: --version looks like v0.1.0" >&2; exit 2; }
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
dir="${dir:-$XDG_CONFIG_HOME/quickshell/ano}"
manifest="$XDG_STATE_HOME/anoshell/install-manifest"

# ── Output and prompts ────────────────────────────────────────────────────
if [[ -t 1 ]]; then B=$'\e[1m' D=$'\e[2m' G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' N=$'\e[0m'; else B='' D='' G='' Y='' R='' N=''; fi
step() { printf '\n%s==>%s %s%s%s\n' "$G" "$N" "$B" "$*" "$N"; }
note() { printf '    %s\n' "$*"; }
passwd_home="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6 || true)"
[[ -n "$passwd_home" ]] || passwd_home="$(awk -F: -v u="$(id -u)" '$3 == u { print $6; exit }' /etc/passwd 2>/dev/null || true)"
real_run="/run/user/$(id -u)"
same_dir() { [[ "$1" == "$2" || "$1" -ef "$2" ]]; }   # -ef: trailing slashes, symlinked spellings
moved=0 live=0
[[ -n "$passwd_home" ]] && ! same_dir "$HOME" "$passwd_home" && moved=1
# The session these steps act on: the real one (HOME, XDG_RUNTIME_DIR and the
# bus are the login's; an abstract bus counts as the login's), or a fully
# isolated one (all three moved, the bus a path inside the moved runtime).
# Where config lives (XDG_CONFIG_HOME and friends) doesn't matter. A mix is
# neither: the real session can't be told apart, so the steps are skipped.
run_real=0; [[ -z "${XDG_RUNTIME_DIR:-}" ]] || same_dir "$XDG_RUNTIME_DIR" "$real_run" && run_real=1
bus="${DBUS_SESSION_BUS_ADDRESS:-}"
bus_real=0; [[ -z "$bus" || "$bus" == *abstract=* || "$bus" == *"$real_run"* ]] && bus_real=1
if (( ! moved && run_real && bus_real )); then live=1
elif (( moved && ! run_real && ! bus_real )) && [[ "$bus" == *"$XDG_RUNTIME_DIR"* ]]; then live=1; fi
if [[ "${ANO_INSTALLER_GATE:-}" == print ]]; then echo "moved=$moved live=$live"; exit 0; fi   # scripts/dev/test-installer.sh
skipped() { note "${D}skipped: $* (HOME, XDG_RUNTIME_DIR and the session bus aren't all the real session's or all moved)${N}"; }
warn() { printf '%s  ! %s%s\n' "$Y" "$*" "$N" >&2; }
die() { printf '%s  ✗ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
# Prompts read the terminal even when this script arrives on stdin (curl | bash).
tty_ok=0; { exec 3</dev/tty; } 2>/dev/null && tty_ok=1
ask() { # ask "question" default(y|n) → 0 for yes
    local q="$1" def="$2" a
    # No terminal: nothing is agreed to (pass --yes to install dependencies unattended).
    if (( ! tty_ok )); then printf '    %s → no (no terminal to ask on)\n' "$q"; return 1; fi
    printf '    %s [%s] ' "$q" "$([[ $def == y ]] && echo Y/n || echo y/N)" > /dev/tty
    IFS= read -r a <&3 || a=""
    a="${a:-$def}"; [[ "$a" =~ ^[Yy] ]]
}
run() { # run argv (printed under --dry-run)
    if (( dry )); then printf '    %s$ %s%s\n' "$D" "$*" "$N"; return 0; fi
    "$@"
}
have() { command -v "$1" >/dev/null 2>&1; }
record() { # record kind path [backup] for uninstall.sh
    (( dry )) && return 0
    mkdir -p "$(dirname "$manifest")"
    local l; l="$(printf '%s\t%s\t%s' "$1" "$2" "${3:-}")"
    grep -qxF -- "$l" "$manifest" 2>/dev/null || printf '%s\n' "$l" >> "$manifest"   # once, however often it runs
}
fetch() { # fetch URL FILE
    if have curl; then curl -fsSL -o "$2" "$1"; elif have wget; then wget -qO "$2" "$1"; else die "curl or wget is needed"; fi
}

[[ "$(uname -s)" == Linux ]] || die "AnoShell runs on Linux (Wayland)"
[[ $EUID -ne 0 ]] || die "run this as your user, not root (it asks for sudo when installing packages)"

# ── The wizard: on a terminal with no flags, `anos setup` asks the questions
#    and runs this same script (embedded in that `anos`) with the answers. ────
if (( wizard && tty_ok && ! flagged && ! dry )) && [[ -z "${ANO_FROM_WIZARD:-}" && -t 1 ]]; then
    case "$(uname -m)" in x86_64) arch=amd64 ;; aarch64|arm64) arch=arm64 ;; *) arch="" ;; esac
    if [[ -n "$arch" ]] && (have curl || have wget) && have sha256sum && have tar; then
        tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
        rel="${version:-channel-$channel}"
        if fetch "$RELEASES/download/$rel/anoshell-linux-$arch.tar.gz" "$tmp/a.tar.gz" 2>/dev/null \
            && fetch "$RELEASES/download/$rel/SHA256SUMS" "$tmp/SHA256SUMS" 2>/dev/null \
            && (cd "$tmp" && grep " anoshell-linux-$arch.tar.gz\$" SHA256SUMS | sed "s| anoshell-linux-$arch.tar.gz\$| a.tar.gz|" | sha256sum -c --status) \
            && tar -xzf "$tmp/a.tar.gz" -C "$tmp" 2>/dev/null; then
            ano_bin="$(find "$tmp" -type f \( -name anos -o -name ano \) -perm -u+x | head -1)"
            if [[ -n "$ano_bin" ]]; then
                # The wizard needs the terminal as its stdin, not this piped script.
                ANO_FROM_WIZARD=1 "$ano_bin" setup wizard install --channel "$channel" ${version:+--version "$version"} < /dev/tty && exit 0
                rc=$?; [[ $rc -eq 130 ]] && exit 130   # cancelled in the wizard
                warn "the wizard exited ($rc); continuing with plain prompts"
            fi
        else
            note "${D}(no release binaries for the wizard; plain prompts)${N}"
        fi
    fi
fi

printf '%sAnoShell installer%s  %s%s%s\n' "$B" "$N" "$D" "${version:-$channel channel}" "$N"
(( dry )) && note "dry run: nothing is changed"

# ── 1. Dependencies ───────────────────────────────────────────────────────
# command → package per manager (pacman apt dnf zypper); checked against the
# repos before installing, so a name a distro lacks is only listed.
deps_table=(
    "qs        quickshell   quickshell      quickshell      quickshell"
    "awww      awww         awww            awww            awww"
    "matugen   matugen      matugen         matugen         matugen"
    "jq        jq           jq              jq              jq"
    "brightnessctl brightnessctl brightnessctl brightnessctl brightnessctl"
    "nmcli     networkmanager network-manager NetworkManager NetworkManager"
    "cliphist  cliphist     cliphist        cliphist        cliphist"
    "wl-copy   wl-clipboard wl-clipboard    wl-clipboard    wl-clipboard"
    "curl      curl         curl            curl            curl"
    "openssl   openssl      openssl         openssl         openssl"
    "ip        iproute2     iproute2        iproute         iproute2"
    "notify-send libnotify  libnotify-bin   libnotify       libnotify-tools"
    "python3   python       python3         python3         python3"
    "xdg-open  xdg-utils    xdg-utils       xdg-utils       xdg-utils"
    "git       git          git             git             git"
)
where_to_get() {
    case "$1" in
        quickshell) echo "quickshell: https://quickshell.org/docs/v0.3.1/guide/install-setup/ (Fedora COPR errornointernet/quickshell, Ubuntu PPA avengemedia/danklinux, openSUSE OBS home:AvengeMedia:danklinux, or build)" ;;
        awww) echo "awww: https://codeberg.org/LGFae/awww" ;;
        matugen) echo "matugen: https://github.com/InioX/matugen (releases, or cargo install matugen)" ;;
        cliphist) echo "cliphist: https://github.com/sentriz/cliphist" ;;
        *) echo "$1" ;;
    esac
}
# Recommended: the README's Recommended/Optional rows and the system
# integration map's programs (anos doctor names each feature that lacks one).
# "-" = not packaged there. pi (the AI sidebar's agent) is not a distro
# package: see docs/ai.md.
rec_table=(
    "wpctl       wireplumber    wireplumber     wireplumber     wireplumber"
    "pw-play     pipewire       pipewire-bin    pipewire-utils  pipewire-tools"
    "grim        grim           grim            grim            grim"
    "slurp       slurp          slurp           slurp           slurp"
    "wf-recorder wf-recorder    wf-recorder     wf-recorder     wf-recorder"
    "ffmpeg      ffmpeg         ffmpeg          ffmpeg          ffmpeg"
    "cava        cava           cava            cava            cava"
    "ddcutil     ddcutil        ddcutil         ddcutil         ddcutil"
    "zenity      zenity         zenity          zenity          zenity"
    "trans       translate-shell translate-shell translate-shell translate-shell"
    "qalc        libqalculate   qalc            libqalculate    qalculate"
    "wlsunset    wlsunset       wlsunset        wlsunset        wlsunset"
    "hyprsunset  hyprsunset     hyprsunset      hyprsunset      hyprsunset"
    "qt6ct       qt6ct          qt6ct           qt6ct           qt6ct"
    "udisksctl   udisks2        udisks2         udisks2         udisks2"
    "tesseract   tesseract      tesseract-ocr   tesseract       tesseract-ocr"
    "bwrap       bubblewrap     bubblewrap      bubblewrap      bubblewrap"
    "fd          fd             fd-find         fd-find         fd"
    "lua         lua            lua5.4          lua             lua54"
    "gio         glib2          libglib2.0-bin  glib2           glib2-tools"
    "checkupdates pacman-contrib -              -               -"
)
pkg_step() { # pkg_step "what" table-row… → installs the missing ones
    local what="$1"; shift
    local missing=() row f p
    for row in "$@"; do
        read -r -a f <<< "$row"
        p="${f[$col]:-${f[1]}}"
        [[ "$p" == - ]] && continue
        have "${f[0]}" || missing+=("$p")
    done
    if (( ${#missing[@]} == 0 )); then
        note "all $what programs are installed"
    elif [[ -z "$pm" ]]; then
        warn "no supported package manager (pacman, apt, dnf, zypper); install these yourself:"
        for p in "${missing[@]}"; do note "$(where_to_get "$p")"; done
    else
        local avail=() unavail=()
        for p in "${missing[@]}"; do
            case "$pm" in
                pacman) pacman -Si "$p" >/dev/null 2>&1 ;;
                apt) [[ -n "$(apt-cache policy "$p" 2>/dev/null | awk '/Candidate:/ && $2 != "(none)"')" ]] ;;
                dnf) dnf -q info "$p" >/dev/null 2>&1 ;;
                zypper) zypper -q info "$p" 2>/dev/null | grep -q "^Name" ;;
            esac && avail+=("$p") || unavail+=("$p")
        done
        if (( ${#avail[@]} )); then
            note "missing, from $pm: ${avail[*]}"
            if (( yes )) || ask "Install them with sudo $pm?" y; then
                case "$pm" in
                    pacman) run sudo pacman -S --needed "${avail[@]}" ;;
                    apt) run sudo apt-get install -y "${avail[@]}" ;;
                    dnf) run sudo dnf install -y "${avail[@]}" ;;
                    zypper) run sudo zypper install -y "${avail[@]}" ;;
                esac || warn "the package install failed; continuing (anos doctor will list what's missing)"
            else
                note "skipped"
            fi
        fi
        if (( ${#unavail[@]} )); then
            warn "not in your $pm repos (no third-party repos are added):"
            for p in "${unavail[@]}"; do note "$(where_to_get "$p")"; done
        fi
    fi
}
if (( deps )); then
    step "Dependencies"
    pm="" col=0
    if have pacman; then pm=pacman col=1; elif have apt-get; then pm=apt col=2; elif have dnf; then pm=dnf col=3; elif have zypper; then pm=zypper col=4; fi
    pkg_step required "${deps_table[@]}"
    if (( recommended < 0 )); then
        recommended=0
        if (( tty_ok )); then
            note "${D}recommended: screenshots, recording, OCR, spectrum, night light, external monitors, the AI sidebar's security wall (bubblewrap), …${N}"
            ask "Also install the recommended programs?" n && recommended=1
        fi
    fi
    if (( recommended )); then
        pkg_step recommended "${rec_table[@]}"
        have pi || note "${D}pi (the AI sidebar's optional agent) isn't a distro package: docs/ai.md${N}"
    fi
    note "${D}optional features list their own programs in \`anos doctor\`${N}"
fi
have git || die "git is needed to get the shell"

# ── Your own compositor additions ─────────────────────────────────────────
# $XDG_CONFIG_HOME/anoshell/compositors/<wm>/: the bundled configs load these
# last. Kept by uninstall.sh (only --purge removes them).
ov="$XDG_CONFIG_HOME/anoshell/compositors"
# What was seeded or migrated, once each (anod reads and writes it too).
ov_state="$XDG_STATE_HOME/anoshell/overrides-seeded"
# Before 0.3.1 the Hyprland files were external/hyprland/custom/*.lua in the
# checkout (~/.config/hypr/Ano/custom): edits there kept the checkout from
# updating. Each edited tracked file is copied over (when that one is missing
# or still the template), recorded, and only then put back to the checkout's
# version. Other files there are left alone: the bundled config loads only the
# six names.
migrate_hypr_custom() {
    [[ -d "$dir/.git" && -d "$dir/external/hyprland/custom" ]] || return 0
    local line st p f dst name
    while IFS= read -r line; do
        st="${line:0:2}" p="${line:3}"; f="$dir/$p"; name="${p##*/}"; dst="$ov/hyprland/$name"
        [[ -f "$f" ]] || continue
        if [[ "$st" == "??" ]]; then
            note "${D}$p isn't loaded any more (only env, execs, general, rules, colors and keybinds.lua are, from ${ov/#$HOME/\~}/hyprland); left in the checkout: move its lines there, then remove it to let updates through${N}"
            continue
        fi
        if [[ ! -e "$dst" ]] || git -C "$dir" show "HEAD:$p" 2>/dev/null | cmp -s - "$dst"; then
            run mkdir -p "$ov/hyprland" "$(dirname "$ov_state")"; run cp -- "$f" "$dst"
            (( dry )) || grep -qxF "legacy-hyprland/$name" "$ov_state" 2>/dev/null || echo "legacy-hyprland/$name" >> "$ov_state"
            note "your edited $p is now ${dst/#$HOME/\~} (the bundled Hyprland config loads it from there)"
        elif ! cmp -s -- "$f" "$dst"; then
            warn "your edited $p differs from ${dst/#$HOME/\~}: both kept; copy what you need into the latter (the checkout stays as it is)"
            continue
        fi
        run git -C "$dir" checkout --quiet HEAD -- "$p"
    done < <(git -C "$dir" status --porcelain --untracked-files=all -- external/hyprland/custom 2>/dev/null)
}

# ── 2. The shell checkout ─────────────────────────────────────────────────
step "AnoShell at $dir"
[[ -f "$dir/shell.qml" ]] && migrate_hypr_custom
ref="${version:-$([[ $channel == dev ]] && echo dev || echo main)}"
if [[ -f "$dir/shell.qml" && -d "$dir/.git" ]]; then
    if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]]; then
        warn "it has local changes; left as it is (update it with \`anos setup update\`)"
    elif [[ -n "$version" ]]; then
        run git -C "$dir" fetch --tags --quiet origin && run git -C "$dir" -c advice.detachedHead=false checkout --quiet "$version"
    else
        run git -C "$dir" fetch --quiet origin "$ref" && run git -C "$dir" checkout --quiet "$ref" && run git -C "$dir" merge --ff-only --quiet "origin/$ref" \
            || warn "couldn't fast-forward to origin/$ref; left as it is"
    fi
elif [[ -e "$dir" ]]; then
    die "$dir exists but isn't an AnoShell checkout; move it aside and run this again"
else
    run mkdir -p "$(dirname "$dir")"
    if [[ -n "$version" ]]; then
        run git -c advice.detachedHead=false clone --quiet --branch "$version" -- "$REPO" "$dir"
    else
        run git clone --quiet --branch "$ref" -- "$REPO" "$dir"
    fi
    record checkout "$dir"
fi
# A link to the checkout's hyprland folder from an older install
# (~/.config/hypr/Ano): nothing loads it now. uninstall.sh still puts back
# what it replaced.
if [[ -L "$XDG_CONFIG_HOME/hypr/Ano" && "$(readlink -f "$XDG_CONFIG_HOME/hypr/Ano")" == "$(readlink -f "$dir")"/* ]]; then
    run rm -f -- "$XDG_CONFIG_HOME/hypr/Ano"; note "removed the old ~/.config/hypr/Ano link (your additions are in ${ov/#$HOME/\~})"
fi

# ── 3. anod + anos ─────────────────────────────────────────────────────────
step "anod and the anos command"
if (( dry )); then
    run env ANO_CHANNEL="$channel" ${version:+ANO_RELEASE="$version"} "$dir/anod/install.sh"
else
    env ANO_CHANNEL="$channel" ${version:+ANO_RELEASE="$version"} "$dir/anod/install.sh" || die "installing anod failed"
fi
bin="${PREFIX:-$HOME/.local}/bin"
record file "$bin/anos"; record file "$bin/anod"
# Your compositor additions: each template once, legacy edits (the git stash of
# an older `anos setup update --force` too) copied over once; never over a
# file of yours. anod does the same at every start.
if (( dry )); then run "$bin/anos" setup overrides "$dir"
else "$bin/anos" setup overrides "$dir" | sed 's/^compositor overrides: /    /' || warn "couldn't create your compositor additions; anod does when it starts"; fi
if [[ "$XDG_CONFIG_HOME" != "$HOME/.config" ]]; then
    note "${D}mango reads your additions from ~/.config/anoshell/compositors/mango/custom.conf (it doesn't expand \$XDG_CONFIG_HOME): link it to ${ov/#$HOME/\~}/mango/custom.conf if you use mango${N}"
fi
record file "${XDG_DATA_HOME:-$HOME/.local/share}/applications/anoshell-settings.desktop"

# ── 4. Compositor configs ─────────────────────────────────────────────────
# name → command, then bundled source → target pairs (relative to external/
# and $XDG_CONFIG_HOME). Nothing users edit is linked: their additions are in
# $XDG_CONFIG_HOME/anoshell/compositors (above).
declare -A comp_cmd=([hyprland]=Hyprland [niri]=niri [sway]=sway [mango]=mango [labwc]=labwc [umbriel]=umbriel)
comp_files() {
    case "$1" in
        hyprland) echo "hyprland/hyprland.lua hypr/hyprland.lua" ;;
        niri) echo "niri/ano.kdl niri/config.kdl" ;;
        sway) echo "sway/ano.conf sway/config" ;;
        mango) echo "mango/ano.conf mango/config.conf" ;;
        labwc) for f in rc.xml autostart shutdown environment; do echo "labwc/$f labwc/$f"; done ;;
        umbriel) echo "umbriel/ano.toml umbriel/config.toml" ;;
    esac
}
declare -A linked_now=()   # compositors linked to the bundled config in this run
link_bundled() { # link_bundled NAME
    local src dst stamp; stamp="$(date +%Y%m%d-%H%M%S)"
    linked_now[$1]=1
    while read -r src dst; do
        src="$dir/external/$src"; dst="$XDG_CONFIG_HOME/$dst"
        [[ -e "$src" ]] || { warn "missing in the checkout: $src"; continue; }
        if [[ -L "$dst" && "$(readlink -f "$dst")" == "$(readlink -f "$src")" ]]; then note "$dst already links to the bundled one"; continue; fi
        run mkdir -p "$(dirname "$dst")"
        if [[ -e "$dst" || -L "$dst" ]]; then
            local b="$dst.ano-backup-$stamp" n=1
            while [[ -e "$b" || -L "$b" ]]; do b="$dst.ano-backup-$stamp-$n"; n=$((n + 1)); done   # never over an older backup
            # Recorded first: an install that dies after the move still gets it back.
            record compositor "$dst" "$b"
            run mv -- "$dst" "$b"
            note "your $dst is kept as $b"
        else
            record compositor "$dst"
        fi
        run ln -s -- "$src" "$dst"
    done < <(comp_files "$1")
    # labwc has no include: it reads every environment.d/*.env next to its
    # environment file, so a link there reaches your custom.env.
    if [[ "$1" == labwc ]]; then
        dst="$XDG_CONFIG_HOME/labwc/environment.d/anoshell-custom.env"
        if [[ ! -e "$dst" && ! -L "$dst" ]]; then
            run mkdir -p "$(dirname "$dst")"; run ln -s -- "$ov/labwc/custom.env" "$dst"; record file "$dst"
        fi
    fi
}
# The bundled configs include anod's generated binds (one set for every
# compositor); seed them now so the first login has them (anod rewrites them
# from Settings → Keybinds).
seeded=0
seed_binds() { # seed_binds NAME
    local src dst
    case "$1" in
        hyprland) src=hyprland/ano-binds.lua dst=hypr/ano-managed-binds.lua ;;
        niri) src=niri/ano-binds.kdl dst=niri/ano-managed-binds.kdl ;;
        sway|mango) src="$1/ano-binds.conf" dst="$1/ano-managed-binds.conf" ;;
        umbriel) src=umbriel/ano-binds.toml dst=umbriel/ano-managed-binds.toml ;;
        *) return 0 ;;
    esac
    dst="$XDG_CONFIG_HOME/$dst"
    [[ -e "$dst" ]] && return 0
    run mkdir -p "$(dirname "$dst")"
    run cp -- "$dir/external/$src" "$dst" && record file "$dst"
    seeded=1
}
# Your own config keeps working with AnoShell's settings (displays, cursor,
# corners, scrolling) through one include at its END, so ours wins. Added once,
# with a marker line; uninstall.sh removes exactly these lines.
inc_lines() { # inc_lines NAME → config path, marker, include line (tab-separated)
    case "$1" in
        hyprland) printf '%s\t%s\t%s\n' "$XDG_CONFIG_HOME/hypr/hyprland.lua" "-- AnoShell's managed settings (anos setup uninstall removes these two lines)" \
            'pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/ano-managed.lua") -- ano displays and cursor' ;;
        niri) printf '%s\t%s\t%s\n' "$XDG_CONFIG_HOME/niri/config.kdl" "// AnoShell's managed settings (anos setup uninstall removes these two lines)" \
            'include optional=true "ano-managed.kdl"' ;;
        sway) printf '%s\t%s\t%s\n' "$XDG_CONFIG_HOME/sway/config" "# AnoShell's managed settings (anos setup uninstall removes these two lines)" \
            "include $XDG_CONFIG_HOME/sway/ano-managed.con[f]" ;;
        mango) printf '%s\t%s\t%s\n' "$XDG_CONFIG_HOME/mango/config.conf" "# AnoShell's managed settings (anos setup uninstall removes these two lines)" \
            "source_optional=$XDG_CONFIG_HOME/mango/ano-managed.conf" ;;
    esac
}
add_includes() { # add_includes NAME
    local path marker line
    IFS=$'\t' read -r path marker line < <(inc_lines "$1") || return 0
    [[ -n "$path" ]] || return 0
    if [[ ! -f "$path" ]]; then note "$1: no ${path/#$HOME/\~} to add AnoShell's include to"; return 0; fi
    if [[ -L "$path" ]]; then note "$1: ${path/#$HOME/\~} is a link; not editing it"; return 0; fi
    if [[ -n "${linked_now[$1]:-}" ]]; then note "$1: uses the bundled config, which loads AnoShell's settings itself"; return 0; fi
    # this line, or an older install's
    if grep -qE 'ano-managed\.(lua|kdl|con)' "$path"; then note "$1: ${path/#$HOME/\~} already includes AnoShell's settings"; return 0; fi
    local stamp; stamp="$(date +%Y%m%d-%H%M%S)"
    run cp -p -- "$path" "$path.ano-backup-$stamp"
    if (( dry )); then note "would add to the end of ${path/#$HOME/\~}: $line"; return 0; fi
    # Recorded before the file changes: an install that dies halfway is still undone.
    local nl=0
    if [[ -s "$path" && -n "$(tail -c1 -- "$path")" ]]; then nl=1; record newline "$path"; fi  # uninstall.sh takes it off again
    record line "$path" "$marker"; record line "$path" "$line"
    if (( nl )); then printf '\n' >> "$path"; fi   # end the last line
    printf '%s\n%s\n' "$marker" "$line" >> "$path"
    note "added AnoShell's include to the end of ${path/#$HOME/\~} (backup: ${path/#$HOME/\~}.ano-backup-$stamp)"
}
if (( ${#compositors[@]} )) || (( ask_compositors )); then
    step "Compositor configs"
    if (( ${#compositors[@]} )); then
        for c in "${compositors[@]}"; do
            [[ -n "${comp_cmd[$c]:-}" ]] || { warn "unknown compositor $c"; continue; }
            link_bundled "$c"; seed_binds "$c"
        done
    else
        found=0
        for c in hyprland niri sway mango labwc umbriel; do
            have "${comp_cmd[$c]}" || continue
            found=1
            if ask "Use AnoShell's bundled $c config? (yours is moved aside and restored by uninstall.sh)" n; then
                link_bundled "$c"; seed_binds "$c"
            else
                note "$c: add \`anos start\` to its startup yourself (docs: Installation)"
            fi
        done
        (( found )) || note "no supported compositor found (Hyprland, niri, sway, mango, labwc, Umbriel)"
    fi
    # Your keybind changes from an earlier install: render them into the seeded
    # files (without reloading a running compositor).
    if (( seeded && ! dry )) && [[ -f "$XDG_CONFIG_HOME/anoshell/keybinds.json" && -x "$bin/anos" ]]; then
        env -u HYPRLAND_INSTANCE_SIGNATURE -u SWAYSOCK -u MANGO_INSTANCE_SIGNATURE "$bin/anos" keybinds apply >/dev/null || warn "couldn't apply your keybind changes; Settings → Keybinds does on its next change"
    fi
fi

# Your own configs (not the bundled ones) get the include line at their end.
if (( includes )); then
    for c in hyprland niri sway mango; do
        have "${comp_cmd[$c]}" || continue
        add_includes "$c"
    done
fi

# ── How AnoShell starts ───────────────────────────────────────────────────
# The compositor's autostart (`anos start`, in every bundled config) or systemd
# user units started with the graphical session. With the units enabled,
# `anos start` defers to them, so the autostart lines can stay.
if (( service < 0 )); then
    service=0
    if (( tty_ok && live )) && have systemctl; then
        note "AnoShell can start from your compositor's autostart (\`anos start\`) or as systemd user services."
        ask "Start it as systemd user services (anod.service, anoshell.service)?" n && service=1
    fi
fi
if (( service )); then
    step "systemd user services"
    if (( ! live )); then skipped "anos setup service enable"
    elif ! have systemctl; then warn "no systemctl: AnoShell starts from your compositor's autostart (\`anos start\`)"
    elif (( dry )); then run "$bin/anos" setup service enable
    elif "$bin/anos" setup service enable; then
        record service "${XDG_CONFIG_HOME}/systemd/user/anoshell.service"
    else warn "couldn't enable the services; AnoShell starts from your compositor's autostart"; fi
fi

# ── Agent skill ───────────────────────────────────────────────────────────
# Teaches coding agents (Claude Code, Codex, Pi, others reading ~/.agents) how
# to manage this AnoShell: one SKILL.md in the checkout, linked where each
# agent looks. Links only for agents that are set up; never over a real folder.
if (( agentskill )) && [[ -f "$dir/agent-skill/anoshell/SKILL.md" ]]; then
    step "Agent skill"
    for home in "$HOME/.claude" "$HOME/.codex" "$HOME/.pi/agent" "$HOME/.agents"; do
        [[ -d "$home" || "$home" == "$HOME/.agents" ]] || continue
        link="$home/skills/anoshell"
        if [[ -e "$link" && ! -L "$link" ]]; then note "kept your own ${link/#$HOME/\~}"; continue; fi
        run mkdir -p "$home/skills"
        run ln -sfn "$dir/agent-skill/anoshell" "$link"
        note "linked ${link/#$HOME/\~}"
    done
fi

# ── 5. Check ──────────────────────────────────────────────────────────────
step "Check"
if (( dry )); then note "(dry run: anos doctor skipped)"
elif (( ! live )); then skipped "anos doctor"
elif have anos || [[ -x "$bin/anos" ]]; then
    "${bin}/anos" doctor || warn "anos doctor reported problems: see above"
fi
printf '\n%sDone.%s Start it with %sanos start%s (your compositor'"'"'s startup does it with the bundled configs).\n' "$G" "$N" "$B" "$N"
printf '%sUninstall:%s curl -fsSL https://anoshell.anorebel.net/u | bash   (or anos setup uninstall)\n' "$D" "$N"
