# Content Guide

How to add pieces, abilities and tiles. Read [RESOLUTION_RULES.md](RESOLUTION_RULES.md) for *why* things resolve the way they do; this guide is the *how*.

For generated 3D assets and encounter environments, read
[the tested asset pipeline](ASSET_GENERATION_PIPELINE.md) before using the legacy
harness recipes. The next rooftop encounter brief is [Chimney Corner](CHIMNEY_CORNER_HANDOFF.md).

## Where things live

| What | Where |
|---|---|
| Piece types | `src/RogueChess.Engine/Content/StandardPieces.cs` (or a new file next to it) |
| Abilities | `src/RogueChess.Engine/Content/Abilities/` |
| Tiles | `src/RogueChess.Engine/Content/Tiles/` |
| Registration (map ids, sandbox palette) | `src/RogueChess.Engine/Content/ContentLibrary.cs` |
| Relics, consumables | `src/RogueChess.Engine/Content/Relics/`, `Content/Consumables/` |
| Spells and spell generators | `src/RogueChess.Engine/Content/Spells/` (see Recipe 8b) |
| Rosters (what a character can have) | `rosters/*.json` (handmade; see Recipe 7b) |
| Tests | `tests/RogueChess.Engine.Tests/ContentTests.cs` (`RunContentTests.cs` for relics, consumables, clock) |
| Sandbox scenarios | `tools/make_scenarios.py` → `maps/sandbox/*.json` |

Every new def needs one line in `ContentLibrary.CreateCatalog()`. That makes it loadable from map files and shows it in the sandbox palette.

## Gameplay visuals

The sandbox uses the wooden 3D board. Left-click a piece and a highlighted destination to play;
the Place, Tile, Ability, Erase and Undo tools operate on the same engine state as before.
Right- or middle-drag to rotate, scroll to zoom, or use the Rotate left/right buttons (45-degree steps), White view, Black view and Overhead. Selection faintly tints the piece itself; destination markers remain on the board.

`assets/pieces/visual_catalog.json` maps `PieceDef.Id` to a visual recipe. A wooden recipe selects
`base`, `body`, and `head` independently from `pawn`, `knight`, `bishop`, `rook`, `queen`, `king`.
For example, a custom piece can use `{ "base": "rook", "body": "pawn", "head": "knight", "yawDegrees": 90 }`.
The body's socket sets the head's height. Side determines maple/walnut and opposing orientation.
Optional `scale` (positive, default 1) and `yawDegrees` (default 0) apply to the whole model.

Alternatively, set `scene` to a `res://...tscn` PackedScene with a Node3D root. It replaces the
wooden module recipe; custom scenes provide their own materials. All models must have their
foot centered at local zero, with +Y up. Keep the footprint inside a 1.45-unit square.
Catalog changes are loaded when the game starts. No engine registration changes are needed
when replacing artwork for an existing piece type.

The presentation-only `PieceVisualResolver` reads the piece object and catalog;
`PieceVisualAssembler` builds the result. `BoardView3D` reconciles models by piece ID, updating
position and assembly from authoritative state after moves, edits, captures, evolution and undo.
Loading a different game clears those identities. Rendering never changes the rules or waits
for an animation. Head-swap animation is intentionally deferred.

Unmapped pieces, unavailable scenes/components and invalid transforms use a side-colored token
with the piece's symbol. An incomplete recipe falls back as a whole, avoiding a misleading
partial silhouette. Abilities use readable badges (including variable values); special tiles
use named outlines until they have artwork. These overlays remain visible above the 3D assets.

Run `res://experiments/gameplay/VerifyGameplayVisuals.tscn` in Godot .NET for integration checks
covering model identity, moves, captures, undo, evolution, mixed components, placeholders,
rectangular boards and picking. Build the C# project first. The original 2D `BoardView` remains
available as a reference renderer; gameplay uses `BoardView3D`.

## Creating encounter scenes

Follow the [encounter-authoring contract](../AGENTS.md) for simulation state, commands,
seeded randomness and registration. New encounters use the shared run trace automatically
when their actions go through `RunSession.Execute`.

