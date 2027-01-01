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

# Isolated TRELLIS pipeline trial: reviewed Blender studio render (no game scene yet).
if [ -f experiments/rooftop_lantern/preview.png ]; then
  cp experiments/rooftop_lantern/preview.png "$demos/assets/rooftop-lantern.png"
fi
if [ -f experiments/rooftop_lantern/raw_reference_comparison.png ]; then
  cp experiments/rooftop_lantern/raw_reference_comparison.png "$demos/assets/lantern_raw_reference_comparison.png"
  cp experiments/rooftop_lantern/reference_clean.png "$demos/assets/lantern_reference_clean.png"
fi
if [ -f experiments/rooftop_lantern/official_export_comparison.png ]; then
  cp experiments/rooftop_lantern/official_export_comparison.png "$demos/assets/lantern_official_export_comparison.png"
fi
for suffix in '' '_rear'; do
  if [ -f "experiments/rooftop_lantern/official_reduction_comparison${suffix}.png" ]; then
    cp "experiments/rooftop_lantern/official_reduction_comparison${suffix}.png" "$demos/assets/lantern_official_reduction${suffix}.png"
  fi
done
run --script res://experiments/rooftop_lantern/preview_ingame.gd
cp experiments/rooftop_lantern/ingame_detail.png "$demos/assets/rooftop-lantern-ingame.png"
cp experiments/rooftop_lantern/ingame_pixel.png "$demos/assets/rooftop-lantern-board.png"
if [ -f experiments/rooftop_lantern/lantern_98k_textured.glb ]; then
  run --script res://experiments/rooftop_lantern/preview_ingame.gd -- --textured-98k
  cp experiments/rooftop_lantern/textured_98k_ingame_lit_detail.png "$demos/assets/lantern_98k_textured_detail.png"
  cp experiments/rooftop_lantern/textured_98k_ingame_pixel.png "$demos/assets/lantern_98k_textured_board.png"
fi

# Piece styles, each on its matching board, from White's chair (preview_board.gd writes <prefix>_*.png).
if [ -f experiments/chimney_corner/props/oil_corrected.glb ]; then
  run --script res://experiments/chimney_corner/capture_corrected_props.gd
  cp experiments/chimney_corner/props/oil_ingame.png "$demos/assets/rooftop-oil-lantern.png"
  cp experiments/chimney_corner/props/chimney_ingame.png "$demos/assets/rooftop-corrected-chimney.png"
  cp experiments/chimney_corner/props/roof_ingame.png "$demos/assets/rooftop-left-roof.png"
  # The baked low-poly city below the rooftop, through a narrow lens from the player's seat.
  run --script res://experiments/chimney_corner/capture_detail.gd -- "$(win "$demos/assets/rooftop-city.png")" 12 -12 -45 18 cooked
fi

for style in wood porcelain marble metal plastic grain cel; do
  run --script res://experiments/board/preview_board.gd -- "$(win "$demos/assets/pieces-$style")" "$style"
done
# The forge's steel board under the wood pieces.
run --script res://experiments/board/preview_board.gd -- "$(win "$demos/assets/steel-board")" wood steel
mv -f "$demos/assets/steel-board_seat.png" "$demos/assets/steel-board.png"
rm -f "$demos/assets/steel-board_low.png"
# The gilded wood board (the town gate's second game), and beside the plain wood board.
run --script res://experiments/board/preview_board.gd -- "$(win "$demos/assets/board-gilded-wood")" wood gilded_wood
run --script res://experiments/board/preview_board.gd -- "$(win "$demos/assets/board-plain-wood")" wood wood
mv -f "$demos/assets/board-gilded-wood_seat.png" "$demos/assets/board-gilded-wood.png"
python tools/demos/side_by_side.py "$demos/assets/board-plain-wood_seat.png" "$demos/assets/board-gilded-wood.png" \
  "$demos/assets/board-gilded-wood-vs-wood.png" --crop 60,110,1540,900 --labels "Wood (game 1),Gilded wood (game 2)"
