# Blitz classes, the Protagonist and consumables in fights: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Blitz runs start from a class in `run/classes.json`; the first class, the Protagonist, drafts one of three
generated armies as the run's first stop and carries a new consumable, Pawn in a Bottle; consumables become usable
in every fight.

**Architecture:** Engine content (a status and a consumable) in `RogueChess.Engine`; consumables wired into
`BattleHandler` (given at battle start, spent from the inventory on use, undo cleared); a new `army-draft` encounter
kind with its handler; classes as JSON read by `BlitzRun.Build`; a minimal Godot UI in `RunHost.cs`,
`InnMatch.cs` and `common/encounter.gd`.

**Tech Stack:** C# (.NET 8, xUnit), Godot 4 .NET, GDScript.

**Spec:** `docs/superpowers/specs/2026-12-31-blitz-classes-design.md`

## Global Constraints

- Ids: class `protagonist` ("The Protagonist"); consumable `pawn-in-a-bottle` ("Pawn in a Bottle"); status
  `uncorked` ("Uncorked"); encounter kind and stop id `army-draft`; command `draft.pick`.
- Protagonist: offers 3, pieceValue 12, minimumPawns 3, relics none, consumables `["pawn-in-a-bottle", null]`.
- Piece values: pawn 1, knight 3, bishop 3, rook 5, queen 9; the king is free and outside the budget.
- A drafted set: one king, at most 9 other pieces, no abilities; the 3 sets are all different.
- Consumables are free actions. Using one empties its inventory slot in the same command and clears undo history.
- UI is minimal (a full overhaul comes later): plain buttons, no art.
- `RunSession.ContentVersion` becomes `"engine-content-v5"`.
- Encounter work follows `AGENTS.md` (trace, RNG, state, replay) and uses `EncounterContractHarness`.
- Commits go straight to `main` and are pushed at the end (user preference). Commit trailer:
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Test commands: `dotnet test tests/RogueChess.Engine.Tests --filter <Name>` and
  `dotnet test tests/RogueChess.Runs.Tests --filter <Name>`.

## Review Focus

1. **Undo right after a bottle:** the player uses the bottle, then presses Undo before moving. Expected: rejected
   ("No move to undo."), pawn stays, inventory slot stays empty. Test in Task 2.
2. **Two bottles in two slots:** both slots hold `pawn-in-a-bottle`. Expected: 2 charges on the board; using one
   empties only the first slot. Test in Task 2.
3. **Town gate game two:** a bottle used in game one is gone in game two; an unused one is still usable. Test in
   Task 2.
4. **Resuming a saved run mid-draft:** reloading shows the same 3 sets (state, not regenerated). Covered by the
   contract harness replay in Task 3.
5. **A board with no legal bottle square** (every square full or the enemy back rank): the card offers no targets
   and the move generator offers no use. Test in Task 1.

---

### Task 1: Uncorked status and Pawn in a Bottle (engine) + demo

**Files:**
- Create: `src/RogueChess.Engine/Content/Abilities/UncorkedAbility.cs`
- Modify: `src/RogueChess.Engine/Content/Consumables/Consumables.cs` (add `PawnInABottle`)
- Modify: `src/RogueChess.Engine/Content/ContentLibrary.cs:23,61` (register both)
- Modify: `experiments/demos/DemoScenarios.cs:~212` (demo entry)
- Test: `tests/RogueChess.Engine.Tests/PawnInABottleTests.cs`

**Interfaces:**
- Produces: `UncorkedAbility.Instance` (id `uncorked`, `varCount: 1`, `InitialVars() => {1}`,
  `Immobilizes(self) => self.Var(0) > 0`; ticks −1 on its owner's `TurnEnded` and removes itself at 0, exactly as
  `FrozenAbility` does, causes `"uncorked-tick"` / `"uncorked-wear-off"`; value 0).
- Produces: `PawnInABottle.Instance : ConsumableDef` (id `pawn-in-a-bottle`, name `Pawn in a Bottle`,
  description `Place a pawn of yours on any empty square except the enemy's back rank. It can't move this turn.`,
  `requiresTarget: true`, `value: 1`, `const string Cause = "pawn-in-a-bottle"`).
  - `GenerateTargets`: every square that is empty, whose tile is not `WallTile.Instance` and not `BlocksLanding`, and
    is not the opponent's back rank (rank `Height - 1` for White, 0 for Black).
  - `Use`: returns false for a target that `GenerateTargets` wouldn't offer; otherwise proposes
    `Proposal.Spawn(StandardPieces.Pawn, owner, target, Cause, new[] { UncorkedAbility.Instance })`.

