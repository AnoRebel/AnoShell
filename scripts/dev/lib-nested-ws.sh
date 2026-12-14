# Source from a rig script before it opens a nested compositor window on a live
# Hyprland session: the window then opens on a fresh empty workspace (not tiled
# in among the user's windows) and the user is returned to their workspace on
# exit. A nested compositor only paints while visible, so the workspace has to
# be shown, not just targeted. No-op when the host isn't Hyprland.
#
#   source "$ROOT/scripts/dev/lib-nested-ws.sh"
#   nested_ws_enter          # before launching the nested compositor
#   nested_ws_leave          # in the EXIT trap (safe to call twice)

NESTED_WS_SAVED=""

_nested_hc() { env -u WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE="$NESTED_WS_SIG" XDG_RUNTIME_DIR="$NESTED_WS_RUN" hyprctl "$@"; }

nested_ws_enter() {
    NESTED_WS_SIG="${HYPRLAND_INSTANCE_SIGNATURE:-}"
    NESTED_WS_RUN="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    [[ -n "$NESTED_WS_SIG" ]] && command -v hyprctl >/dev/null || return 0
    NESTED_WS_SAVED=$(_nested_hc activeworkspace -j 2>/dev/null | jq -r '.id // empty')
    [[ -n "$NESTED_WS_SAVED" ]] || return 0
    # A workspace id no one is using: one past the highest normal workspace.
    local ws
    ws=$(_nested_hc workspaces -j | jq '[.[] | select(.id > 0) | .id] | max + 1')
    _nested_hc dispatch "hl.dsp.focus({ workspace = $ws })" >/dev/null
}

nested_ws_leave() {
    [[ -n "$NESTED_WS_SAVED" ]] || return 0
    _nested_hc dispatch "hl.dsp.focus({ workspace = $NESTED_WS_SAVED })" >/dev/null
    NESTED_WS_SAVED=""
}