Add a test using [EncounterContractHarness](../tests/RogueChess.Runs.Tests/EncounterContractHarness.cs).
Pass a seed, run definition, ordered `Step`s and (for custom handlers) a factory returning a
fresh registry. A step accepts a `RunCommand` or a function of current `RunState`, an expected
`Accepted` flag, optional `DecisionMilliseconds`, and an optional gameplay `Verify` assertion.
Include accepted and rejected steps, then continue playing after an active encounter boundary:
the harness checks replay, save/restore, continued play and rollback at every step, and replays
the final trace from every earlier checkpoint. See the
[event and battle examples](../tests/RogueChess.Runs.Tests/EncounterContractTests.cs).
Use zero decision time for a no-op that should leave a timed run unchanged; otherwise elapsed
time can itself be an authoritative state change. Add undo steps when supported.

Create an **inherited scene** from `res://common/Encounter.tscn`. With no custom script it
already supplies a playable board, camera, match adapter, selection/legal-move markers,
inspect mode, HUD, Undo, clock and leave action. Save appears automatically when the parent
run host exposes `SaveNow`. `experiments/gameplay/InheritedEncounter.tscn` is the minimal example.

For a custom presentation, attach a script extending `res://common/encounter.gd`. Keep the
inherited `Stage`, `Stage/Camera`, `Stage/WorldEnvironment`, `Stage/World` and `Display` nodes.
Add scenery and characters under `Stage`; inspect mode discovers their geometry automatically
and excludes the gameplay board's subtree. Override the environment, display material and
exported title/HUD colors in the inherited scene. `preview_kind` selects a standalone fixture;
a live encounter still attaches to the parent run session through the shared match adapter.

Override only the hooks you need:

- `_build_encounter()`: build scenery and assign `_board` if a character supplies it. The default
  creates a chess set under `Stage/World`. The base creates the match and populates that board.
