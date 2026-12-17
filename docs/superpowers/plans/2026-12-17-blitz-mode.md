# Blitz Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `regular` encounter, put the inn's Bouncer on a bishop only, and add a ranked, linear Blitz run mode with gold.

**Architecture:** Blitz is a fully resolved `RunDefinition` built by a pure, seeded `BlitzRun.Build` from `run/blitz.json` + `run/prototype.json`, then run by the unchanged `RunSession`/`ConfiguredWorldGenerator`. Run-core gains three opt-in flags (`Linear`, `EndOnLoss`, `Gold`) copied onto `RunState`; a placeholder `ShopHandler` fills the shop stops. `RunHost` gets a mode/rank picker, a ladder map with SVG icons and a shop page.

**Tech Stack:** C# (.NET, xUnit), Godot 4 .NET, SVG icons.

**Spec:** `docs/superpowers/specs/2026-12-17-blitz-mode-design.md`

## Global Constraints

- Every new serialized field is omitted from JSON when null/default (`JsonIgnore(Condition = WhenWritingNull/WhenWritingDefault)`), so Board-mode hashes hold.
- State only in `RunState` / `StatePayload`; reject with `CommandRejectedException`; randomness only via `RunRandom.Derive(seed, purpose)`.
- Ladder: `regular, regular, shop, miniboss, regular, regular, miniboss, shop, boss`. Miniboss pool: `hanging-pawn, gutter-game, sewer, chimney-corner, forge` (no repeats). Boss: `town-gate`.
- Gold: regular 5, miniboss 10, shop/boss/loss 0.
- Ranks (ids): `novice, beginner, recreational, intermediate, advanced, competitive, master, grand-master`; names Novice … Grand Master.
- Tests: `dotnet test tests/RogueChess.Runs.Tests/RogueChess.Runs.Tests.csproj` must pass after every task.

## Review Focus

- Backtracking / skipping in a Blitz run (moving to a cleared stop, or two ahead) → rejected.
- A Blitz run whose clock runs out mid-battle → run Ended, no gold.
- A win on a Blitz stop never turns into a rematch on re-entry (no re-entry possible).
- Board-mode runs: no `Gold`, rematches still work, losses don't end the run (existing RunTests stay green).
- Restoring a Blitz save mid-ladder reproduces gold and position (covered by the harness in Task 5).

---

### Task 1: Inn Bouncer on a bishop

**Files:** Modify `run/prototype.json` (hanging-pawn enemy), `tests/RogueChess.Runs.Tests/BattleBoardEffectTests.cs:93-110`, `tests/RogueChess.Runs.Tests/RunTests.cs:411-435`.

- [ ] Rename the BattleBoardEffectTests fact to `..._one_bouncer_on_a_bishop`, assert `bouncer.Def == StandardPieces.Bishop`; add a loop over rematch rounds 0–3 (via `new BattleHandler().Rematch`) asserting every Bouncer carrier is a bishop.
- [ ] Run, expect FAIL. Set `"startingAbilityPieces": ["bishop"]`. Update the RunTests fixtures to `["bishop"]`. Run, expect PASS. Commit.

### Task 2: Regular encounter kind

**Files:** Modify `src/RogueChess.Runs/Encounters/EncounterRegistry.cs`, `run/RunHost.cs` (presentation + label); Test: `tests/RogueChess.Runs.Tests/RegularEncounterTests.cs`.

**Produces:** kind `"regular"` → `new BattleHandler(requireInnBoard: true)`; `RunHost` maps it to `res://inn/Inn.tscn`, label `"Regular"`.

- [ ] Tests: `Regular_enemy_has_no_board_effects_and_may_buy_any_piece_or_power` (params with `Enemy.Pieces`/`Abilities` null, `PieceValue` 20, `AbilityValue` 6: over 50 seeds the generated armies include at least one non-standard piece id and at least one ability; `BoardEffects` null) and a harness scenario `Regular_encounter_contract` (enter, a legal move accepted, an illegal move rejected, resign completes with `"enemy"`).
- [ ] Register the kind; run tests PASS; commit.

### Task 3: Run-core flags — Linear, EndOnLoss, Gold

**Files:** Modify `src/RogueChess.Runs/Core/Models.cs`, `Core/RunSession.cs`, `Encounters/EncounterRegistry.cs` (`EncounterContext.Complete`); Test: `tests/RogueChess.Runs.Tests/RunFlagTests.cs`.

**Produces:**
- `RunDefinition`: `string? Mode`, `string? Rank`, `bool Linear`, `bool EndOnLoss`, `int? Gold` (starting gold; null = no gold).
- `EncounterDefinition.Gold : int?` (reward on a player win).
- `RunState`: `bool Linear`, `bool EndOnLoss`, `int? Gold` (copied in `RunSession.Start`).
- `public sealed record GoldChanged(int Delta, string Cause) : RunEffect;`

Rules:
- `Complete(outcome)`: on `"player"` with `State.Gold` non-null and `Definition.Gold > 0`, add it and push `GoldChanged(delta, encounterId)`. If `EndOnLoss` and outcome not `"player"`/`"left"` → `Phase = Ended`. If `Linear` → `Ended` when every encounter is completed, else `Overworld` (no rematch consideration).
- `world.move` when `Linear`: the target square must hold the first not-completed encounter in definition order; otherwise reject `"Go on to the next stop."`; no rematch path.

