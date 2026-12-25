#!/usr/bin/env bash
# AnoShell uninstaller. Plain bash; `anos setup uninstall` runs this same script
# (embedded in `anos`).
#
#   curl -fsSL https://anoshell.anorebel.net/u | bash
#   bash uninstall.sh [--purge] [--yes] [--dry-run]
#
# By default it removes the program and keeps your settings:
#   - undoes what AnoShell changed in your own files: its include lines in the
#     Hyprland/niri configs (anos keybinds migrate --revert), its marked blocks in
#     kitty, Ghostty, foot, Alacritty and shell rc files, its block in gtk.css,
#     its Qt colour scheme lines, the share picker line in xdph.conf;
#   - resets the cursor and icon theme settings that point at AnoShell's
#     generated themes, then removes those themes;
#   - deletes files only it writes (ano-managed.* compositor includes, the
#     hyprtoolkit/Kvantum/qtquickcontrols2 files it generated);
#   - puts back the compositor configs the installer replaced;
#   - removes the shell checkout, anod/anos, the Settings launcher and caches.
# --purge also removes your settings and history: $XDG_CONFIG_HOME/anoshell
# (with your compositor additions in its compositors/ folder),
# $XDG_STATE_HOME/{anoshell,ano}, $XDG_DATA_HOME/anoshell (asked separately).
# Never touched: your *.ano-backup* / *.bak-* files (listed at the end),
# ~/.face, downloaded wallpapers, the standalone reader's data, ~/.cache/wal.
#
# Flags:
#   --purge     also remove settings, state and history
#   --yes       don't ask (needed when there is no terminal)
#   --dir PATH  the checkout (default ~/.config/quickshell/ano)
#   --dry-run   print what would be done, change nothing
#
# Steps that act on the running session run when HOME, XDG_RUNTIME_DIR and
# DBUS_SESSION_BUS_ADDRESS are all the login's, or all moved (a sandbox); for
# a mix (e.g. only HOME moved) it skips
# gsettings, systemctl, `anos stop` (qs kill), `anos keybinds migrate --revert`
# (it reloads the compositor) and the runtime-dir cleanup, and says so;
# $ZDOTDIR outside a moved HOME is ignored.
set -euo pipefail

yes=0 purge=0 dry=0 dir=""
while (( $# )); do
    case "$1" in
        --purge) purge=1 ;;
        --yes|-y) yes=1 ;;
        --dir) dir="${2:-}"; shift ;;
        --dry-run) dry=1 ;;
        -h|--help) sed -n '2,/^set -euo/{/^#/s/^# \{0,1\}//p}' "${BASH_SOURCE[0]:-/dev/null}" 2>/dev/null || true; exit 0 ;;
        *) echo "uninstall.sh: unknown flag $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
C="$XDG_CONFIG_HOME"
dir="${dir:-$C/quickshell/ano}"
bin="${PREFIX:-$HOME/.local}/bin"
manifest="$XDG_STATE_HOME/anoshell/install-manifest"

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
tty_ok=0; { exec 3</dev/tty; } 2>/dev/null && tty_ok=1
ask() { # ask "question" default → 0 for yes; --yes answers the default
    local q="$1" def="$2" a
    if (( yes )); then [[ "$def" == y ]]; return; fi
    (( tty_ok )) || return 1
    printf '    %s [%s] ' "$q" "$([[ $def == y ]] && echo Y/n || echo y/N)" > /dev/tty
    IFS= read -r a <&3 || a=""
    a="${a:-$def}"; [[ "$a" =~ ^[Yy] ]]
}
run() { if (( dry )); then printf '    %s$ %s%s\n' "$D" "$*" "$N"; return 0; fi; "$@"; }
have() { command -v "$1" >/dev/null 2>&1; }
rmf() { [[ -e "$1" || -L "$1" ]] || return 0; run rm -rf -- "$1"; (( dry )) || note "removed ${1/#$HOME/\~}"; }
# Rewrite a file through a filter (an awk program), only when it changes.
rewrite() { # rewrite FILE AWK-PROGRAM [awk -v args…]
    local f="$1" prog="$2"; shift 2
    [[ -f "$f" ]] || return 0
    local tmp; tmp="$(mktemp)"
    awk "$@" "$prog" "$f" > "$tmp"
    if cmp -s "$tmp" "$f"; then rm -f "$tmp"; return 0; fi
    if (( dry )); then note "would edit ${f/#$HOME/\~}"; rm -f "$tmp"; return 0; fi
    cat "$tmp" > "$f"; rm -f "$tmp"   # in place, through a symlink if it is one
    note "edited ${f/#$HOME/\~}"
}

