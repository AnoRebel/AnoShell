# Updates, changelog, clipboard dates, pill clicks, network feedback, interactive OSDs, EasyEffects — plan

> For agentic workers: one task group per worker, in its own worktree. Spec:
> docs/superpowers/specs/2026-12-18-updates-clipboard-osd-design.md (binding; read it first).

## Global constraints
- Repo rules: no `sed -i` on QML (use exact edits); `"${VAR:?}"` with rm; run git inside the repo; never push.
- Live-session safety: never touch ~/.config/anoshell, ~/.local/share/anoshell, the user's compositor
  configs, gsettings, or the running shell/anod. Test shells only via the headless sway rig pattern in
  scripts/dev/test-powermenu.sh (absolute scratch XDG dirs, GSETTINGS_BACKEND=memory, ANOSHELL_NO_LIVE=1).
- Every new config key: modules/common/Config.qml default + config.json bundled default + docs; run
  `python3 scripts/dev/settings-audit.py` and `python3 scripts/dev/settings-index.py` if Settings pages change.
- New binaries a feature needs: README dependency row + `anos doctor` check.
- Animations follow AnimationConfig; no per-frame work when idle.
- Go: `go vet ./... && go test ./...` in anod/ must pass. JS logic gets a node check in scripts/dev.

## Task A — Updater and changelog (spec §1, §2)
Files: anod/internal/updates/ (new: check, plan-from-changed-paths, apply), anod/cmd/anod (IPC methods
`updates.status|check|apply|restart`, daily check when `updates.autoCheck`), anod/cmd/anos (`anos update
[--check] [--channel stable|dev]`, reusing setupUpdate's fast-forward and keepLegacyEdits), services/Updates.qml
(new), Settings → new "Updates" page (channel, auto-check, Check now, the offer card with changelog and the
needed action buttons, searchable per-version changelog), Home card, notification once per new version,
CHANGELOG.md (back-filled 0.1.0–0.3.3 from `git tag` dates and `gh release view` notes), docs/updates.md,
docs site nav, README.
Tests: Go unit tests for (1) changed paths → actions (qml only → reload; anod/ → restart; external/hyprland
→ reload hyprland; hl.env line or systemd/ → logout; several → all, most disruptive last); (2) CHANGELOG
section slicing between two versions; (3) channel switch dev→stable refuses without consent. A temp-repo
test for check/apply (bare remote, fast-forward, dirty refusal).

## Task B — Clipboard, network feedback, EasyEffects (spec §3, §5, §7)
Files: services/Cliphist.qml (copy-time stamps, state file, prune), modules/clipboard/ClipboardManager.qml
(times, filter chips, PanelDragHandle key "clipboard"), modules/anoSpot/AnoSpotStashPopout.qml (times),
network UI (modules/networkOrbit/*, the sidebar network panel) + services/Network*.qml (joining state,
password-prompt state, failure reason), services/EasyEffects.qml + Settings card in GeneralConfig.qml.
Tests: node check for the time formatting and day-bucket filter (fixed "now"); rig shot of the manager
with chips; Network joining state machine as a pure JS function with a node check.

## Task C — Pill item clicks and interactive OSDs (spec §4, §6)
Files: modules/anoSpot/* (battery item → grow target "power" with new PowerContent; weather item →
`weatherPanel` toggle; rest unchanged), bar BatteryModule/WeatherModule click, modules/osd/OSD.qml
(hover keeps it, slider, mute toggle, display OSD click → Settings → Displays).
Tests: rig: IPC-show the volume OSD, move the rig pointer over it (swaymsg seat cursor set), assert it
stays past its timeout; anospot logic node test for which target a click on each item picks.
