#!/usr/bin/env bash
# Profiles every 3D scene with tools/perf/profile_scene.gd and prints one PERF JSON line per scene
# (docs/PERFORMANCE.md). The Godot window must stay visible while it runs.
#   tools/perf/profile_all.sh                       # every scene, Compatibility renderer
#   RENDERER=forward_plus tools/perf/profile_all.sh # the same under another renderer
#   tools/perf/profile_all.sh inn/Inn.tscn          # just these
# Pipe into tools/perf/check_budgets.py to check budgets and regressions against the baseline.
# Needs git config godotchess.godot (CLAUDE.md, section Demos) or godot on PATH.
set -euo pipefail
cd "$(dirname "$0")/../.."

godot=$(git config --get godotchess.godot || command -v godot || true)
[ -n "$godot" ] || { echo "set git config godotchess.godot to your Godot 4 .NET console executable" >&2; exit 1; }

scenes=("$@")
[ ${#scenes[@]} -gt 0 ] || scenes=(menu/MainMenu.tscn inn/Inn.tscn)
renderer=()
[ -z "${RENDERER:-}" ] || renderer=(--rendering-method "$RENDERER")

dotnet build GodotChess.csproj -nologo -v q > /dev/null
for scene in "${scenes[@]}"; do
  timeout 600 "$godot" --path . --resolution 1600x900 --disable-vsync "${renderer[@]}" \
    --script res://tools/perf/profile_scene.gd -- "res://$scene" ${PERF_ARGS:-} 2>&1 | grep '^PERF ' \
    || echo "PERF {\"scene\":\"res://$scene\",\"error\":\"no result\"}"
done
