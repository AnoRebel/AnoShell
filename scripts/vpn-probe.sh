#!/bin/sh
# Which VPN programs are installed, one per line: "netbird up" when its network
# interface exists, else "netbird". Used by services/VPN.qml.
# usage: vpn-probe.sh <netbird interface> <wireguard interface>
probe() { # program name interface
    command -v "$1" >/dev/null 2>&1 || return 0
    if [ -e "${SYS_NET:-/sys/class/net}/$3" ]; then echo "$2 up"; else echo "$2"; fi
}
probe netbird netbird "${1:-wt0}"
probe tailscale tailscale tailscale0
probe wg-quick wireguard "${2:-wg0}"
probe warp-cli warp CloudflareWARP
