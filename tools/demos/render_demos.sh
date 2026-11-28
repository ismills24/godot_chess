#!/usr/bin/env bash
# Renders feature demo GIFs (experiments/demos/ContentDemo.tscn) into the user's demos folder.
#   tools/demos/render_demos.sh              # every scenario in experiments/demos/DemoScenarios.cs
#   tools/demos/render_demos.sh marksman fog # just these
# Needs: git config godotchess.demosDir and godotchess.godot (CLAUDE.md, section Demos), Python with Pillow.
# The Godot window must stay visible while it renders (the movie writer isn't headless).
set -euo pipefail
cd "$(dirname "$0")/../.."

demos=$(git config --get godotchess.demosDir) || { echo "set git config godotchess.demosDir first" >&2; exit 1; }
godot=$(git config --get godotchess.godot || command -v godot || true)
[ -n "$godot" ] || { echo "set git config godotchess.godot to your Godot 4 .NET console executable" >&2; exit 1; }

# "id folder scene" triples: every scenario in the list, played by ContentDemo, plus the hand-made demos.
mapfile -t pairs < <(grep -oE 'new\("[a-z0-9-]+", "[a-z-]+",' experiments/demos/DemoScenarios.cs \
  | sed -E 's#new\("([^"]+)", "([^"]+)",#\1 \2 res://experiments/demos/ContentDemo.tscn#')
pairs+=("tidal-wave board-effects res://experiments/tidal_wave/TidalWaveDemo.tscn")
pairs+=("reinforcements board-effects res://experiments/reinforcements/ReinforcementsDemo.tscn")
want=" $* "

dotnet build GodotChess.csproj -nologo -v q
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for pair in "${pairs[@]}"; do
  read -r id folder scene <<< "$pair"
  [ $# -eq 0 ] || [[ "$want" == *" $id "* ]] || continue
  frames="$tmp/$id"; mkdir -p "$frames"
  echo "== $id"
  frames_win=$(cygpath -w "$frames" 2>/dev/null || echo "$frames")
  timeout 300 "$godot" --path . --resolution 1280x720 --fixed-fps 30 --write-movie "$frames_win/f.png" \
    --quit-after 5400 "$scene" -- --demo="$id" > "$tmp/$id.log" 2>&1 \
    || { echo "render failed, see log:"; tail -20 "$tmp/$id.log"; exit 1; }
  python tools/demos/make_gif.py "$frames" "$demos/$folder/$id.gif" --width 640 --step 2 --fps 15
  rm -rf "$frames"
done
