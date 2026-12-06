#!/usr/bin/env bash
# PNG stills of every visual asset and scene into the user's demos folder (CLAUDE.md, section Demos):
# the piece styles, the HD piece set, the wood set and board, the shop containers, the inn's, the gutter's, the sewer's and the town gate's play views,
# and the main menu. Run: tools/demos/render_stills.sh
# Needs git config godotchess.demosDir and godotchess.godot. The Godot window must stay visible.
set -euo pipefail
cd "$(dirname "$0")/../.."

demos=$(git config --get godotchess.demosDir) || { echo "set git config godotchess.demosDir first" >&2; exit 1; }
godot=$(git config --get godotchess.godot || command -v godot || true)
[ -n "$godot" ] || { echo "set git config godotchess.godot to your Godot 4 .NET console executable" >&2; exit 1; }
win() { cygpath -w "$1" 2>/dev/null || echo "$1"; }
run() { echo "== $*"; timeout 180 "$godot" --path . --resolution 1600x900 "$@" > /dev/null 2>&1 || echo "   failed: $*"; }

dotnet build GodotChess.csproj -nologo -v q
mkdir -p "$demos/assets" "$demos/scenes" "$demos/other"

# Piece styles, each on its matching board, from White's chair (preview_board.gd writes <prefix>_*.png).
for style in wood porcelain marble metal plastic grain cel; do
  run --script res://experiments/board/preview_board.gd -- "$(win "$demos/assets/pieces-$style")" "$style"
done
run --script res://assets/pieces/wood_hd/preview_wood_hd.gd -- "$(win "$demos/assets/pieces-hd-vs-splat.png")"
# The fat build every Bouncer wears.
run --script res://assets/pieces/wood_hd/preview_fat.gd -- "$(win "$demos/assets/pieces-bouncer-fat.png")"

for scene in experiments/wood_set/WoodSetPreview experiments/wood_set/WoodBoardPreview experiments/shop/ShopPreview; do
  name=$(basename "$scene" | sed -E 's/Preview$//; s/([a-z])([A-Z])/\1-\2/g' | tr 'A-Z' 'a-z')
  run --script res://tools/demos/capture_scene.gd -- "res://$scene.tscn" "$(win "$demos/assets/$name.png")"
done

# The places' play views (seated at the board, no intro): the inn, the gutter, the sewer and the town gate.
for scene in inn/Inn gutter/Gutter sewer/Sewer town_gate/TownGate; do
  name=$(basename "$scene" | sed -E 's/([a-z])([A-Z])/\1-\2/g' | tr 'A-Z' 'a-z')
  run --script res://experiments/board/capture_play.gd -- "res://$scene.tscn" "$(win "$demos/scenes/$name.png")"
done

run --script res://tools/demos/capture_scene.gd -- res://menu/MainMenu.tscn "$(win "$demos/other/main-menu.png")" 150
