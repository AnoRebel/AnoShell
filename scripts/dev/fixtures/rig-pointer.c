// Rig helper (scripts/dev/test-launcher.sh): holds a wlr virtual pointer on $WAYLAND_DISPLAY until
// killed, so the rig compositor's seat has a pointer. A headless sway with no input devices has none,
// and its clients then get no pointer events from `swaymsg seat - cursor ...`. It moves nothing itself
// and only ever talks to the rig's display (never uinput, unlike ydotool).
// Built by the test: cc rig-pointer.c $(pkg-config --cflags --libs wayland-client)
// Optionally it also reads commands on stdin, for drags (sway's `seat - cursor set/move` sends no
// motion to the surface under a held button): "move X Y W H" (absolute, in a W x H layout), "down",
// "up" (left button). Each is answered "ok" once the compositor has it. EOF on stdin is ignored.
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <wayland-client.h>
static const struct wl_message vp_requests[] = {
    { "motion", "uff", NULL }, { "motion_absolute", "uuuuu", NULL }, { "button", "uuu", NULL },
    { "axis", "uuf", NULL }, { "frame", "", NULL } };
static const struct wl_interface vp_iface = { "zwlr_virtual_pointer_v1", 1, 5, vp_requests, 0, NULL };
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
    setvbuf(stdin, NULL, _IONBF, 0);   // lines sent together each get seen (poll on the fd, not stdio's buffer)
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) { fprintf(stderr, "rig-pointer: no display\n"); return 1; }
    wl_registry_add_listener(wl_display_get_registry(dpy), &rl, NULL);
    wl_display_roundtrip(dpy);
    if (!mgr) { fprintf(stderr, "rig-pointer: no virtual pointer manager\n"); return 1; }
    struct wl_proxy *vp = wl_proxy_marshal_constructor(mgr, 0, &vp_iface, seat, NULL);
    wl_display_roundtrip(dpy);
    puts("ready"); fflush(stdout);
    struct pollfd fds[2] = { { wl_display_get_fd(dpy), POLLIN, 0 }, { 0, POLLIN, 0 } };
    char line[128];
    for (;;) {
        wl_display_flush(dpy);
        if (poll(fds, fds[1].fd < 0 ? 1 : 2, -1) < 0) return 1;
        if (fds[0].revents & POLLIN && wl_display_dispatch(dpy) == -1) return 0;
        if (fds[1].fd >= 0 && fds[1].revents & (POLLIN | POLLHUP)) {
            if (!fgets(line, sizeof line, stdin)) { fds[1].fd = -1; continue; }
            struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
            uint32_t t = ts.tv_sec * 1000 + ts.tv_nsec / 1000000, x, y, w, h;
            if (sscanf(line, "move %u %u %u %u", &x, &y, &w, &h) == 4) wl_proxy_marshal(vp, 1, t, x, y, w, h);
            else if (!strncmp(line, "down", 4)) wl_proxy_marshal(vp, 2, t, 0x110, 1);
            else if (!strncmp(line, "up", 2)) wl_proxy_marshal(vp, 2, t, 0x110, 0);
            else if (sscanf(line, "wheel %u", &y) == 1) wl_proxy_marshal(vp, 3, t, 0, wl_fixed_from_int(y));
            else continue;
            wl_proxy_marshal(vp, 4);
            wl_display_roundtrip(dpy);
            puts("ok"); fflush(stdout);
        }
    }
}