- [ ] Tests (3-encounter linear FEN fixture, mate-in-one positions like RunTests:371): `Linear_run_rejects_skipping_and_backtracking`, `Win_adds_the_stops_gold`, `Loss_ends_an_end_on_loss_run_without_gold`, `Winning_the_last_stop_ends_a_linear_run`, `Board_runs_have_no_gold_and_keep_rematches` (existing default definition: `State.Gold` null, JSON has no `gold`). Run FAIL, implement, PASS, commit.

### Task 4: Shop placeholder

**Files:** Create `src/RogueChess.Runs/Encounters/ShopHandler.cs`; register `"shop"` in `CreateDefault`; Test: `tests/RogueChess.Runs.Tests/ShopTests.cs`.

**Produces:** `ShopHandler : IEncounterHandler`, `Version = "shop-v0"`, `Generate` → `StatePayload.From("shop", new { })` equivalent; command `"shop.leave"` → `context.Complete("left")`; anything else → `CommandRejectedException`.

- [ ] Harness scenario `Shop_contract`: enter, `shop.buy` rejected, `shop.leave` accepted → encounter Completed, outcome `"left"`, no gold change. Implement, PASS, commit.

### Task 5: Blitz config and builder

**Files:** Create `run/blitz.json`, `src/RogueChess.Runs/Blitz/BlitzConfig.cs`, `Blitz/BlitzRun.cs`; Test: `tests/RogueChess.Runs.Tests/BlitzRunTests.cs`.

**Produces:**
- `BlitzConfig { List<string> Ladder; List<string> MinibossPool; string Boss; BlitzGold Gold; BattleParameters Regular; List<BlitzRank> Ranks }`
- `BlitzRank { string Id, Name; long TimerMs; int AiDepth, PieceValue, AbilityValue, PieceBonus, AbilityBonus }`
- `public static RunDefinition BlitzRun.Build(ulong seed, string rankId, BlitzConfig config, RunDefinition places)` — unknown rank → `FormatException`.

Build rules: width = ladder length + 1, height 1, start (0,0), stop i at (i+1,0). Ids `regular-N`, `shop-N`, `miniboss-N`, `boss` (names: "Regular enemy", "The shop", the place's own name). Miniboss draw: Fisher–Yates on the pool with `RunRandom.Derive(seed, "blitz/minibosses")` (SplitMix-style modulo is fine), take in order. Regular params = `config.Regular` with `Enemy.PieceValue/AbilityValue` = rank values, `Ai.MaxDepth` = rank depth. Themed params: every stage's `Enemy.PieceValue += PieceBonus`, `AbilityValue += AbilityBonus` (clamp 0–100), every stage's `Ai.MaxDepth` = rank depth. Definition: `Mode "blitz"`, `Rank`, `Linear`, `EndOnLoss` true, `Gold` 0, `TimerMs` = rank timer, `Inventory` from places. Gold per stop from config.

`run/blitz.json`: 8 identical ranks (timer 300000, depth 2, pieceValue 9, abilityValue 2, bonuses 0); regular = 6x6, player as prototype, enemy minimumPawns 3, AI = the prototype's `bartender` profile.

- [ ] Tests: `Ladder_order_and_layout`, `Minibosses_are_distinct_from_the_pool_and_seeded` (200 seeds; same seed → same draw; ≥2 distinct draws overall), `Boss_is_the_gate`, `Rank_values_land_in_timer_depth_and_budgets` (custom 2-rank config with distinct numbers; gate's both games bumped), `Gold_per_stop`, `Unknown_rank_throws`, `Shipped_blitz_json_builds_and_starts_for_every_rank` (loads repo files, `RunSession.Start` succeeds), and a harness scenario on a Blitz run: move to stop 1, illegal move rejected, resign → run Ended. Implement, PASS, commit.

### Task 6: Godot UI — picker, ladder map, icons, shop page

**Files:** Create `run/icons/{inn,gutter,sewer,rooftop,forge,town_gate,regular,shop}.svg`; modify `run/RunHost.cs`.

- [ ] Icons: flat silhouettes, `#f4e7cd` on transparent, 64x64 viewBox: beer mug, coin, rat, chimney with smoke, anvil, portcullis, pawn with crossed swords, coin purse. `KindIcons` dictionary kind → path; drawn on map squares (both modes, `Button.Icon`, `ExpandIcon`).
- [ ] Lobby: `OptionButton` mode (Board, Blitz) + rank `OptionButton` (from `run/blitz.json`, visible for Blitz). `NewRun(seed)` → `NewRun(seed, mode, rankId)`; the `--seed` path keeps Board.
- [ ] World page for linear runs: one row of squares; cleared stops dimmed; next stop highlighted; side panel shows Rank, Gold, clock, seed, numbered ladder list ("4. Miniboss: The Forge"); end text: timeout → "Your time is up.", loss → "You lost. The run is over.", boss won → "You beat the gate. The run is won."
- [ ] Shop presentation via `Presentation(null, Create: BuildShopPage)`: "The shop is closed for now." + Continue submitting `shop.leave` through `Session.Execute` + `NotifyCommit`, then `ShowWorld()`.
- [ ] `dotnet build` the Godot project; headless import; launch to the lobby, start a Blitz run, and capture stills (Task 7). Commit.

### Task 7: Demos, docs, push

- [ ] Capture `demos/other/new-run-picker.png`, `demos/other/blitz-map.png` (a few stops cleared via a scripted capture), `demos/other/encounter-icons.png`.
- [ ] Add a "Blitz mode" section to `docs/RUN_ARCHITECTURE.md` (flags, builder, gold).
- [ ] Full test run; commit; push to origin main.