- [ ] **Step 1: Write the failing tests** in `PawnInABottleTests.cs` (6x6 boards from FEN, as other engine tests):
  - `Offers_every_empty_square_but_the_enemy_back_rank`: on `"5k/6/6/6/6/K5 w - - 0 1"` with 1 white charge, the
    legal `UseConsumable` targets are exactly the empty squares of ranks 1–5 (rank 6 excluded).
  - `Skips_walls`: a wall on c3 is not a target.
  - `Placed_pawn_cannot_move_this_turn_but_can_next_turn`: use on c3; no legal move has `From == c3`; White makes
    another move; Black moves; now c3→c4 is legal and the pawn has no `uncorked` ability.
  - `Use_is_a_free_action_and_spends_the_charge`: after the use it is still White to move and charges are 0.
  - `No_targets_when_no_square_qualifies`: a board whose only empty squares are on the enemy back rank yields no
    `UseConsumable` move.
- [ ] **Step 2: Run** `dotnet test tests/RogueChess.Engine.Tests --filter PawnInABottleTests`. Expected: fails to
  compile (types missing).
- [ ] **Step 3: Implement** `UncorkedAbility` and `PawnInABottle`; register with
  `.AddAbility(UncorkedAbility.Instance, "Uncorked")` and `.AddConsumable(PawnInABottle.Instance, "PawnInABottle")`.
