#!/usr/bin/env bash
# check-compositor-configs.sh HOME — check the compositor configs under HOME/.config
# (laid out as anod/installer/install.sh lays them out, with anod's generated bind
# and managed files) with each compositor's own checker. Run it with HOME and
# XDG_CONFIG_HOME pointing at that tree (scripts/dev/test-installer.sh does), never
# at your real one: nothing here starts a compositor, but `~` in the configs
# follows HOME. A checker that isn't installed is skipped. Prints each finding;
# exits 1 on any error or warning.
#   Hyprland: Hyprland --verify-config (Lua)      niri: niri validate
#   sway: sway -C                                  mango: mango -p (exit status only)
#   Umbriel: umbriel config validate --json        labwc: no checker (labwc --help has none):
#                                                  xmllint for rc.xml, sh -n for the scripts
# Your additions in anoshell/compositors/ are checked through the configs that
# load them (labwc's: sh -n and the KEY=value check).
set -uo pipefail
H="${1:?usage: check-compositor-configs.sh HOME}"
C="$H/.config"
[[ "${HOME:-}" == "$H" && "${XDG_CONFIG_HOME:-}" == "$C" ]] || { echo "run with HOME=$H XDG_CONFIG_HOME=$C" >&2; exit 2; }
T="$(mktemp -d)"; trap 'rm -rf "${T:?}"' EXIT
fail=0
have() { command -v "$1" >/dev/null 2>&1; }
res() { # res NAME RC OUTPUT-FILE [WARN-REGEX]
    local warn=""
    [[ -n "${4:-}" ]] && warn="$(grep -aiE "$4" "$3" || true)"
    if [[ "$2" == 0 && -z "$warn" ]]; then printf 'ok    %s\n' "$1"
    else printf 'FAIL  %s (exit %s)\n' "$1" "$2"; sed 's/^/      /' "${warn:+/dev/stdin}" <<< "$warn" 2>/dev/null; [[ -z "$warn" ]] && sed 's/^/      /' "$3" | tail -20; fail=1; fi
}

if have Hyprland && [[ -e "$C/hypr/hyprland.lua" ]]; then
    Hyprland --verify-config -c "$C/hypr/hyprland.lua" > "$T/h" 2>&1; res "Hyprland: hypr/hyprland.lua" $? "$T/h" 'error|warn'
    # The generated binds and managed file as a migrated config loads them: at the end.
    for f in ano-managed-binds.lua ano-managed.lua ano-managed-gestures.lua; do
        [[ -f "$C/hypr/$f" ]] || continue
        Hyprland --verify-config -c "$C/hypr/$f" > "$T/h" 2>&1; res "Hyprland: hypr/$f" $? "$T/h" 'error|warn'
    done
fi
if have niri; then
    for f in config.kdl ano-managed-binds.kdl ano-managed.kdl; do
        [[ -e "$C/niri/$f" ]] || continue
        # A missing optional include (anod's managed file, your custom.kdl) is fine.
        niri validate -c "$C/niri/$f" 2>&1 | grep -av 'optional include not found' > "$T/n"; res "niri: niri/$f" "${PIPESTATUS[0]}" "$T/n" 'warn'
    done
fi
if have sway && [[ -e "$C/sway/config" ]]; then
    # -C still creates a backend: headless, so it never asks logind for the seat.
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 sway -C -c "$C/sway/config" > "$T/s" 2>&1; res "sway: sway/config (with its includes)" $? "$T/s" 'error|warn'
fi
if have mango && [[ -e "$C/mango/config.conf" ]]; then
    mango -p -c "$C/mango/config.conf" > "$T/m" 2>&1; res "mango: mango/config.conf (with its sources)" $? "$T/m" 'error|invalid|unknown|warn'
fi
if have umbriel && [[ -e "$C/umbriel/config.toml" ]]; then
    umbriel config validate -c "$C/umbriel/config.toml" > "$T/u" 2>&1; res "Umbriel: umbriel/config.toml (with its includes)" $? "$T/u" 'warn|error'
fi
if [[ -e "$C/labwc/rc.xml" ]]; then
    if have xmllint; then xmllint --noout "$C/labwc/rc.xml" > "$T/l" 2>&1; res "labwc: rc.xml is well-formed XML" $? "$T/l"; fi
    for f in autostart shutdown; do [[ -e "$C/labwc/$f" ]] && { sh -n "$C/labwc/$f" > "$T/l" 2>&1; res "labwc: $f parses (sh -n)" $? "$T/l"; }; done
    for f in "$C/labwc/environment" "$C"/labwc/environment.d/*.env; do
        [[ -e "$f" ]] || continue
        grep -vnE '^\s*(#|$)|^[A-Za-z_][A-Za-z0-9_]*=' "$f" > "$T/l"; [[ -s "$T/l" ]]; res "labwc: ${f#"$C"/labwc/} is KEY=value lines" $(( ! $? )) "$T/l"
    done
    # Your startup lines, sourced at the end of autostart.
    f="$C/anoshell/compositors/labwc/custom-autostart"
    [[ -e "$f" ]] && { sh -n "$f" > "$T/l" 2>&1; res "labwc: anoshell/compositors/labwc/custom-autostart parses (sh -n)" $? "$T/l"; }
fi
exit $fail