[[ $EUID -ne 0 ]] || die "run this as your user, not root"
packaged=0
[[ ! -f "$dir/shell.qml" && -d /etc/xdg/quickshell/ano ]] && packaged=1

printf '%sAnoShell uninstaller%s\n' "$B" "$N"
(( dry )) && note "dry run: nothing is changed"
note "removes: the shell, anod/anos, the Settings launcher, AnoShell's changes to your files, its generated themes and caches"
if (( purge )); then note "and (--purge): your AnoShell settings, state and history"
else note "keeps: your settings, history and compositor additions ($C/anoshell, $XDG_STATE_HOME/anoshell, $XDG_DATA_HOME/anoshell); --purge removes them"; fi
(( packaged )) && note "the shell itself came from a package: remove that with your package manager (e.g. sudo pacman -R anoshell)"
if ! (( dry )); then
    (( yes || tty_ok )) || die "no terminal to confirm on: pass --yes (or --dry-run to see the steps)"
    (( yes )) || ask "Uninstall AnoShell?" n || { echo "nothing done"; exit 1; }
fi

# ── 1. Stop it ────────────────────────────────────────────────────────────
step "Stopping AnoShell"
ano_cmd=""
for c in "$bin/anos" "$(command -v anos 2>/dev/null || true)" /usr/bin/anos "$bin/ano"; do [[ -n "$c" && -x "$c" ]] && { ano_cmd="$c"; break; }; done
if (( ! live )); then skipped "anos stop"
elif [[ -n "$ano_cmd" ]]; then run "$ano_cmd" stop >/dev/null 2>&1 || true; note "stopped"; else note "anos not found; nothing to stop"; fi

# The systemd user units (anos setup service enable): disabled, then removed.
for u in anod.service anoshell.service; do
    f="$C/systemd/user/$u"
    [[ -f "$f" ]] && grep -q '^# Written by `anos setup service enable`' "$f" || continue
    if (( ! live )); then skipped "systemctl --user disable --now $u"
    elif have systemctl; then run systemctl --user disable --now "$u" >/dev/null 2>&1 || true; fi
    rmf "$f"; units_removed=1
done
if [[ -n "${units_removed:-}" ]] && (( live )) && have systemctl; then run systemctl --user daemon-reload || true; fi

# ── 2. Undo its changes to your files (while settings and ano still exist) ──
step "Undoing AnoShell's changes to your files"
# Keybinds: the include lines and moved binds in hyprland.lua / niri config.kdl.
if [[ -f "$C/anoshell/keybinds-migration.json" ]]; then
    # It reloads the running compositor (hyprctl reload): the real session's.
    if (( ! live )); then skipped "anos keybinds migrate --revert (and its compositor reload)"
    elif [[ -n "$ano_cmd" ]]; then
        if (( dry )); then note "would run: anos keybinds migrate --revert"
        elif "$ano_cmd" keybinds migrate --revert; then :
        elif ask "Your compositor config changed since the keybinds were moved. Revert anyway (your edited copy is kept as *.edited-<time>)?" n; then
            "$ano_cmd" keybinds migrate --revert --force || warn "keybinds revert failed: see ~/.config/anoshell/keybinds-migration.json"
        else warn "keybinds left as they are; run \`anos keybinds migrate --revert --force\` before removing anos to undo them"; fi
    else warn "keybinds were moved into ano-managed files but anos is missing: restore your compositor config from its *.ano-backup-<time> copy"; fi