rm -f "$demos/assets/board-gilded-wood_low.png" "$demos/assets/board-plain-wood_seat.png" "$demos/assets/board-plain-wood_low.png"
# The town gate's second game on it, from the play seat.
run res://experiments/town_gate/TownGateDemo.tscn -- --still2="$(win "$demos/scenes/town-gate-game2.png")"
run --script res://assets/pieces/wood_hd/preview_wood_hd.gd -- "$(win "$demos/assets/pieces-hd-vs-splat.png")"
# The fat build every Bouncer wears.
run --script res://assets/pieces/wood_hd/preview_fat.gd -- "$(win "$demos/assets/pieces-bouncer-fat.png")"
# The Armored look: the same pawn forged in steel (light) and blackened iron (dark), beside the normal ones,
# and on the board in the forge, whose enemy has two Armored pawns.
run --script res://tools/demos/capture_scene.gd -- res://experiments/armor/ArmoredPawnPreview.tscn "$(win "$demos/assets/armored-pawn.png")" 30
run --script res://experiments/board/capture_play.gd -- res://experiments/forge/Forge.tscn "$(win "$demos/other/armored-pawn-board.png")"
# The town gate's board gate (tools/asset_harness/export_gate_arch.py): the stone arch with closed iron
# doors on the frame behind the escape squares in its first game, your king one step from it.
run res://experiments/town_gate/TownGateDemo.tscn -- --still="$(win "$demos/assets/town-gate-arch.png")"
# The forge's red-hot anvil: your 2nd turn starts with the square under one of your pieces glowing.
run res://experiments/forge/ForgeHammerDemo.tscn -- --still="$(win "$demos/other/forge-red-hot.png")"

# The army's piece case (tools/asset_harness/export_piece_case.py), lid open: empty, with a random
# assortment of the HD wood pieces lying in its ten compartments (one king), and that with the lid closing.
run res://experiments/piece_case/PieceCasePreview.tscn -- --out="$(win "$demos/assets/piece-case.png")"
run res://experiments/piece_case/PieceCasePreview.tscn -- --out="$(win "$demos/assets/piece-case-filled.png")" --filled
run res://experiments/piece_case/PieceCasePreview.tscn -- --out="$(win "$demos/assets/piece-case-closing.png")" --filled --lid=-22
# The enemy's cases, cut to fit its army (RogueChess.Runs.EnemyCase): 4, 7, 9 and 16 dark pieces.
run res://experiments/piece_case/PieceCasePreview.tscn -- --out="$(win "$demos/assets/enemy-cases.png")" --enemy=4,7,9,16

for scene in experiments/wood_set/WoodSetPreview experiments/wood_set/WoodBoardPreview experiments/shop/ShopPreview; do
  name=$(basename "$scene" | sed -E 's/Preview$//; s/([a-z])([A-Z])/\1-\2/g' | tr 'A-Z' 'a-z')
  run --script res://tools/demos/capture_scene.gd -- "res://$scene.tscn" "$(win "$demos/assets/$name.png")"
done

# The places' play views (seated at the board, no intro): the inn, the gutter, the sewer, the town gate, the rooftop and the forge.
for scene in inn/Inn gutter/Gutter sewer/Sewer town_gate/TownGate experiments/chimney_corner/ChimneyCorner experiments/forge/Forge; do
  name=$(basename "$scene" | sed -E 's/([a-z])([A-Z])/\1-\2/g' | tr 'A-Z' 'a-z')
  run --script res://experiments/board/capture_play.gd -- "res://$scene.tscn" "$(win "$demos/scenes/$name.png")"
done

run --script res://tools/demos/capture_scene.gd -- res://menu/MainMenu.tscn "$(win "$demos/other/main-menu.png")" 150
run --script res://tools/demos/capture_scene.gd -- res://experiments/spells/SpellSlotIcons.tscn "$(win "$demos/other/spell-slot-icons.png")" 30
# The inventory screen in a live run, mid-drag (the king onto the queen's slot), then the inn after the swap.
run --script res://experiments/inventory_screen/verify_inventory.gd -- --run-seed=7 \
  "$(win "$demos/other/inventory-screen.png")" "$(win "$demos/other/inventory-king-swapped-play.png")"
