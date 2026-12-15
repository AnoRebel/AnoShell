# Sourced by the rig scripts' cleanup traps: reap_pids <pid>... waits (at most ~6 s each) for the
# processes the script started to exit before it returns, so the next rig doesn't start while this
# one's shell or sway is still going down. A zombie counts as gone; a straggler gets SIGKILL.
reap_pids() {
    local p i st
    for p in "$@"; do
        [[ -n "$p" ]] || continue
        for i in $(seq 60); do
            st=$(awk '{print $3}' "/proc/$p/stat" 2>/dev/null) || st=""
            [[ -z "$st" || "$st" == Z ]] && break
            sleep 0.1
        done
        [[ -z "$st" || "$st" == Z ]] || kill -9 "$p" 2>/dev/null || true
    done
}