fi
# Marked blocks: terminal colours and looks, prompt lines. A ZDOTDIR outside a
# moved HOME belongs to the real session, not to this tree.
zdot="${ZDOTDIR:-$HOME}"
if (( moved )) && [[ "$zdot" != "$HOME" && "$zdot" != "$HOME"/* ]]; then zdot="$HOME"; fi
strip_marked='
    skip && ($0 == "[main]" || $0 == "[general]" || index($0, "/anoshell/generated/terminal/")) { next }
    { skip = 0 }
    /^# anoshell-(colors|look|prompt): added by AnoShell/ { skip = 1; next }
    { print }'
for f in "$C/kitty/kitty.conf" "$C/ghostty/config" "$C/ghostty/config.ghostty" "$C/foot/foot.ini" "$C/alacritty/alacritty.toml" "$C/alacritty.toml" "$HOME/.alacritty.toml" \
         "$zdot/.zshrc" "$HOME/.bashrc" "$C/fish/config.fish"; do
    [[ -f "$f" ]] && grep -q '^# anoshell-\(colors\|look\|prompt\): added by AnoShell' "$f" || continue
    rewrite "$f" "$strip_marked"
    # A terminal config AnoShell created only for its block is empty now: remove
    # it (never a shell rc file).
    case "$f" in *rc|*config.fish) continue ;; esac
    if (( ! dry )) && [[ -f "$f" ]] && ! grep -q '[^[:space:]]' "$f"; then rmf "$f"; fi
done
# gtk.css: drop the colour block; a file that was a link becomes the link again.
for g in "$C/gtk-3.0/gtk.css" "$C/gtk-4.0/gtk.css"; do
    [[ -f "$g" && ! -L "$g" ]] && grep -qF '/* >>> AnoShell colours' "$g" || continue
    body="$(awk 'index($0, "/* >>> AnoShell colours") { skip = 1; next } skip && index($0, "/* <<< AnoShell colours <<< */") { skip = 0; next } !skip { print }' "$g")"
    if [[ "$body" == "/* AnoShell: this file was a link to "* ]] && [[ -z "$(printf '%s\n' "$body" | sed -n '3,$p' | tr -d '[:space:]')" ]]; then
        target="$(printf '%s\n' "$body" | head -1 | sed 's|^/\* AnoShell: this file was a link to ||; s| \*/$||')"
        run rm -f -- "$g"; run ln -s -- "$target" "$g"; note "${g/#$HOME/\~} is a link to $target again"
    elif [[ -z "$(printf '%s' "$body" | tr -d '[:space:]')" ]]; then
        if [[ -f "$g.ano-backup" ]]; then run mv -- "$g.ano-backup" "$g"; note "restored ${g/#$HOME/\~} from its .ano-backup"
        else rmf "$g"; fi
    else
        if (( dry )); then note "would edit ${g/#$HOME/\~}"; else printf '%s\n' "$body" > "$g"; note "edited ${g/#$HOME/\~}"; fi
    fi
done
# Qt: the colour scheme it points qt5ct/qt6ct at.
for q in qt5ct qt6ct; do
    f="$C/$q/$q.conf"
    if [[ -f "$f" ]] && grep -q '^color_scheme_path=.*/anoshell\.conf$' "$f"; then
        rewrite "$f" '/^color_scheme_path=.*\/anoshell\.conf$/ { next } /^custom_palette=true$/ { next } { print }'
    fi
    rmf "$C/$q/colors/anoshell.conf"
done
# Files only AnoShell writes.
rmf "$C/Kvantum/AnoColors"
[[ -f "$C/Kvantum/kvantum.kvconfig" ]] && grep -qx 'theme=AnoColors' "$C/Kvantum/kvantum.kvconfig" \
    && [[ "$(grep -cv '^\(\[General\]\|theme=AnoColors\|\)$' "$C/Kvantum/kvantum.kvconfig")" == 0 ]] && rmf "$C/Kvantum/kvantum.kvconfig"
[[ -f "$C/hypr/hyprtoolkit.conf" ]] && head -1 "$C/hypr/hyprtoolkit.conf" | grep -q '^# Generated by ano applycolor.sh' && rmf "$C/hypr/hyprtoolkit.conf"
# qtquickcontrols2.conf carries no marker: only a file with exactly the keys it writes.
qc="$C/qtquickcontrols2.conf"
if [[ -f "$qc" ]] && grep -qx 'Style=Material' "$qc" \
    && [[ "$(grep -cv '^\(\[Controls\]\|Style=Material\|\[Material\]\|Theme=\(Dark\|Light\)\|Accent=#.*\|Primary=#.*\|Background=#.*\|Foreground=#.*\|\)$' "$qc")" == 0 ]]; then rmf "$qc"; fi
# Share picker (xdph.conf): the line pointing at the checkout.
xd="$C/hypr/xdph.conf"
[[ -f "$xd" ]] && grep -q "custom_picker_binary.*quickshell/ano/scripts/share-picker" "$xd" \
    && rewrite "$xd" 'index($0, "custom_picker_binary") && index($0, "quickshell/ano/scripts/share-picker") { next } { print }'
# Compositor includes it writes. Hyprland's and niri's includes are optional
# (pcall / optional=true) and mango's source_optional; a sway include is the
# user's own line, so that file stays while something includes it.
# labwc reads your custom.env through this link (install.sh).
[[ -L "$C/labwc/environment.d/anoshell-custom.env" && "$(readlink "$C/labwc/environment.d/anoshell-custom.env")" == "$C/anoshell/compositors/"* ]] && rmf "$C/labwc/environment.d/anoshell-custom.env"
[[ -d "$C/labwc/environment.d" ]] && (( ! dry )) && rmdir "$C/labwc/environment.d" 2>/dev/null || true
for m in "$C/hypr/ano-managed.lua" "$C/hypr/ano-managed-binds.lua" "$C/niri/ano-managed.kdl" "$C/niri/ano-managed-binds.kdl" "$C/mango/ano-managed.conf" "$C/mango/ano-managed-binds.conf" "$C/sway/ano-managed-binds.conf" "$C/umbriel/ano-managed-binds.toml" "$C/hypr/ano-managed-gestures.lua" "$C/sway/ano-managed-gestures.conf" "$C/umbriel/ano-managed-gestures.toml"; do rmf "$m"; done
if [[ -f "$C/sway/ano-managed.conf" ]]; then
    if grep -rqs --exclude=ano-managed.conf 'ano-managed.conf' "$C/sway"; then warn "${C/#$HOME/\~}/sway/ano-managed.conf kept: your sway config includes it (remove the include, then the file)"
    else rmf "$C/sway/ano-managed.conf"; fi
fi
# Cursor and icon theme settings pointing at AnoShell's generated themes.
if (( ! live )); then skipped "gsettings reset of the cursor and icon themes"
elif have gsettings; then
    for k in cursor-theme icon-theme; do
        v="$(gsettings get org.gnome.desktop.interface "$k" 2>/dev/null | tr -d "'")" || continue
        if [[ "$v" == anoshell* ]]; then run gsettings reset org.gnome.desktop.interface "$k"; note "reset the $k setting (was $v)"; fi
    done
fi
for s in "$C/gtk-3.0/settings.ini" "$C/gtk-4.0/settings.ini"; do
    [[ -f "$s" ]] && grep -q '^gtk-cursor-theme-name *= *anoshell' "$s" && rewrite "$s" '/^gtk-cursor-theme-name *= *anoshell/ { next } { print }'
done
for q in qt5ct qt6ct; do
    [[ -f "$C/$q/$q.conf" ]] && grep -q '^icon_theme=anoshell' "$C/$q/$q.conf" && rewrite "$C/$q/$q.conf" '/^icon_theme=anoshell/ { next } { print }'
done
shopt -s nullglob
for t in "$XDG_DATA_HOME"/icons/anoshell-* "$XDG_DATA_HOME"/icons/.anoshell-*; do rmf "$t"; done
shopt -u nullglob

# ── 3. Compositor configs the installer replaced ──────────────────────────
if [[ -f "$manifest" ]]; then
    step "Compositor configs"
    # Configs it replaced first: a backup moved back may hold the include lines
    # an earlier install appended (before that config was replaced), so the
    # lines go after.
    # Newest record first, one restore per path: a reinstall over a config you
    # changed after the first install moved your newer one aside last.
    declare -A done_path=() edited=()
    while IFS=$'\t' read -r kind path backup; do
        [[ "$kind" == compositor && -z "${done_path[$path]:-}" ]] || continue
        have_backup=0; [[ -n "$backup" && ( -e "$backup" || -L "$backup" ) ]] && have_backup=1
        if [[ -L "$path" && "$(readlink -f "$path")" == "$(readlink -f "$dir")"/* ]]; then
            done_path[$path]=1
            run rm -f -- "$path"
            if (( have_backup )); then run mv -- "$backup" "$path"; note "restored your ${path/#$HOME/\~}"
            else note "removed the link ${path/#$HOME/\~}"; fi
        elif [[ ! -e "$path" && ! -L "$path" ]]; then
            # An install that died between moving yours aside and linking ours.
            (( have_backup )) || continue
            done_path[$path]=1
            run mv -- "$backup" "$path"; note "restored your ${path/#$HOME/\~}"
        elif (( have_backup )); then
            done_path[$path]=1
            warn "${path/#$HOME/\~} isn't the installer's link any more; left as it is (your old one: ${backup/#$HOME/\~})"
        fi
    done < <(tac -- "$manifest")
    # Lines the installer appended to your own config: remove exactly those,
    # and the newline it added to end a last line that had none (only where
    # its lines were still there to remove).
    while IFS=$'\t' read -r kind path backup; do
        [[ -f "$path" && ! -L "$path" ]] || continue
        if [[ "$kind" == line ]] && grep -qxF -- "$backup" "$path"; then
            edited[$path]=1
            if (( dry )); then note "would remove from ${path/#$HOME/\~}: $backup"
            else
                tmp="$(mktemp)"; grep -vxF -- "$backup" "$path" > "$tmp" || true
                cat -- "$tmp" > "$path"; rm -f -- "$tmp"
                note "removed AnoShell's line from ${path/#$HOME/\~}"
            fi
        fi
    done < "$manifest"
    while IFS=$'\t' read -r kind path backup; do
        [[ "$kind" == newline && -n "${edited[$path]:-}" && -f "$path" && ! -L "$path" ]] || continue
        (( dry )) && continue
        [[ -s "$path" && -z "$(tail -c1 -- "$path")" ]] && truncate -s -1 -- "$path"
    done < "$manifest"
fi

# Agent skill links into the checkout (install.sh "Agent skill").
for link in "$HOME/.claude/skills/anoshell" "$HOME/.codex/skills/anoshell" "$HOME/.pi/agent/skills/anoshell" "$HOME/.agents/skills/anoshell"; do
    if [[ -L "$link" && "$(readlink "$link")" == "$dir"/* ]]; then run rm -f -- "$link"; note "removed the agent skill link ${link/#$HOME/\~}"; fi
done

# ── 4. The program ────────────────────────────────────────────────────────
step "Removing AnoShell"
if (( ! packaged )) && [[ -d "$dir" ]]; then
    keep=0
    if [[ -d "$dir/.git" ]]; then
        # A stash too: an older `anos setup update --force` put your edits there.
        if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]] || [[ -n "$(git -C "$dir" log --branches --not --remotes --oneline 2>/dev/null | head -1)" ]] \
            || [[ -n "$(git -C "$dir" stash list 2>/dev/null | head -1)" ]]; then
            warn "the checkout has local changes, unpushed commits or stashed changes (git stash list)"
            ask "Remove ${dir/#$HOME/\~} anyway?" n || keep=1
        fi
    fi
    (( keep )) && note "kept ${dir/#$HOME/\~}" || rmf "$dir"
fi
rmf "$bin/anos"; rmf "$bin/anod"
# The CLI's name before 0.2, when it is ours.
[[ -x "$bin/ano" ]] && grep -aq 'ano/anod/internal' "$bin/ano" 2>/dev/null && rmf "$bin/ano"
rmf "$XDG_DATA_HOME/applications/anoshell-settings.desktop"
rmf "$XDG_CACHE_HOME/anoshell"; rmf "$XDG_CACHE_HOME/quickshell/anoshell"; rmf "$XDG_CACHE_HOME/anospot"
# The shell's temp images: Directories.qml uses /tmp/quickshell-anoshell (only
# the real session's: never from a moved HOME), and TMPDIR's in older builds.
(( moved || ! live )) || rmf /tmp/quickshell-anoshell
if (( live )); then
    rmf "${TMPDIR:-/tmp}/quickshell-anoshell"
    if [[ -n "${XDG_RUNTIME_DIR:-}" ]]; then
        for r in ano anoshell anoSpot anoshell-greeted anoshell-scale-reload; do rmf "$XDG_RUNTIME_DIR/$r"; done
    fi
else skipped "removing \$XDG_RUNTIME_DIR/ano* and \$TMPDIR/quickshell-anoshell"; fi

# ── 5. Settings and history (--purge) ─────────────────────────────────────
if (( purge )); then
    step "Settings, state and history"
    for p in "$C/anoshell" "$XDG_STATE_HOME/anoshell" "$XDG_STATE_HOME/ano" "$XDG_DATA_HOME/anoshell"; do
        [[ -e "$p" ]] || continue
        if ask "Remove ${p/#$HOME/\~} ($(du -sh "$p" 2>/dev/null | cut -f1))?" y; then rmf "$p"; else note "kept ${p/#$HOME/\~}"; fi
    done
else
    [[ -f "$manifest" ]] && run rm -f -- "$manifest"
fi

# ── 6. What's left for you ────────────────────────────────────────────────
step "Left alone"
mapfile -t backups < <(find "$C" -maxdepth 3 \( -name '*.ano-backup' -o -name '*.ano-backup-*' -o -name '*.bak-2*' \) 2>/dev/null | sort)
if (( ${#backups[@]} )); then
    note "backups of your configs from before AnoShell changed them (yours to keep or delete):"
    for b in "${backups[@]}"; do note "  ${b/#$HOME/\~}"; done
fi
mapfile -t refs < <(grep -rlsE 'quickshell/ano|anos start|qs -c ano' "$C"/{hypr,niri,sway,mango,labwc,umbriel} 2>/dev/null | grep -v '\.ano-backup\|\.bak-' || true)
if (( ${#refs[@]} )); then
    warn "these compositor files still start or use AnoShell; edit them:"
    for r in "${refs[@]}"; do note "  ${r/#$HOME/\~}"; done
fi
if (( ! purge )); then
    note "your settings stay in ${C/#$HOME/\~}/anoshell and ${XDG_DATA_HOME/#$HOME/\~}/anoshell (installing again picks them up)"
    mapfile -t mine < <(cd "$C/anoshell/compositors" 2>/dev/null && find . -type f ! -name README.md | sed 's|^\./||' | LC_ALL=C sort)
    if (( ${#mine[@]} )); then
        note "your compositor additions stay in ${C/#$HOME/\~}/anoshell/compositors (your own compositor config can load them):"
        for f in "${mine[@]}"; do note "  $f"; done
    fi
fi
printf '\n%sDone.%s Log out and back in (or restart your compositor) to drop anything still running.\n' "$G" "$N"
