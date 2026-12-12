#!/usr/bin/env bash
# lint-motion.sh — animations must use the motion tokens.
# Fails on literal `duration: <number>` (use AnimationConfig.scaledDuration(n) or a
# MotionNumber/MotionSpring token) and on Easing types other than BezierSpline
# (token curves from Appearance.animationCurves) and Linear (spinners, progress).
# Config.qml is exempt: its `duration` values are config data, not animations.
# pieces/, lockscreens/ and powermenus/ are exempt: packages (the ported Bioma organisms
# and Gate keep Bioma's own Timing tokens, and user packages are theirs to write). So are
# modules/lock/dh/ and modules/session/dh/: the shared pieces those packages import, ported
# from dhrruvsharma's config with his own durations and curves.
set -euo pipefail
cd "$(dirname "$0")/../.."
exempt='^modules/common/(Appearance|AnimationConfig|Config)\.qml$|^modules/common/widgets/Motion(Number|Spring)\.qml$|^pieces/|^lockscreens/|^powermenus/|^modules/(lock|session)/dh/'
fail=0
while IFS= read -r f; do
    [[ "$f" =~ $exempt ]] && continue
    hits=$(grep -nP '\bduration: *[0-9]|Easing\.(?!BezierSpline\b|Linear\b)[A-Z][A-Za-z]+' "$f" | grep -vP '^[0-9]+:\s*//' || true)
    if [[ -n "$hits" ]]; then echo "== $f"; echo "$hits"; fail=1; fi
done < <(git ls-files '*.qml')
exit $fail
