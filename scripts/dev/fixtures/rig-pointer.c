// Rig helper (scripts/dev/test-launcher.sh): holds a wlr virtual pointer on $WAYLAND_DISPLAY until
// killed, so the rig compositor's seat has a pointer. A headless sway with no input devices has none,
// and its clients then get no pointer events from `swaymsg seat - cursor ...`. It moves nothing itself
// and only ever talks to the rig's display (never uinput, unlike ydotool).
// Built by the test: cc rig-pointer.c $(pkg-config --cflags --libs wayland-client)
#include <stdio.h>
#include <string.h>
#include <wayland-client.h>
static const struct wl_interface vp_iface = { "zwlr_virtual_pointer_v1", 1, 0, NULL, 0, NULL };
static const struct wl_interface *create_types[] = { &wl_seat_interface, &vp_iface };
static const struct wl_message mgr_requests[] = { { "create_virtual_pointer", "?on", create_types }, { "destroy", "", NULL } };
static const struct wl_interface mgr_iface = { "zwlr_virtual_pointer_manager_v1", 1, 2, mgr_requests, 0, NULL };
static struct wl_proxy *mgr; static struct wl_seat *seat;
static void global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (!strcmp(iface, mgr_iface.name)) mgr = wl_registry_bind(r, name, &mgr_iface, 1);
    else if (!strcmp(iface, "wl_seat") && !seat) seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
}
static void global_remove(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener rl = { global, global_remove };
int main(void) {
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "rig-pointer: no display\n"); return 1; }
    wl_registry_add_listener(wl_display_get_registry(dpy), &rl, NULL);
    wl_display_roundtrip(dpy);
    if (!mgr) { fprintf(stderr, "rig-pointer: no virtual pointer manager\n"); return 1; }
    wl_proxy_marshal_constructor(mgr, 0, &vp_iface, seat, NULL);
    wl_display_roundtrip(dpy);
    puts("ready"); fflush(stdout);
    while (wl_display_dispatch(dpy) != -1) {}
    return 0;
}