- [ ] **Step 4: Run** the same filter, then the whole engine suite. Expected: all pass.
- [ ] **Step 5: Demo.** Add `new("pawn-in-a-bottle", "consumables", "Pawn in a Bottle", ...)` with FEN
  `"5k/6/6/6/6/R4K w - - 0 1"`, setup `s => PawnInABottle.Instance.Give(s, 1, 0)`, steps
  `use:pawn-in-a-bottle@c4` ("White uncorks a pawn on c4: it can't move this turn."), `a1a2` ("White still moves,
  with another piece."), a black king move, `c4c5` ("Next turn the pawn is free to move."). Run
  `dotnet test tests/RogueChess.Engine.Tests --filter DemoScenarioTests` (expect pass), then
  `tools/demos/render_demos.sh pawn-in-a-bottle`; check `<demosDir>/consumables/pawn-in-a-bottle.gif` exists and is
  under 10 MB.
- [ ] **Step 6: Commit** `feat(content): Pawn in a Bottle consumable and the Uncorked status`.

### Task 2: Consumables reach the fights

**Files:**
- Modify: `src/RogueChess.Runs/Core/Models.cs:124` (`BattleMove` gains `string? Consumable = null`, omitted from JSON
  when null)
- Modify: `src/RogueChess.Runs/Encounters/BattleHandler.cs` (`Enter`, `Execute`, `StartNextGame`, `Play`)
- Modify: `src/RogueChess.Runs/Inventory/RunInventory.cs` (two helpers)
- Modify: `src/RogueChess.Runs/Core/RunSession.cs:14` (ContentVersion v5)
- Test: `tests/RogueChess.Runs.Tests/ConsumableBattleTests.cs`

**Interfaces:**
- Consumes: `PawnInABottle.Instance` (Task 1); existing `ConsumableDef.Give`, `Move.IsConsumable`, `Move.Aux` (the
  consumable's global index).
- Produces: `RunInventory.ConsumableCharges(Catalog) : IReadOnlyList<(ConsumableDef Def, int Charges)>` (slots
  counted per kind, in slot order); `RunInventory.Spend(string consumableId) : RunInventory` (empties the first slot
  holding it; throws `FormatException` if none does).
- Produces: `battle.move` with `{"From":-1,"To":<square or -1>,"Consumable":"<id>"}` uses that consumable.

- [ ] **Step 1: Write the failing tests** in `ConsumableBattleTests.cs`, using a one-stop linear run with a
  `regular`-style battle and an inventory holding `pawn-in-a-bottle` (pattern from `InventoryBattleTests`):
  - `Battle_start_gives_the_inventory_consumables_as_white_charges`: after entering, the board holds 1 white
    charge of `pawn-in-a-bottle` and 0 black.
  - `Two_slots_of_one_kind_give_two_charges`.
  - `Using_a_consumable_empties_its_slot_immediately`: after the `battle.move` with `Consumable`, the run's
    inventory `Consumables` are `[null, null]`, it is still White's turn, and a white pawn stands on the target.
  - `Using_two_of_two_empties_one_slot_at_a_time`.
  - `Undo_stops_at_a_consumable_use`: move, use bottle → `battle.undo` rejected; then a move → undo accepted once
    and restores the position right after the bottle (pawn still there), then rejected.
  - `Game_two_gets_only_what_is_left` (town gate–style two-game battle with `Next`): one bottle used in game one →
    game two board has 0 charges; unused → 1 charge.
  - `Unknown_or_spent_consumable_is_rejected`.
  - The whole sequence through `EncounterContractHarness.Verify` (replay and hashes hold).
- [ ] **Step 2: Run** `dotnet test tests/RogueChess.Runs.Tests --filter ConsumableBattleTests`. Expected: fails.
- [ ] **Step 3: Implement.**
  - `Enter`, first entry: after `PlaceFormation`, before `Begin`, `def.Give(board, charges, 0)` for each entry of
    `ConsumableCharges`.
  - `StartNextGame`: the same, from `context.State.Inventory` as it is then, before `Game.BeginGame`.
  - `Execute` `battle.move`: when `requested.Consumable` is set, the candidate is the legal move with
    `IsConsumable`, `To == requested.To` and `board.Globals[m.Aux].Def.Id == requested.Consumable`; after `Play`,
    set `context.State.Inventory = RunInventory.Read(...).Spend(id).ToPayload()` and `battle.UndoPositions.Clear()`
    (instead of adding an undo position). Non-consumable requests must not match consumable moves.
  - `Play`: the step's `From` is `move.To` for a consumable, as for a spell.
  - Bump `ContentVersion` to `"engine-content-v5"`.
- [ ] **Step 4: Run** the filter, then both test projects in full. Expected: all pass (fix any test that pins the
  content version string).
- [ ] **Step 5: Commit** `feat(runs): consumables reach fights, spend from the run, and stop undo`.

### Task 3: The army draft stop

**Files:**
- Create: `src/RogueChess.Runs/Encounters/ArmyDraftHandler.cs`
- Modify: `src/RogueChess.Runs/Encounters/EncounterRegistry.cs:42` (register `army-draft`)
- Modify: `src/RogueChess.Runs/Inventory/RunInventory.cs` (empty army allowed until drafted; `Arranged`)
- Test: `tests/RogueChess.Runs.Tests/ArmyDraftTests.cs`

**Interfaces:**
- Consumes: `EncounterGenerator.GenerateArmy(ArmySpec, Catalog, ulong)`.
- Produces: `record ArmyDraftParameters(int Offers, int PieceValue, int MinimumPawns)` (the stop's `Parameters`);
  `ArmyDraftHandler` (`Version "army-draft-v1"`, `const string PickCommand = "draft.pick"`), command parameters
  `record DraftPick(int Index)`; saved state kind `"army-draft"` holding `IReadOnlyList<IReadOnlyList<string>> Offers`
  (piece ids, king first, then by value descending, then id).
- Produces: `RunInventory.Arranged(IEnumerable<string> pieceIds) : RunInventory` (this inventory's relics and
  consumables, pieces placed by the spec's rule: king col 2 row 0; pawns front row cols 2,1,3,0,4 then back row
  cols 1,3,0,4; other pieces by value descending then id, back row cols 1,3,0,4 then any free slot, front row
  first in the same column order).
- Changes: `RunInventory.Validate` accepts **zero pieces** (army not drafted yet); any other count still needs
  exactly one king. `RunInventory.ToArmy` throws `FormatException("Choose your army first.")` when there are no
  pieces. `RunInventory.Read` keeps treating an empty `data` object as the default army; a written inventory with
  `Pieces: []` is the undrafted one.

- [ ] **Step 1: Write the failing tests** in `ArmyDraftTests.cs`:
  - `Offers_three_different_sets_of_twelve_with_three_pawns_and_a_king`: for seeds 1..200, `Generate` with
    `(3, 12, 3)` gives 3 distinct sets; each has one `king`, ≥3 `pawn`, ≤9 non-king pieces, values summing to 12.
  - `Same_seed_same_offers`.
  - `Pick_writes_the_arranged_set_and_completes_without_a_loss`: through `EncounterContractHarness.Verify` on a
    linear `EndOnLoss` run whose first stop is `army-draft` and second a battle; `draft.pick {Index:1}` → inventory
    pieces equal `Arranged(offer[1])`, outcome `left`, phase Overworld, consumables untouched.
  - `Bad_index_and_other_commands_are_rejected` (`-1`, `3`, `shop.leave`, `battle.resign`).
  - `Arranged_places_king_centre_back_and_pawns_front_from_the_centre`: `["king","pawn","pawn","pawn","queen"]` →
    king (2,0), pawns (2,1),(1,1),(3,1), queen (1,0).
  - `An_undrafted_inventory_is_valid_but_cannot_fight`: `Validate` passes on zero pieces, `ToArmy` throws.
- [ ] **Step 2: Run** `dotnet test tests/RogueChess.Runs.Tests --filter ArmyDraftTests`. Expected: fails.
- [ ] **Step 3: Implement.** `Generate`: for offer i, try attempt a = 0.. with seed
  `RunRandom.Derive(seed, $"army-draft/{i}/{a}")` and `ArmySpec { PieceValue, MinimumPawns, AbilityValue = 0,
  HasKing = true }`; reject a set with more than 9 non-king pieces or equal (as a sorted multiset) to an earlier
  offer; give up with `InvalidOperationException` after 200 attempts. `Enter` does nothing. `Execute` accepts only
  `draft.pick` with a valid index, writes `Arranged(...)`, completes with `EncounterContext.Left`. `Resolve` checks
  `Offers` 1–5, `PieceValue` 1–40, `MinimumPawns` 0–9.
- [ ] **Step 4: Run** the filter, then the full Runs suite. Expected: all pass.
- [ ] **Step 5: Commit** `feat(runs): army draft stop: pick one of three generated sets`.

### Task 4: Classes in Blitz

**Files:**
- Create: `run/classes.json`
- Create: `src/RogueChess.Runs/Blitz/BlitzClass.cs`
- Modify: `src/RogueChess.Runs/Blitz/BlitzRun.cs` (`Build` signature, draft stop)
- Modify: `src/RogueChess.Runs/Core/Models.cs` (`RunDefinition.Class`, `string?`, omitted when null)
- Test: `tests/RogueChess.Runs.Tests/BlitzRunTests.cs` (update and extend)

**Interfaces:**
- Consumes: `ArmyDraftParameters`, `RunInventory`, `InventoryPiece` (Task 3).
- Produces: `record BlitzClasses(List<BlitzClass> Classes)`; `record BlitzClass { string Id; string Name;
  string Description; List<string?> Relics; List<string?> Consumables; List<InventoryPiece>? Pieces;
  ArmyDraftParameters? Draft; RunInventory Inventory(); void Validate(Catalog) }` — exactly one of `Pieces`/`Draft`;
  `Inventory()` pads relics to 3 and consumables to 2 slots, pieces = `Pieces` or empty.
- Produces: `BlitzRun.Build(ulong seed, string rankId, BlitzConfig config, RunDefinition places, BlitzClass cls)`;
  with `cls.Draft` the first stop is `{Id "army-draft", Name "Choose your army", Kind "army-draft", X 1}` and the
  ladder shifts one to the right; `Inventory = cls.Inventory().ToPayload()`; `Class = cls.Id`.
- `run/classes.json`:
  ```json
  { "classes": [ { "id": "protagonist", "name": "The Protagonist",
      "description": "Pick your army from three, and keep a pawn in a bottle for when it counts.",
      "relics": [], "consumables": ["pawn-in-a-bottle"],
      "draft": { "offers": 3, "pieceValue": 12, "minimumPawns": 3 } } ] }
  ```

- [ ] **Step 1: Write the failing tests:** `Protagonist_run_starts_with_the_draft_then_the_ladder` (reads the real
  `run/classes.json` from the repo root as the other Blitz tests read `run/blitz.json`; stop 0 is `army-draft` at
  X 1, the old ladder follows at X 2..; inventory consumables `["pawn-in-a-bottle", null]`, no pieces, relics all
  null; `Class == "protagonist"`); `Fixed_set_class_has_no_draft_stop`; `Class_with_both_or_neither_army_is_refused`;
  `A_protagonist_run_plays_draft_then_first_fight` (start session, move to the draft, pick, move to the first
  battle, the board has the drafted pieces and one bottle charge). Update existing `Build` calls to pass a fixed-set
  class equal to the default army.
- [ ] **Step 2: Run** `dotnet test tests/RogueChess.Runs.Tests --filter BlitzRunTests`. Expected: fails.
- [ ] **Step 3: Implement** the records, `Build` change and the JSON.
- [ ] **Step 4: Run** the full Runs suite. Expected: all pass.
- [ ] **Step 5: Commit** `feat(blitz): classes from run/classes.json; the Protagonist drafts its army`.

### Task 5: Minimal UI: class picker, draft page, usable consumable cards

**Files:**
- Modify: `run/RunHost.cs` (class picker, `--run-class=`, draft page, draft icon fallback, auto-enter)
- Modify: `inn/InnMatch.cs` (consumable targets and use)
- Modify: `common/encounter.gd`, `common/item_cards.gd` (clickable cards, targeting)

**Interfaces:**
- Consumes: `BlitzRun.Build(..., BlitzClass)`, `ArmyDraftHandler.PickCommand`, `DraftPick`, `BattleMove.Consumable`.
- Produces (InnMatch, for GDScript): `int[] ConsumableTargets(int slot)` (legal targets for the consumable in that
  inventory slot, `[-1]` for an untargeted one, empty if not your turn or none); `bool TryUseConsumable(int slot,
  int target)` (submits `battle.move` with `Consumable` = that slot's id, refreshes like `TryCastSpell`).
- Produces (item_cards.gd): `signal pressed(index: int)`, emitted when a non-empty card is clicked;
  `func set_selected(index: int)` (-1 = none), a plain highlight.

- [ ] **Step 1: RunHost.** Load `res://run/classes.json` lazily like `Blitz`. In the New run dialog add a Class
  `OptionButton` shown only when Blitz is selected; pass the chosen class to `NewRun(seed, rank, classId)`.
  `--run-class=<id>` with `--run-blitz`, defaulting to the first class. Register a code view for `army-draft`
  (like `BuildShopPage`): title "Choose your army", one `Button` per offer whose text lists its pieces
  ("King, Queen, Pawn ×3"), pressing it sends `draft.pick` and returns to the world. On a fresh run whose next stop
  is `army-draft`, send the `world.move` onto it at once so the run opens on the draft page.
- [ ] **Step 2: Consumable cards.** In `encounter.gd`, connect the consumables `ItemCards.pressed` to a handler
  that mirrors `_on_spell_pressed`/`_cancel_cast`: targets from `ConsumableTargets(slot)`; `[-1]` → use at once;
  otherwise highlight them via `_reach`, a click on one calls `TryUseConsumable`, a click on the card again or
  Escape cancels. Refresh the cards after a use (the slot empties).
- [ ] **Step 3: Verify by running the game.** Run headless import first
  (`<godot> --headless --path . --import`), then start
  `<godot> --path . -- --run-blitz=novice --run-seed=7 --run-class=protagonist`: the draft page shows three sets;
  picking one shows the ladder; entering the first fight shows the bottle card; using it on a square places a pawn
  that can't move; another piece still moves; undo is then refused. Report any step that fails.
- [ ] **Step 4: Demo stills** (CLAUDE.md, "Anything else visible"): the draft page with
  `tools/demos/capture_scene.gd` → `<demosDir>/other/army-draft.png`; a fight after using the bottle via
  `experiments/board/capture_play.gd` → `<demosDir>/other/pawn-in-a-bottle-hud.png`. No 3D changes here, so no perf
  run is required; if one is made anyway, figures must not regress.
- [ ] **Step 5: Commit** `feat(ui): Blitz class picker, army draft page, usable consumable cards`.

### Task 6: Finish

- [ ] **Step 1:** `dotnet test tests/RogueChess.Engine.Tests` and `dotnet test tests/RogueChess.Runs.Tests`.
  Expected: all pass. Paste the summary lines.
- [ ] **Step 2:** `git push origin main`.
- [ ] **Step 3:** Tell the user the full path of each demo saved, and what was verified by hand.