- `_board_ready()`: attach board props after its size and pieces are known (the gutter's coin).
- `_start_encounter()`: position the camera, warm shaders and run your intro, then call
  `_begin_play()` once. Respect `skip_intro`, `_reduced_motion`, and `prewarm`; prewarm should
  emit `prewarmed` and return without starting play. The default has no intro.
- `_warm_up()`: draw scene-specific shader variants behind the shared `_build_cover()`.
- `_play_started()`, `_before_move(from, to, by_enemy)`, `_after_move()`, `_after_refresh()`:
  character/prop animation hooks. `_before_move` may await a hand reaching the board; the base
  then updates pieces and move markers. Inspection resets before these callbacks run.
- `_show_tiles()`, `_describe(square)`, `_thinking_text()`, `_say_turn()`,
  `_finish_encounter(winner)`: special tile visuals and scene dialogue. Completion buttons and
  match wiring remain shared.
- `_scene_allows_input()` / `_scene_allows_inspect()`: temporarily gate interactions during
  choreography. A genuine game pause must additionally set `_match.Busy` (e.g. the coin toss).
- `_release_encounter()`: restore scene-specific state on exit.

Do not duplicate `_ready`, board input, HUD construction, match signal wiring or inspector
setup in each encounter. The base owns them. Future inspect-only overlays can connect to
`_inspect.inspection_started` and `_inspect.inspection_ended`; inspection itself does not pause
the run clock. Intros and opponent animations remain in `inn/inn.gd`, `gutter/gutter.gd`, `sewer/sewer.gd` and `town_gate/town_gate.gd`.

The shared inspector also owns idle hints: after 1.5 seconds without dragging, it wobbles the
piece returned by `InnMatch.HintSquare()` in a gentle loop with a 0.8-second rest between wobbles. The match adapter searches a cloned
position on a worker task, with a 500 ms / 40,000-node budget and no deliberate AI randomness.
Hints are cached for the turn and cancelled/invalidated on move submission, undo, refresh or
exit. The worker never touches Godot nodes or submits commands. The board's `piece_at(square)`
resolves the live visual; dragging, releasing, losing focus or changing turns restores its pose.
The internal reduced-motion flag substitutes stationary text for automated previews; it is no longer
a menu setting. Timing and amplitude live in `board_inspect.gd`.

Run Godot with `--path . --script res://experiments/gameplay/verify_board_inspect.gd` to check
both authored encounters and the script-free inherited fixture: picking, real moves/AI, HUD Undo,
inspect framing, delayed shadow removal, restoration and focus-loss cleanup.

## The rules every piece of content follows

1. **No mutable fields.** Defs are shared singletons. Anything that changes (charges, timers, kill counts) is a *variable* on the instance (`varCount` in the constructor), changed only by proposing `AddVar` / `SetVar`.
2. **Read, then propose.** Hooks get a read-only `IBoardView` and return proposals (`ctx.Propose`) or claims (`ctx.Claim`). They never change the board directly.
3. **Identify yourself with `ctx.SelfPiece`** (reference equality with `fact.Piece`), not ids or names.
4. **Use the cause constants** in `Causes` when it matters what kind of destruction something is (Guardian only stops `Causes.IsMoveCapture`).

## Recipe 1: a new piece type (pure data)

Movement is built from primitives: `Slide(directions, maxRange)`, `Leap(offsets)`, `PawnMovement()`.

```csharp
public static readonly PieceDef Archbishop = new("archbishop", "Archbishop", 'a', value: 8,
    new Movement[] { new Slide(Slide.Diagonal), new Leap(Leap.KnightOffsets) });
```

Register it with `.AddPiece(Archbishop, "Archbishop")`. Tags: `PieceTags.Royal` (losing all royals loses), `Pawn` (en passant victim, promotes), `CastlesWithRoyal`. The sandbox draws pieces it has no glyph for as their letter.

## Recipe 2: a trigger ability (reacts to what happened)

Override `Triggers` (which facts to receive) and `OnFact`. Facts arrive the wave after they happened. Your own `Died` fact still reaches you after death, with last-known information (`fact.From` is where you died).

```csharp
public sealed class ExplodingAbility : AbilityDef
{
    public static readonly ExplodingAbility Instance = new();
    private ExplodingAbility() : base("exploding", "Exploding", value: 2) { }

    public override FactKinds Triggers => FactKinds.Died;

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        if (fact.Piece != ctx.SelfPiece) return;          // only my own death
        // ...propose Proposal.Destroy(victim, Causes.Explosion) for each neighbour
    }
}
```

Useful facts: `Died`, `Killed` (`fact.Source.Piece` is the killer), `Moved`, `Spawned`, `Collided`, `TurnStarted` / `TurnEnded` (`fact.Side`), `VarChanged`, `TileChanged`, `PieceChanged`.

## Recipe 3: a modifier ability (changes what is about to happen)

Override `Layer` (`Redirect` to change *what* happens, `Prevent` to stop it) and `Modify`. You see the whole wave's proposals in `ctx.Batch` and claim the ones you rewrite. A claim with no replacements cancels them.

```csharp
public override ModifierLayer Layer => ModifierLayer.Prevent;

public override void Modify(ModifierContext ctx)
{
    for (int i = 0; i < ctx.Batch.Count; i++)
        if (/* Batch[i] destroys my adjacent ally */)
            ctx.Claim(i, Proposal.Destroy(ctx.SelfPiece!, Causes.Scapegoat));
}
```

You don't handle conflicts yourself. If two modifiers claim the same proposal, the engine picks the one first in canonical order (closest, then clockwise from north).

## Recipe 4: an ability that changes movement

Override `ModifyMoves(board, piece, self, moves, firstIndex)`: add, remove or rewrite the piece's moves from `firstIndex` on. See `PhantomAbility` (adds slides through allies). The engine still resolves each resulting move through the normal pipeline.

## Recipe 4b: an ability with its own action (ranged attack)

An ability can offer an action that isn't a plain move: add a `Move` with `MoveFlags.Ability` (plus `Capture` if it takes the piece on `To`) and `Aux` = the ability's index on the piece (`piece.AbilityIndex(this)`), then override `ProposeAction(board, piece, self, action, into)` to turn it into wave-0 proposals. The engine stamps them with the ability as their source, so kills are credited to the piece. The action is offered beside the normal moves (written `a1a4@marksman`), so the player and the AI choose between them. See `MarksmanAbility` (destroy the target + spend a charge).

## Recipe 5: an ability with state

Declare variables and change them only through proposals. Use `VarChanged` to react to the new value (see `PredatorAbility`):

```csharp
private PredatorAbility() : base("predator", "Predator", value: 3, varCount: 1) { }
// on Killed by me:   ctx.Propose(Proposal.AddVar(VarTarget.OfAbility(self, this), 0, 1, "kill"));
// on VarChanged:     ctx.Propose(Proposal.ChangeDef(self, nextDef, "evolve"));
```

Deltas from several sources in one wave add up. Variables are hashed and undone automatically. Override `InitialVars()` for starting values (e.g. charges).

## Recipe 5a: a status an ally can free (Trapped)

Some statuses are cleared by a friend rather than by time. Override `FreedByAlly` to return true, and any
ally whose normal capture reaches the carrier (its movements' `Attacks`, so pawns use their diagonals and
blocked lines don't count) is offered a `MoveFlags.Free` move onto it, written `a3c3@free`. Nothing moves:
every `FreedByAlly` status on the carrier is removed with cause `Causes.Freed`, sourced to the rescuer, and
the turn passes. Enemies capture the carrier as usual. `TrappedAbility` ("trapped") is the first one:

```csharp
private TrappedAbility() : base("trapped", "Trapped", value: -3) { }
public override bool Immobilizes(AbilityInstance self) => true; // no moves, captures or threats
public override bool FreedByAlly => true;                       // never wears off by itself
```

A buff can opt in the same way, if a friend should be able to strip it. In a run, `BattleMove.Free` picks the
freeing move when the same from/to is also a capture (a Cannibal next to a trapped ally); it's left out of the
JSON when false. The encounter scenes ring a freeable ally like a capture target, and clicking it frees it.

## Recipe 5b: a disease

A disease is a contagious status: a `DiseaseAbility` with a spread rule, a list of effects and an optional cure. No subclass needed; build one and register it in `ContentLibrary` (the built-ins are `Plague`, `Rot` and `Miasma`):

```csharp
public static readonly DiseaseAbility Blight = new("blight", "Blight",
    new DiseaseSpread(Interval: 2, Range: 2, Count: 1, ChancePercent: 50, Targets: DiseaseTargets.Enemies),
    new[] { DiseaseEffect.Downgrade(3), DiseaseEffect.Kill(8) },
    cureAfter: 0);
```

- **Age** (variable 0) counts the carrier's own turn ends since it caught the disease. Spread and effects fire on that count.
- **Spread**: every `Interval` turns, to `Count` random pieces (0 = all) within `Range` squares (king distance, 1 = adjacent), each with `ChancePercent`. Shortcuts: `DiseaseSpread.RandomAdjacent(n)`, `AllAdjacent(n)`, `AllWithin(range, n)`, `None`.
- **Effects**: `Kill(n)`, `Downgrade(n, repeat)` (Queen → Rook → Bishop → Knight → Pawn → dies; kings are spared), `Paralyze(n)`. New effects subclass `DiseaseEffect`: `OnTick(ctx, carrier, age, infection)` proposes, `Immobilizes(age)` blocks moves.
- **Downgrade rate per infection** (variable 1, `DiseaseAbility.DowngradeEveryVar`): above 0, it replaces the `Downgrade` effect's interval for that carrier, and passes on when the disease spreads. Infect with `Proposal.AddAbility(piece, disease, cause, DiseaseAbility.InfectionVars(4))`. `InfectedAbility` uses it: when an Infected piece is captured, every piece in the 3x3 around it catches Rot that drops a rank every 4 turns (`new InfectedAbility(disease, downgradeEvery, radius)` makes other gases).
- **Cure**: at `cureAfter` turns the disease is removed instead of ticking. A cured piece can catch it again.
- Watch out: a paralysis that spreads widely can leave a side with no legal moves.

## Recipe 6: a tile

Plain movement rules are flags on `TileDef`; behaviour comes from the same hooks as abilities, with `ctx.SelfSquare` as the tile's square.

| Flag | Meaning | Example |
|---|---|---|
| `blocksPassage` | sliders stop here (may land) | Wall |
| `blocksLanding` | no piece may end a move here | pit |
| `blocksCapture` | the occupant can't be captured by a move | Fog |

`WallTile` (trigger: breaks when landed on) and `GuardianTile` (prevent modifier: cancels one capture) show the two hook styles.

`CoinTile` ("coin") ends the game: a royal that starts its side's turn standing on it wins outright, and the coin is
picked up (the square becomes plain floor). Landing isn't enough: the king must survive the opponent's reply there, so
guarding the coin defends it (rogue rules have no check, and a king that steps onto a guarded coin is simply taken).
It reacts to `TurnStarted`, so an extra turn claims it with no reply in between. Any other piece leaves it lying. The win is a side variable,
`Proposal.AddVar(VarTarget.OfSide(side), VarTarget.WonSlot, 1, cause)`: any content can win a game that way.
`RuleSet.Evaluate` and the search check it before checkmate (both sides won at once is a draw). Tiles that override
`TileDef.IsRoyalGoal` draw the AI's kings toward them (`weights.goal`, docs/AI.md).

Tiles with variables (timers) set their starting values with `InitialVars()`; they are used whenever a tile is placed without explicit values (map files, the sandbox, `ChangeTile` with no vars). See `StatusTile` (Fire, Freeze).

## Recipe 6b: a cast (an action that isn't a move)

A caster places a tile instead of moving. Most casters are data: `new CasterAbility(id, name, tile, range, tileVars...)` (see `CasterAbility.FireMage`). Casts may only target empty plain floor (`CasterAbility.CanTarget`, decision B11), never a square the piece could move to.

Under the hood, an ability's `ModifyMoves` adds `Move(from, target, MoveFlags.Cast, Aux: abilityIndex)` entries, and the engine asks that ability's `ProposeAction` for the wave-0 proposals (proposing nothing rejects the action). Because the move names its ability by index, a piece can carry several casts. Notation: `c1e3@fire-mage`. The AI searches casts after all other moves.

## Recipe 7: a board effect or condition

A board effect is a condition plus an effect (`Content/BoardEffects/`), wrapped in a `BoardEffectDef` global. An effect that overrides `Steps` runs `Apply` that many times per firing, one wave each (Tidal Wave).
At the end of every turn (both sides' turns count; turn = `Ply + 1`, as in the prototype) the def asks its
`BoardCondition.IsMet(board, turn, timesFired)`. If the condition is met, it calls `BoardEffect.Apply(ctx, timesFired)`,
which proposes changes like any trigger, and adds 1 to the global's "times fired" variable. Conditions and effects keep
no state: anything they need to remember must come from `timesFired` (TurnDelay fires once, BoardValue's
`maxTriggers`, CheckerboardWipe's alternating colour) or from the board. A condition that overrides
`AtGameStart` is asked once instead, as the game begins (`Game.BeginGame`, with turn 0), so what its effect does is
part of the opening position.

- New condition: subclass `BoardCondition` in `Conditions.cs` and add a case to `BoardEffectJson.ParseCondition`.
- New effect: subclass `BoardEffect` in `Effects.cs`, add a case to `BoardEffectJson.ParseEffect`, and register its type in `AddBoardEffects`.
- Random choices use `ctx.Random`, the game's seeded generator, so they are reproducible and undo cleanly.
- To freeze pieces, propose `Proposal.AddAbility(piece, FrozenAbility.Instance, cause, turns)`. Re-freezing keeps the longer duration.
- Watch out: Frozen is worth −2 board value, and a side whose pieces are all frozen has no legal moves, which ends the game as a draw.

Map format (same as the prototype):

```json
"boardEffects": [{ "name": "Periodic Wind Gust",
  "condition": { "type": "TurnInterval", "params": { "interval": 4, "startTurn": 4 } },
  "effect":    { "type": "WindGust", "params": { "targetPlayer": "White", "freezeDuration": 2 } } }]
```

| Condition | Params (defaults) |
|---|---|
| `TurnInterval` | `interval` (1), `startTurn` (= interval) |
| `TurnDelay` | `turnNumber` (1): fires once |
| `GameStart` | none: fires once as the game begins, before the first move |
| `BoardValue` | `color` ("white"), `threshold` (10), `maxTriggers` (-1 = unlimited): fires while that side's non-royal value is below the threshold |

| Effect | Params (defaults) |
|---|---|
| `WallsPlacement` | `wallCount` (1): random empty, non-wall squares become walls |
| `WindGust` | `targetPlayer` ("white"), `freezeDuration` (2): in each file, that side's highest piece moves down a rank; if blocked, it and the blocker freeze |
| `CheckerboardWipe` | `targetColor` ("white" = x+y even), `freezeDuration` (2), `alternating` (false): freezes every unfrozen piece on that colour |
| `TidalWave` | `direction` (required: north/south/east/west), `squares` (required: `["a6", ...]`), `strength` (1, at most 32): every piece on those squares moves one square toward that edge, `strength` times (one wave per step); pieces pulled off the board are destroyed; walls and pieces that stay put block |
| `Reinforcements` | `roster` (required: a roster id), `pieceValue` (required, 1 to 100), `abilityValue` (0, at most 100), `side` ("white"; only white or black accepted), `squares` (required: `["a7", ...]`): buys a random set from the roster with those budgets (the encounter army generator, no king, no forced pawns) and spawns it on the free squares of the area (no piece, no wall or other passage/landing-blocking tile), most valuable first; what doesn't fit doesn't arrive |
| `RandomTiles` | `count` (required, at least 1), `tile` + `duration` (0 = stays) + `params`, or a `tiles` list of `{ "tile", "duration" (0), "weight" (1), "params" }`; `includeOccupied` (false), `replaceTiles` (false), `squares` (whole board), `cause` ("random-tiles"): puts a tile on `count` random squares (all eligible ones if fewer), each type drawn by weight; a type's `params` set its variables by name (`TileDef.VarNames`: Fire/Freeze take `turns`, `statusTurns`). Placed tiles with a duration are timed tiles (below). The turn's `TileChanged` facts with that cause say what landed where (`RandomTilesEffect.Placements(trace, cause)`) |
| `ForgeHammer` | `interval` (3), `startTurn` (2), `side` ("white"; only white or black accepted): the forge's red-hot anvil. Before that side's turn `startTurn` and every `interval` of its turns after, the square under one of its non-royal pieces on plain floor (one seeded draw) becomes a Red hot tile (cause `forge-hammer-mark`); when that side's turn ends, whatever piece stands on a red-hot square is destroyed (cause `forge-hammer`, Armored can block it) and the square turns back to floor. Reads the board every turn end, so give it `TurnInterval` with `interval` 1 |

```json
{ "name": "Beer spill", "condition": { "type": "TurnInterval", "params": { "interval": 6 } },
  "effect": { "type": "RandomTiles", "params": { "count": 3, "tile": "slippery", "duration": 4, "cause": "beer-spill" } } }
```

The gutter game's coin toss: before the first move, one coin on the centre rank of its 6x7 board (generated
armies leave the middle rank of an odd-length board empty).

```json
{ "name": "Coin toss", "condition": { "type": "GameStart" },
  "effect": { "type": "RandomTiles", "params": { "count": 1, "tile": "coin", "cause": "coin-toss",
    "squares": ["a4", "b4", "c4", "d4", "e4", "f4"] } } }
```

**Timed tiles.** Any tile can carry a lifetime (`GameState.SetTimedTile`, `Proposal.ChangeTimedTile`,
`Tile.IsTimed` / `Tile.TurnsLeft`). It is one extra variable after the def's own, so it is hashed, undone and
snapshotted. The built-in rules count it down at every turn end (both sides' turns count) and turn the tile back
into plain floor when it runs out (cause `Causes.TileExpired`). A tile placed for N turns during a turn end stays
for the next N turns. Fire and Freeze keep their own timer too; whichever runs out first clears the tile.

## Recipe 7b: a roster

A roster lists the pieces and abilities one character can ever have. Effects such as Reinforcements only draw
from it. Write one JSON file per character in `rosters/`:

```json
{ "id": "soldier", "name": "Soldier", "pieces": ["Pawn", "Knight", "Bishop"], "abilities": ["Marksman", "Piercing"] }
```

- `id` and a non-empty `pieces` list are required; `name` defaults to the id; `abilities` may be left out.
- Ids are catalog ids or map names, any case. Unknown ids, unknown fields or bad JSON fail loudly.
- The files are embedded into the engine at build time and registered by `ContentLibrary.CreateCatalog()`, so the
  Godot side needs no file access. Look one up with `catalog.FindRoster("soldier")`.
- Royal pieces in a roster are never bought by the budget.

## Recipe 8: a relic, a consumable, the clock

**Relics** (`Content/Relics/`) subclass `RelicDef`, a `GlobalDef` with an `Owner`; build one instance per side
(`TimeBankRelic.For(side)`, id `"time-bank:white"`) and add it with `state.AddGlobal(def)`. They are ordinary global
triggers, so they run in AI search, and any state goes in global variables. Register with
`.AddRelic("time-bank", TimeBankRelic.For, "TimeBankRelic")`.

**Consumables** (`Content/Consumables/`) subclass `ConsumableDef`. One global per kind holds both sides' charges
(`ConsumableDef.ChargesVar(side)`); give them with `def.Give(state, white, black)`. Override `Use(board, owner, target, into)`
to propose the effect (return false for an invalid use; the engine spends the charge) and, for targeted ones,
`GenerateTargets` to offer only useful targets (each becomes a `Move.UseConsumable(globalIndex, target)` the AI also
searches). A use is a free action: the same side acts again. Grant extra turns with
`Proposal.AddVar(VarTarget.OfSide(side), VarTarget.ExtraTurnsSlot, 1, cause)`. `Value` tells the AI what an unused
charge is worth. Register with `.AddConsumable(def, "PrototypeId")`.

**Clock.** Content proposes `Proposal.Clock(side, deltaMs, cause)` (ChronoCapture, TimeBank). The engine sums them into
`GameState.ClockMs(side)` (undone with the state, not hashed), and `Game.PlayTurn` reports the turn's change in
`TurnResult.ClockDeltaMs(side)`. The host owns the real-time countdown: subtract elapsed time, add the reported deltas.

Maps may list them (an extension; the prototype kept them in the run state):

```json
"relics": [{ "id": "TimeBankRelic", "owner": "White" }],
"consumables": [{ "id": "FortifyPotion", "owner": "White", "charges": 1 }]
```

| Content | Behaviour |
|---|---|
| `ChronoCapture` (ability) | +5 s to its side for every enemy kill credited to the piece (captures, ranged, its own explosion) |
| `TimeBankRelic` | +3 s to the owner after each of its own piece moves |
| `RoyalPromotionRelic` | an owner's non-royal, non-pawn piece reaching its last rank becomes a Queen (abilities kept) |
| `ExtraTurnPotion` | free action: bank one extra turn |
| `FortifyPotion` | free action: every empty, non-wall cell in the target's row becomes a wall |

## Recipe 8b: a spell or a spell generator

A **spell** is one ability a side casts during its own turn without ending it: a free action, like a consumable.
Each side banks at most one spell (`GameState.Spell(side)`, side variable `VarTarget.SpellSlot`); a new spell
replaces the banked one, and casting empties it. The banked spell is the side's: it outlives the piece that made it.

**Spells** subclass `SpellDef` (`Content/Spells/`). Give each a new, never-reused `Code` (the slot stores it) and add it
to `Spells.All`. Override `GenerateTargets` (each target becomes a `Move.CastSpell(target)`, written
`spell:throw-net@c5`, that the AI also searches) and `Cast(board, caster, target, into)` to propose the effect
(return false for a target it doesn't accept; the engine empties the bank). `Value` is what a banked spell is worth
to the AI. Set one up in tests or demos with `state.GiveSpell(side, spell)`.

**Spell generators** are power-ups: subclass `SpellGeneratorAbility`, name the spell it makes, and decide when in a
trigger, proposing `Generate(side)`. `PeriodicSpellGenerator` banks its spell at the end of every Nth turn of its
owner (variable 0 counts). Register it with `.AddAbility(...)`. Generators are left out of random ability draws
(`ArmySpec.Abilities` unset), so name them to hand them out: `"startingAbilities": ["net-thrower"]`.

| Content | Behaviour |
|---|---|
| `NetThrower` (generator) | banks a Throw Net at the end of every 4th turn of its owner |
| `ThrowNetSpell` | an enemy piece that isn't a king, and isn't already trapped, becomes Trapped |

In a run, casting is `battle.move` with `{ "from": -1, "to": target, "spell": true }`. The enemy keeps playing until
its turn passes, so an AI that casts still moves afterwards. The encounter HUD shows a spell button
(`common/encounter.gd`).

## Testing a new piece

1. **Unit test** in `ContentTests.cs`: set up with FEN (`Fen.Parse(fen, RuleSet.Rogue)`), `GrantAbility` / `SetTile`, then `Play(s, "e2e4")` and assert on the board. Include at least one interaction with existing content.
2. **Scenario** in `tools/make_scenarios.py`: a position whose description says what should happen, then run `python tools/make_scenarios.py`. Add an assertion to `SandboxScenarioTests.cs` so the description stays true.
3. **Playtest** in the sandbox (`sandbox/Sandbox.tscn`, the main scene): load the scenario, play it, read the wave markers and trace. The Place, Tile and Ability tools let you set up interactions without editing files.

The random-game tests (`Random_games_with_all_content_...`) also check that the hash and undo stay exact with your content in play. Add your content to that setup.
