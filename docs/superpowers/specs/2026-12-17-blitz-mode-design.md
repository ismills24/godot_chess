# Blitz mode, regular encounters, inn Bouncer bishop — design

Date: 2026-12-17. Status: design, awaiting approval (builder check done).

## Intent

Give the game a structured, ranked roguelike ladder ("Blitz") next to the existing free-roam district map
("Board" mode). Blitz is a fixed sequence of fights of rising stakes, played against the run clock, at a
difficulty rank the player picks. It earns **gold**, the currency for a shop that comes later. To fill the
ladder between the themed places, add a plain **regular enemy** encounter. Separately, fix the inn so its
Bouncer is always on a bishop.

## Goals

1. **Regular encounter**: a battle with no board effects whose enemy army may buy any piece and any powerup
   (ability) in the catalog.
2. **Inn**: the bartender's Bouncer always goes on a bishop, never a knight (rematches included).
3. **Blitz mode**:
   - Picked on *New run*: choose **Board** (today's run) or **Blitz**; Blitz also asks for a **rank**:
     Novice, Beginner, Recreational, Intermediate, Advanced, Competitive, Master, Grand Master.
   - The rank sets the starting run clock, AI search depth, and the base piece and powerup points of the
     encounters' enemy armies. The numbers are a placeholder table now, tuned later.
   - Fixed order: regular, regular, shop, miniboss, regular, regular, miniboss, shop, boss.
     Minibosses are drawn from the inn, gutter, sewer, rooftop and forge (never the gate). The boss is the
     town gate.
   - The map shows the whole ladder up front, with an icon per stop so you can see which miniboss and boss
     are coming.
   - **Gold** carries through the run: +5 per regular win, +10 per miniboss win.
   - A loss (or the clock running out) ends the run.

## Non-goals (later work)

- Shop contents, buying, the inventory, spending gold. The shop is a placeholder stop.
- The actual per-rank numbers. Every rank uses the same values until we tune them.
- A persistent player army. The player's army is still generated per battle, as in Board mode.
- A new 3D place for regular fights; they reuse the inn.
- Gold in Board mode. Boss reward (the run ends after it).

## Anti-goals

- Board mode must not change (apart from the inn's Bouncer). Existing Board saves and traces need not replay
  across the content change, but Board must not gain gold, the ladder, or end-on-loss.
- No separate trace, save or replay path for Blitz. It must replay from seed + definition + commands like any run.
- No gameplay randomness outside the seeded run streams (minibosses are drawn with the run seed).

## Constraints

- Follow AGENTS.md: handlers registered in `EncounterRegistry`, state only in `RunState` / `StatePayload`,
  `CommandRejectedException` for rejections, a contract-harness scenario per new mechanic, run
  `dotnet test tests/RogueChess.Runs.Tests/RogueChess.Runs.Tests.csproj`.
- New fields on serialized records are omitted from JSON when null/default so existing hashes hold.
- No new 3D work; the regular encounter reuses `res://inn/Inn.tscn`, so no perf re-baseline is expected.
  (If anything 3D does change, CLAUDE.md's perf check applies.)
- Demos per CLAUDE.md: the Blitz map and the New-run picker are visible UI, so PNG stills go to
  `<demosDir>/other/`.

## Approaches considered

1. **Blitz as another run definition + world generator on the existing `RunSession` (chosen).** A Blitz
   generator lays out the ladder, draws minibosses with the seed, and applies the rank by rewriting each
   encounter's parameters. The definition records mode and rank, so save/replay/import work unchanged.
2. **A separate Blitz session/loop.** Duplicates trace, save, replay and undo; forbidden by AGENTS.md.
3. **The ladder as one meta-encounter that runs battles inside it.** Nests battles in an encounter and breaks
   the per-place scenes, clock charging and rematch wiring. Rejected.

For regular-encounter presentation we considered the inn's board, a random existing place with effects off,
and a new place; the user chose **reuse the inn**.

## Design

### 1. Regular encounter

- New kind `regular`, registered as `new BattleHandler(requireInnBoard: true)`; `RunHost` presentation
  `res://inn/Inn.tscn`; map label "Regular".
- Parameters: no `boardEffects`; enemy `ArmySpec` with `pieces` and `abilities` left null (null = everything
  buyable), `minimumPawns` as other encounters, `pieceValue` / `abilityValue` from the rank table.
- Spells stay out of the random powerup pool (the generator's existing `AbilityPool` excludes spell
  generators by default) — *builder's call, matches today's behavior; revisit when spells get balanced*.
- The inn's end-of-game lines mention the bartender; that's accurate (you play at his bar), so no change.

### 2. Inn Bouncer bishop

- `run/prototype.json` → `hanging-pawn.parameters.enemy.startingAbilityPieces: ["bishop"]`. The generator
  buys a bishop carrier after the pawns, so the Bouncer always lands on one; the third rematch's
  `StartingAbilityCount = 2` buys two bishops.
- Blitz's inn miniboss uses the same parameters.
- Update any test that asserts a knight carrier; add an assertion that the Bouncer piece is a bishop across
  several seeds and rematch 3.

### 3. Blitz mode

**Configuration — `run/blitz.json`** (read at New run, embedded resolved in the run definition):

```json
{
  "ladder": ["regular", "regular", "shop", "miniboss", "regular", "regular", "miniboss", "shop", "boss"],
  "minibossPool": ["hanging-pawn", "gutter-game", "sewer", "chimney-corner", "forge"],
  "boss": "town-gate",
  "gold": { "regular": 5, "miniboss": 10 },
  "regular": { "width": 6, "height": 6, "player": {…}, "enemy": { "minimumPawns": 3 }, "ai": {…} },
  "ranks": [
    { "id": "novice", "name": "Novice", "timerMs": 300000, "aiDepth": 2,
      "pieceValue": 9, "abilityValue": 0 },
    … one entry per rank, all identical for now …
  ]
}
```

Miniboss and boss definitions come from `run/prototype.json` by id, so a place has one definition.

**Rank application.** Per rank: `timerMs` becomes `RunDefinition.TimerMs`; `aiDepth` sets `Ai.MaxDepth` on
every battle (each game of the gate); `pieceValue` / `abilityValue` set the *regular* enemy's budgets.
For minibosses and the boss the rank **adds on top of each place's own numbers** (user's choice): each rank
also has `pieceBonus` and `abilityBonus`, added to the enemy army's `pieceValue` / `abilityValue` of every
game of a themed encounter (both games of the gate), clamped to the validator's 0–100. Places keep their
character (the inn's Bouncer, the forge's Armored pawns, the gate's bigger second army) and grow with rank.
The gate's Reinforcements (`pieceValue` 3) and the player's army are not scaled — *builder's call*.
Rank entry shape: `{ "id", "name", "timerMs", "aiDepth", "pieceValue", "abilityValue", "pieceBonus",
"abilityBonus" }`; the placeholder table uses bonus 0 and the regular values of the current prototype.

**Run definition.** `RunDefinition` gains, omitted from JSON when null:
- `Mode` (`"blitz"`; null = Board), `Rank` (rank id),
- `EndOnLoss` (bool; Blitz true),
- `Linear` (bool; Blitz true): `world.move` may only step onto the next uncleared stop.

`EncounterDefinition` gains `Gold` (int?, omitted when null): awarded on a player win.

**Generation.** Done in `RunHost` / a `BlitzRun.Build(seed, rankId, blitzConfig, prototype)` function in
`RogueChess.Runs` that returns a fully resolved `RunDefinition` (pure, seeded — miniboss draw uses
`RunRandom.Derive(seed, "blitz/minibosses")`, no repeats). The ladder is laid out on a 10x1 overworld:
start at x=0, stops at x=1..9. Encounter ids are unique per stop (`regular-1`, `shop-1`, `miniboss-1:forge`…)
so RNG streams don't collide. Because the definition is fully resolved before `RunSession.Start`, the trace
header holds everything needed to replay; the existing `ConfiguredWorldGenerator` is reused unchanged.

**Gold.** `RunState.Gold` (int?, omitted when null; Blitz starts at 0). In `EncounterContext.Complete`, a
`"player"` outcome adds `Encounter.Definition.Gold` and emits a `GoldChanged(delta, cause)` effect for the UI.

**Loss ends the run.** In `EncounterContext.Complete`, when the run's definition has `EndOnLoss` and the
outcome isn't `"player"`, set `Phase = Ended`. (The context needs the flag: copy `EndOnLoss` onto `RunState`
at start, omitted when false.) The clock running out already ends the run. In Blitz, won encounters are not
replayable (no rematches); the run ends after the boss.

**Shop placeholder.** Kind `shop`, a `ShopHandler : IEncounterHandler` (version `shop-v0`): `Enter` does
nothing; `shop.leave` completes with outcome `"left"`; anything else is rejected. No gold. Presentation is a
code-built page ("The shop is closed for now" + Continue) that submits `shop.leave` itself.

**New-run picker (`RunHost.ShowLobby`).** Seed field as today, plus a mode choice (Board / Blitz) and, for
Blitz, a rank dropdown (8 ranks, default Novice). New run builds either the Board definition
(`prototype.json`, as now) or the Blitz definition.

**Blitz map (`RunHost.ShowWorld`).** The 10x1 strip of squares, each with its stop's icon and name, cleared
stops dimmed, the next stop highlighted and the only enabled one. Side panel: rank, gold, run clock, seed,
and the ladder as a list ("3. Shop", "4. Miniboss — The Forge"…). On a loss / timeout / boss win, an end
message ("The run is over." / "You beat the gate.") and New run.

**Icons.** Hand-authored SVGs in `run/icons/` (Godot imports SVG as textures), one flat silhouette style,
light on transparent, readable at 48–64 px:
- inn → beer mug; gutter → coin; sewer → rat; rooftop → chimney with smoke; forge → anvil;
  town gate → portcullis gate; regular → a pawn silhouette with crossed swords; shop → coin purse.
- Mapped by encounter kind in `RunHost` (also used on the Board-mode map squares for free).

### Tests

- `RegularEncounterTests` (contract harness scenario): no board effects, enemy can contain non-standard
  pieces/abilities across seeds, accepted/rejected moves, save mid-battle, completion.
- Inn: Bouncer carrier is always a bishop (seeds × rematches 0–3).
- `BlitzRunTests`: ladder order and 10x1 layout; minibosses distinct, from the pool, seed-deterministic;
  boss is the gate; linear movement rejects skipping/backtracking; gold +5/+10, none for shop/loss;
  loss ends the run; rank values land in timer / AI depth / budgets; save → restore → replay round-trip.
- `ShopHandler` contract scenario: leave completes, other commands rejected.

### Demos

- `<demosDir>/other/blitz-map.png` — Blitz map mid-run (a few stops cleared, gold shown).
- `<demosDir>/other/new-run-picker.png` — mode + rank picker.
- `<demosDir>/other/encounter-icons.png` — the icon set side by side.

## Calls made while writing (check these)

- **Player army in Blitz**: generated per battle exactly as in Board (`pieceValue` 10, knight + bishop
  required), not scaled by rank or progress. Blitz has no player progression until the shop/inventory land.
- **Shops** are mandatory stops on the line; leaving one clears it (dimmed like a won stop). No gold.
- **End of run**: winning the last stop (the boss) ends the run with a "you beat the gate" message. The boss
  gives no gold (only regular and miniboss were specified). The gate's two games count as one encounter.
- **No rematches in Blitz**: `Linear` runs make won encounters non-replayable, so the rematch path never
  triggers. The clock is charged exactly as in Board mode.
- **Placeholder ranks**: `run/blitz.json` ships with identical values per rank (today's prototype numbers);
  tests use their own table with differing values to prove each value lands where it should.
- **Backward compatibility**: a definition with no `Mode` is a Board run; the lobby keeps Continue and Import.
  Saves from before this change (and Board saves after the inn content change) may be rejected, as with any
  content change.

## Left to the builder

- Exact layout/styling of the picker and map, icon artwork details.
- Encounter id scheme, effect type names, file/class names.
