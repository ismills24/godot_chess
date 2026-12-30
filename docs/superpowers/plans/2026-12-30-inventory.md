# Inventory Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One player army per run, kept in a 2×5 case whose layout is the starting position in every fight, plus 3 relic and 2 consumable slots, a 3D case beside the board, HUD cards, and a rearrange screen between games.

**Architecture:** The army lives in the existing `RunState.Inventory` payload (kind `"inventory"`). Encounter boards are still generated at run start, but only with the enemy side. The player's formation is placed from the inventory on the battle's first `Enter`. Rearranging is a recorded `inventory.arrange` run command, valid only on the map. The presentation is shared through `common/encounter.gd`, so every encounter scene gets the case and the cards.

**Tech Stack:** C# (.NET, xUnit) engine and runs libraries; Godot 4 .NET (GDScript + C# bridge `inn/InnMatch.cs`); TRELLIS.2 in WSL (`trellis-gen`) + Blender 5.3 for the asset.

**Spec:** `docs/superpowers/specs/2026-12-30-inventory-design.md` (read it; its "Settled after review" section is binding).

## Global Constraints

- 10 piece slots in a 2×5 grid: `col` 0–4 left→right, `row` 0 = back rank, `row` 1 = the rank in front. 3 relic slots, 2 consumable slots.
- Exactly one royal piece (king) in the grid, always. It can't be removed.
- Placement on a board `W` wide: first column at file `(W - 5) / 2` (integer division), white row 0 → rank 0, row 1 → rank 1. `W < 5` is an error ("The board is narrower than the inventory.").
- Default army: row 1 = five pawns; row 0 = rook, knight, king, queen, bishop (cols 0–4).
- No permanent loss: an encounter never changes the inventory's pieces.
- FEN battles keep their authored white side. Town gate game two keeps carrying over survivors (`StartNextGame` unchanged).
- AGENTS.md determinism contract: everything goes through run state and commands. Regenerating hash and trace fixtures is expected.
- Assets come from the pipeline only (TRELLIS.2 → Blender script → GLB), with the source and export script committed. Budget: "Large prop in the play set ≤ 15K tris, ≤ 1024 tex, ≤ 2 materials" (docs/PERFORMANCE.md).
- 3D changes: measure with `tools/perf/profile_all.sh <scenes> | python tools/perf/check_budgets.py` before and after. No regressions; ratchet improvements; changed figures go in the commit message.
- Demos (CLAUDE.md) go to `git config --get godotchess.demosDir` (`C:/Users/natha/ProgrammingShit/godot_chess/demos`).
- Commit straight to `main` and push to `origin main` after each task (the user's standing preference).
- Tests: `dotnet test tests/RogueChess.Engine.Tests/RogueChess.Engine.Tests.csproj` and `dotnet test tests/RogueChess.Runs.Tests/RogueChess.Runs.Tests.csproj`.

## Review Focus

1. **Rearranging between two fights, then entering an encounter generated at run start:** the fight must use the new layout. Test it in Task 3.
2. **A rematch after rearranging** uses the current layout, and an in-progress fight never changes. Test it in Task 3.
3. **Undo on the first player move** must return to the placed position, never to a board with no player pieces. Test it in Task 3.
4. **Loading a save from before this change** (empty `inventory.data`) must get the default army, not crash. Test it in Task 1.
5. **A run definition whose inventory names an unknown piece or ability, has two kings, or has duplicate slots** fails at `RunSession.Start` with a clear message. Test it in Task 1.

---

### Task 1: Inventory model, validation and default army

**Files:**
- Create: `src/RogueChess.Runs/Inventory/RunInventory.cs`
- Modify: `src/RogueChess.Runs/Core/RunSession.cs` (`Start`: normalise and validate the inventory)
- Modify: `run/prototype.json`, `run/blitz.json`, `src/RogueChess.Runs/Blitz/BlitzRun.cs` if it builds its own inventory (write the default explicitly)
- Test: `tests/RogueChess.Runs.Tests/InventoryTests.cs`

**Interfaces:**
- Produces:
  - `public sealed record InventoryPiece(string Piece, IReadOnlyList<string> Abilities, int Col, int Row)` with an optional `IReadOnlyDictionary<string,int[]>? Vars` (JsonIgnore when null)
  - `public sealed record RunInventory { IReadOnlyList<InventoryPiece> Pieces; IReadOnlyList<string?> Relics /*len 3*/; IReadOnlyList<string?> Consumables /*len 2*/ }` with constants `Columns = 5`, `Rows = 2`, `RelicSlots = 3`, `ConsumableSlots = 2`
  - `static RunInventory Default()`
  - `static RunInventory Read(StatePayload payload)`: empty `data` → `Default()`
  - `StatePayload ToPayload()` (kind `"inventory"`, version 1)
  - `void Validate(Catalog catalog)`, which throws `FormatException` with a message naming the problem
  - `IReadOnlyList<ArmyPiece> ToArmy(Catalog)` paired with slots (used in Task 3; may return `(ArmyPiece, int Col, int Row)` tuples or the engine's `SlotPiece` from Task 2)

- [ ] **Step 1: Write failing tests** in `InventoryTests`:
  - `Default_has_ten_pieces_one_king_pawns_in_front`: `Default().Pieces.Count == 10`; exactly one `"king"` at `(2,0)`; all five row-1 pieces are `"pawn"`; `Relics.Count == 3`, `Consumables.Count == 2`, all null.
  - `Empty_payload_reads_as_default` (Review Focus 4): `Read(new StatePayload())` equals `Default()`.
  - `Round_trips_through_payload`: `Read(x.ToPayload())` equals `x`.
  - `Validate_rejects` (theory, Review Focus 5): two kings, no king, duplicate `(col,row)`, `col` 5, `row` 2, 11 pieces, unknown piece id, unknown ability id, 4 relics, 3 consumables. Each throws `FormatException`.
  - `Start_fills_default_and_rejects_bad_inventory`: `RunSession.Start` on `run/prototype.json` gives a state whose `RunInventory.Read(state.Inventory)` has 10 pieces. A definition with two kings throws.
- [ ] **Step 2: Run them.** `dotnet test tests/RogueChess.Runs.Tests/RogueChess.Runs.Tests.csproj --filter InventoryTests`. Expected: FAIL (types missing).
- [ ] **Step 3: Implement `RunInventory`** and, in `RunSession.Start`, replace `state.Inventory` with `RunInventory.Read(state.Inventory)` after validating it, then `.ToPayload()`. Write the default inventory explicitly into `run/prototype.json` and `run/blitz.json` (and the Blitz builder if it doesn't copy from there).
- [ ] **Step 4: Run both test projects.** Expected: the new tests pass. Hash and trace fixtures that moved because `Inventory` is now filled: regenerate them, and list each one in the commit message.
- [ ] **Step 5: Commit and push.** `feat(inventory): run inventory model, validation and default army`

### Task 2: Formation placement in the engine

**Files:**
- Modify: `src/RogueChess.Engine/Encounters/EncounterGenerator.cs`
- Test: `tests/RogueChess.Engine.Tests/EncounterTests.cs`

**Interfaces:**
- Produces:
  - `public sealed record SlotPiece(ArmyPiece Piece, int Col, int Row)`
  - `public static void PlaceFormation(GameState state, IReadOnlyList<SlotPiece> pieces)`: places white; row r → rank r; file `(Width-5)/2 + Col`. Grants abilities and vars like `Place.Put`. Throws `InvalidOperationException("The board is narrower than the inventory.")` when `Width < 5`, or if a target square is occupied.

- [ ] **Step 1: Write failing tests:**
  - `Formation_is_centred` (theory over widths 5, 6, 8): the king at `(2,0)` lands on file `(W-5)/2 + 2`, rank 0; a pawn at `(0,1)` lands on file `(W-5)/2`, rank 1.
  - `Formation_keeps_abilities`: a piece with an ability has it after placement.
  - `Formation_rejects_narrow_board`: width 4 throws.
  - `BuildBattle_with_empty_white_never_uses_ranks_0_and_1`: for heights 6 and 7 and 20 seeds, `BuildBattle(empty, enemy, 6, h, seed)` leaves ranks 0–1 empty.
- [ ] **Step 2: Run them.** `dotnet test tests/RogueChess.Engine.Tests/RogueChess.Engine.Tests.csproj --filter EncounterTests`. Expected: FAIL.
- [ ] **Step 3: Implement `SlotPiece` and `PlaceFormation`.**
- [ ] **Step 4: Run the engine tests.** Expected: PASS.
- [ ] **Step 5: Commit and push.** `feat(engine): place an army in a fixed 2x5 formation`

### Task 3: Battles place the inventory on first entry

**Files:**
- Modify: `src/RogueChess.Runs/Encounters/BattleHandler.cs` (`Generate`, `Enter`, `BattleState`)
- Modify: `run/prototype.json`, `run/blitz.json`, the Blitz builder (delete every encounter's `"player"` ArmySpec)
- Modify: any other handler that builds the player's army through `GenerateArmy(p.Player…)` (grep for it)
- Test: `tests/RogueChess.Runs.Tests/InventoryBattleTests.cs`; add a scenario to `EncounterContractTests.cs` via `EncounterContractHarness`

**Interfaces:**
- Consumes: `RunInventory.Read`, `PlaceFormation`, `SlotPiece`.
- Produces: `BattleState.Started` (bool, JsonIgnore when default). Generated battles start `false`; FEN battles are `true` at generate time. `BattleParameters.Player` stays for JSON compatibility, but runs never read it.

Approach: `Generate` (non-FEN) calls `BuildBattle(Array.Empty<ArmyPiece>(), enemy, …)`, adds board effects and seeds RNG, but does **not** call `Game.BeginGame`. It stores the position with `Started = false`. `Enter`, when `!Started`: restore, `PlaceFormation` from the current `RunState.Inventory`, `Game.BeginGame`, `ClearHistory`, `Started = true`, then continue as today. The placed position is the earliest undo point.

- [ ] **Step 1: Write failing tests:**
  - `First_fight_uses_inventory_layout`: start the prototype run, walk into the first encounter. The white pieces equal the default formation's squares on a 6-wide board (king on file 2, rank 0).
  - `Rearranged_layout_is_used_by_pre_generated_encounter` (Review Focus 1): swap king and queen with `inventory.arrange` (Task 4; until then, mutate `state.Inventory` through the session's test seam), then enter. The king is on file 3.
  - `Rematch_uses_current_layout_and_running_fight_is_frozen` (Review Focus 2).
  - `Undo_never_returns_to_empty_board` (Review Focus 3): make a move, then `battle.undo`. White still has 10 pieces.
  - `Inventory_unchanged_after_losing_pieces`: lose pieces in a fight. Afterwards `RunInventory.Read(state.Inventory)` still has 10.
  - `Town_gate_second_game_carries_survivors`: the existing `TownGateContractTests` stay green.
  - Contract harness scenario: replay from trace reproduces the final state hash.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement** as in the approach above, and delete the `player` blocks from the JSON.
- [ ] **Step 4: Run both test projects.** Expected: PASS after regenerating moved fixtures; list them in the commit.
- [ ] **Step 5: Commit and push.** `feat(runs): every battle starts from the inventory formation`

### Task 4: `inventory.arrange` command

**Files:**
- Modify: `src/RogueChess.Runs/Core/RunSession.cs` (`Execute`, overworld branch next to `world.move`)
- Modify: `src/RogueChess.Runs/Inventory/RunInventory.cs` (`Arrange`)
- Test: `tests/RogueChess.Runs.Tests/InventoryTests.cs`

**Interfaces:**
- Produces: command type `"inventory.arrange"`, with parameters `public sealed record ArrangeInventory(IReadOnlyList<Slot> Slots)` and `public sealed record Slot(int Col, int Row)`. `Slots[i]` is the new slot of `Pieces[i]`. `RunInventory Arrange(IReadOnlyList<Slot>)`, which throws on a wrong count, an out-of-range slot or a duplicate.

- [ ] **Step 1: Write failing tests:** `Arrange_swaps_pieces`; `Arrange_rejected_during_encounter` (reason "You can only rearrange between games."); `Arrange_rejects_wrong_count_duplicate_or_out_of_range`; `Arrange_replays_from_trace`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** Accepted only when `Phase == Overworld && EncounterId == null`. A rejection never changes state.
- [ ] **Step 4: Run the tests.** Switch Task 3's test seam over to the real command. Expected: PASS.
- [ ] **Step 5: Commit and push.** `feat(runs): inventory.arrange command between games`

### Task 5: Piece case asset (parallel with Tasks 1–4)

**Files:**
- Create: `assets/props/piece_case/reference.png` (+ `.prompt.md`), `assets/props/piece_case/piece_case.glb`
- Create: `tools/asset_harness/export_piece_case.py` (Blender script, modelled on `export_inn_props.py` / `blender_process.py`)
- Modify: `tools/demos/render_stills.sh` (add the case)
- Demo: `<demosDir>/assets/piece-case.png`

**Interfaces:**
- Produces: a GLB with nodes `Base` and `Lid` (the lid's origin on the hinge axis, so rotating `Lid` about local X opens it; closed at 0°, open at about −105°), plus 10 `Node3D` markers `Slot_<col>_<row>` at the felt slot centres, at the height where a piece's base rests. Real-world scale: a slot fits the HD pieces at the size `inn/chess_set.gd` uses on a 6×6 board.

- [ ] **Step 1: Reference image.** `codex-image "<open wooden chess piece case, dark walnut, hinged lid, green felt interior with a 2 by 5 grid of round piece slots, empty, three-quarter view, plain background>" --out assets/props/piece_case/reference.png`. Pick a result where the grid is clearly 2×5.
- [ ] **Step 2: Generate.** Start `trellis` in WSL, then `trellis-gen assets/props/piece_case/reference.png --out artifacts/asset_harness/piece_case` (Q8_0 weights, 1024_cascade; see `tools/trellis_wsl/README.md`).
- [ ] **Step 3: Write `export_piece_case.py`.** Decimate to ≤ 15K tris; ≤ 2 materials; ≤ 1024 textures. Split the lid from the base along the hinge plane. Place the `Slot_c_r` markers on an even 2×5 grid fitted to the felt. Export the GLB. Run it: `blender -b -P tools/asset_harness/export_piece_case.py -- artifacts/asset_harness/piece_case/<out>.glb assets/props/piece_case/piece_case.glb`.
- [ ] **Step 4: Import and still.** Run `<godot> --headless --import`, then render the still with `tools/demos/capture_scene.gd` to `<demosDir>/assets/piece-case.png`. Check: the lid opens cleanly, the 10 markers sit in the slots, and the triangle count is within budget (print it).
- [ ] **Step 5: Commit and push** with the triangle count and texture sizes in the message. `feat(assets): piece case prop via TRELLIS + Blender`

### Task 6: The case beside the board in every encounter

**Files:**
- Create: `common/piece_case.gd`
- Modify: `common/encounter.gd` (build the case in `_build_encounter`; lift out in `_begin_play`; fly back in `_on_finished`), `common/Encounter.tscn`
- Modify: `inn/InnMatch.cs` (`InventorySlots()`)
- Modify per scene, only if the default spot is off-camera: an exported `case_offset: Vector3` on each inherited encounter scene (inn, gutter, sewer, town gate, chimney corner, forge)
- Demo: play-view stills `<demosDir>/scenes/<scene>-case.png`, one per scene

**Interfaces:**
- Consumes: `piece_case.glb` nodes from Task 5; `RunInventory` from Task 1.
- Produces: `InnMatch.InventorySlots() -> Array<Dictionary>`, with keys `piece_id` (the board piece id once placed), `symbol`, `col`, `row`, `square`. `piece_case.gd` provides `func setup(chess_set, slots: Array) -> void`, `func open(animate := true)`, `func close(animate := true)`, `func lift_out(slots: Array) -> void` (async; tweens each piece from its slot marker to `chess_set.square_point(square)`) and `func pack_in(slots: Array) -> void` (async; every slot, including captured pieces, flies back, then the lid closes).

- [ ] **Step 1: Measure the baseline.** Run `tools/perf/profile_all.sh inn/Inn.tscn gutter/Gutter.tscn sewer/Sewer.tscn town_gate/TownGate.tscn experiments/chimney_corner/ChimneyCorner.tscn experiments/forge/Forge.tscn | python tools/perf/check_budgets.py` and save the output.
- [ ] **Step 2: Implement** `piece_case.gd` and the hooks. Use the active piece style's meshes from `chess_set` for the pieces in the slots. Use the shared shader library and static decoration (PERFORMANCE.md). Keep the total animation under about 1.5 s.
- [ ] **Step 3: Check each scene.** Capture the play view (`capture_play.gd`) for all six scenes. The case must be fully inside the camera envelope and must not overlap the board or the HUD. Adjust `case_offset` where needed.
- [ ] **Step 4: Re-measure** with the same command. No regression; if the figures improved, rerun with `--ratchet`.
- [ ] **Step 5: Commit and push** with the changed perf figures, and before/after stills listed. `feat(encounters): piece case beside the board, pieces lift out and pack back`

### Task 7: Relic and consumable cards

**Files:**
- Create: `common/item_cards.gd`
- Modify: `common/encounter.gd` (`_build_hud`; move the run clock and spell slot if they occupy the top corners)
- Modify: `inn/InnMatch.cs` (`Relics()`, `Consumables()`)
- Demo: `<demosDir>/other/item-cards.png` (one play-view still with a relic and a consumable filled in, through a test run definition)

**Interfaces:**
- Produces: `InnMatch.Relics() -> Array<Dictionary>` (3 entries) and `InnMatch.Consumables() -> Array<Dictionary>` (2 entries). Each entry is `{}` when empty, or `{id, name, description}` from the catalog. `item_cards.gd`: `func show_items(items: Array, anchor: String /*"left"|"right"*/) -> void`.

- [ ] **Step 1: Implement.** Relic cards go top-left, 3 slots; consumable cards go top-right, 2 slots. An empty slot is an outline. Hovering a card shows its description. These are plain 2D cards, no art.
- [ ] **Step 2: Check.** Capture the play view in the inn with the empty default, and with a definition that holds `"time-bank"` and `"extra-turn-potion"`. Nothing overlaps.
- [ ] **Step 3: Commit and push.** `feat(hud): relic and consumable cards`

### Task 8: Rearrange screen from the map

**Files:**
- Create: `run/InventoryScreen.tscn`, `run/inventory_screen.gd`
- Modify: `run/RunHost.cs` (an "Inventory" button in `ShowWorld` and `ShowLadder` opens the screen; Confirm submits `inventory.arrange`)
- Demo: `<demosDir>/other/inventory-screen.png`

**Interfaces:**
- Consumes: `piece_case.gd` (open, with pieces in their slots), `item_cards.gd`, `RunInventory`, the `inventory.arrange` command.
- Produces: `inventory_screen.gd`, with `signal confirmed(slots: Array)` (`[{col,row}]` in `Pieces` order) and `signal cancelled`. `func show_inventory(pieces: Array, relics: Array, consumables: Array) -> void`.

- [ ] **Step 1: Implement.** Show the 3D case open in a SubViewport. Drag a piece onto another slot to move it there; dropping on an occupied slot swaps the two. Relic and consumable cards sit beside the case. Confirm and Cancel buttons. The king can be moved like any other piece but never removed.
- [ ] **Step 2: Check.** Open the screen from the map in a live run, swap the king and the queen, confirm, enter the next encounter, and verify the king starts on the new file (capture the play view). Render `<demosDir>/other/inventory-screen.png`.
- [ ] **Step 3: Commit and push.** `feat(run): rearrange your army in the case between games`
