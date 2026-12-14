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

## Fix report (review T3)
- RED first: added fixtures (test-theme-b own template, broken-effect theme with a missing template) and tests (broken template at start, A->B, B->broken, palette change). `RIG=/tmp/anofx bash scripts/dev/test-desktop-theme-effect.sh` failed with: `FAIL: B -> broken template: B's shader left behind: screen shader is ".../desktop-theme.frag", expected ".../grayscale.glsl"`.
- Fix (services/ScreenFilters.qml): `_tplFailed` / `_bakeFailedFor` + `_useTheme` (baked ready and not failed); `_target` is the user's filter until the bake is ready (no startup flash) and after any failure, logged once per failure; template names with `..` or `/` rejected; non-zero bake exit falls back; `_apply()` re-run when anti-flashbang turns off. Bake path is now `desktop-theme-<md5 of text>.frag` (Directories.desktopThemeShaderDir); older bakes are swept after the new one is applied. Reason: grim does not show the screen shader, so same-path reload by Hyprland could not be verified; a changed path avoids relying on it.
- GREEN: test-desktop-theme-effect.sh PASS (startup with broken template, subtle/strong, restores, filter-behind, A->B + B->broken, anti-flashbang round trip, palette re-bake to new path with old removed); test-desktop-themes.sh PASS. No Hyprland/sway/qs of mine left; nested socket dir removed.
