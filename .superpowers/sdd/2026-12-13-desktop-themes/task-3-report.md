# Task 3 report: Screen effect

## Implemented
- services/ScreenFilters.qml: theme effect (theme.json `screenEffect.template`, Effect part, `desktopTheme.screenEffect` != off) takes the user filter's place; template read from the theme folder, placeholders @ACCENT@ @ACCENT2@ (toned DesktopThemes accents) @STRENGTH@ @STRONG@ @SCANLINES@ baked, written by a short `sh` Process to `Directories.desktopThemeShader` (~/.cache/anoshell/desktop-theme.frag), then `setScreenShader`. One `_target` binding drives `_apply()` (replaces onModeChanged), so theme off / part off / effect off restores the user's filter (or clears). New: `themeEffectActive`, `themeEffectWanted`, `themeEffectUnavailable`, IPC `screenFilter status`.
- Unsupported compositor: nothing baked/applied, `themeEffectUnavailable` true.
- Shell-exit clearing unchanged (anod; Component.onDestruction without anod).
- Directories.desktopThemeShader; fixture test-theme/screen.frag.in + screenEffect in its theme.json; docs/desktop-themes.md row.

## Tests
- scripts/dev/test-desktop-theme-effect.sh (new, nested Hyprland, scratch run dir so it never meets the real anod): PASS (subtle bake + colours match accents, strong variant, screenEffect off / part off / theme off -> sepia back, filter chosen meanwhile waits).
- scripts/dev/test-desktop-themes.sh (sway rig) extended: unavailable, nothing baked: PASS (all 13 sections).
- test-desktop-theme-tone.js: ok.
- TDD: tests were written after the implementation (RED not captured); the nested rig first failed on test-setup issues only.

## Concerns
- Clearing on shell exit is anod's job; not testable in the rig (no anod), the script says so.
- Enabling anti-flashbang while the theme effect is on replaces the shader; disabling it doesn't bring the theme effect back until the next change.
- nested rig needs a short RIG path (unix socket length); default mktemp is fine, long scratch dirs are not.
