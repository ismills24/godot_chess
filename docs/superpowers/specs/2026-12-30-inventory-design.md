# Inventory: piece case, relic and consumable slots

Date: 2026-12-30 · Status: draft, awaiting approval

## Intent

Right now each encounter gives the player a fresh random army (`EncounterGenerator.GenerateArmy` on the
encounter's `player` ArmySpec). This changes the game into a roguelike where **you own one army for the whole
run**, arranged by you, plus slots for the relics and consumables the upcoming shop update will sell. The army's
layout is a strategic choice: where a piece sits in your case is where it starts every fight.

## Goals

- A run inventory holding **10 piece slots (a 2×5 grid)**, **3 relic slots** and **2 consumable slots**.
- The piece grid **replaces the random player army everywhere**: Board runs, Blitz, every encounter kind.
  Same army every fight.
- **The king takes one of the 10 slots.** The grid must always hold exactly one king; you can't start a fight
  without it, and it can't be removed.
- **The grid's position is the starting position**, for any board size (see Placement).
- **A 3D case asset**, built through the asset pipeline (TRELLIS.2 in WSL → Blender → GLB, per
  `docs/ASSET_GENERATION_PIPELINE.md`), reusable like the boards and pieces. It sits **beside the board in every
  encounter**.
- **Relics shown as UI cards top-left, consumables as UI cards top-right** during a fight.
- **A rearrange screen between games**, where the case is open and you drag pieces between slots.

## Non-goals (for now)

- Getting relics or consumables: the shop update will fill the slots. Here the slots exist, save, and render
  (empty or with whatever the run definition puts in them).
- Relic/consumable card art and final look: plain cards; revisited later.
- Permanent piece loss: captured pieces come back for the next fight. (My call; revisit later.)
- Boards narrower than 5 files: the user guarantees they don't occur; reject with a clear error if they do.
- Rearranging inside an encounter, or the case on the map itself.

## Anti-goals

- The case must not be hand-built from boxes in GDScript or a procedural-only shader (it must come from the
  pipeline; see the project's asset rules).
- No change that breaks the AGENTS.md determinism contract: runs stay replayable from their trace, and
  rearranging is a recorded run command, not hidden UI state.
- No regression of `tools/perf/baseline.json` in the encounter scenes the case is added to.

## Decisions made with the user

- Approach A (below): the army lives in the run's existing `RunState.Inventory` payload.
- King occupies a slot; exactly one required.
- Board placement is generic over board width (centred, below).
- Case is in-encounter **presentation only**: when the fight starts the pieces lift out onto their squares;
  when it ends every piece (including captured ones) flies back into its own slot and the lid closes.
- Rearranging happens **only between games**: on its own screen, opened from the map now, and later from the
  shop and from inventory-related rewards.
- Relics/consumables: plain UI cards for now, also shown beside the case on the rearrange screen.

## Approaches considered

- **A. The army in `RunState.Inventory` (chosen).** That payload already exists, is copied from the run
  definition into every run (Board and Blitz), saved and hashed, and is empty today. The shop update can write
  to it directly.
- B. A new typed `RunState.Army` field: nicer typing, but a second inventory beside the empty one, a run-state
  format change and moved hashes everywhere.
- C. Keep `GenerateArmy`, feeding it the inventory as required pieces plus a fixed placement: least code, but
  bends a points-budget builder into something it isn't.

## Design

### Data (in `RunState.Inventory`, payload kind `"inventory"`, version 1)

```jsonc
{
  "pieces": [   // exactly 10 entries, one per slot; null = empty slot
    { "piece": "king", "abilities": [], "col": 2, "row": 0 }, ...
  ],
  "relics": [null, null, null],        // 3 relic base ids or null
  "consumables": [null, null]          // 2 consumable ids or null
}
```

- `col` 0–4 left to right; `row` 0 = **back rank**, row 1 = the rank in front of it. (Slots may be empty, so a
  grid can hold fewer than 10 pieces; exactly one king is required.)
- Abilities carried as ids (and ability vars if any) so a piece's upgrades persist through the run.
- Validation: 10 slots, unique (col,row) per piece, exactly one royal piece, known ids, at most 3 relics and
  2 consumables.

**Default army** (my call): a new run with an empty inventory gets a standard ten: pawns across row 1, and
row 0 = rook, knight, king, queen, bishop (king centred). `prototype.json`, `blitz.json` and the Blitz builder
put it in their `inventory` so it's explicit in the definition. Exact back-row order is the builder's call.

### Placement

For a board `W` wide (`W >= 5`): the grid starts at file `floor((W - 5) / 2)`, so on 6 wide the spare file is on
the right. White's row 0 goes on rank 0, row 1 on rank 1. The enemy keeps its current placement in its own half.
Deterministic: no RNG for the player side.

### When the army goes on the board

Encounter data is generated in `RunSession.Start` for every encounter at once (and again on a rematch),
**before** the player could rearrange. So the player's pieces must be placed **when the encounter is entered**,
from the inventory as it is then: `Generate` builds the enemy side and board effects; `Enter` (on first entry
to a not-yet-started battle) places the player's army from `RunState.Inventory`. The builder picks the exact
mechanism, keeping traces deterministic (the inventory is part of run state, so replay reproduces it).

Within an encounter nothing changes: the town gate's second game still carries over the pieces that survived the
first (`StartNextGame`); that is in-encounter and is not the inventory.

After an encounter ends, the inventory is untouched (no permanent loss), so the next fight starts from the full
case.

The `player` ArmySpec is removed from encounter definitions in `run/prototype.json`, `run/blitz.json` and the Blitz
builder; `BattleParameters.Player` is no longer read for runs. (Other users of `GenerateArmy`, e.g. Reinforcements
board effects and enemy armies, are untouched.)

### Rearranging (run command)

A new run command, e.g. `inventory.arrange`, accepted only in the `Overworld` phase, carrying the new slot layout
(a permutation of the current pieces: rearranging can't add or remove pieces). It's recorded in the trace like any
other command. Later the shop/reward flows will issue their own inventory commands.

### Presentation

- **Case asset:** a chess-piece case with a hinged lid and a 2×5 grid of slots that fit the HD pieces (all 7
  piece styles). Relics and consumables are not in the case (they are 2D cards). Generated via
  TRELLIS.2 from a reference image, processed and exported in Blender, kept with its source and export script in
  the repo like the inn props. Look (my call): dark wood with felt-lined slots, matching the default wood piece
  style. Within PERFORMANCE.md asset budgets.
- **In encounters:** the case sits beside the board, inside the camera envelope, in every encounter scene (inn,
  sewer, town gate, forge, gutter, the others). Fight start: pieces lift out of their slots and land on their
  squares. Fight end: every piece flies back to its own slot, lid closes. Static otherwise; scenes stay baked.
- **Cards:** during a fight, relic cards top-left (3 slots), consumable cards top-right (2 slots); empty slots
  show as empty card outlines.
- **Rearrange screen:** opened from the map (and later the shop/rewards): the case open, pieces in their slots,
  drag a piece to another slot (dropping on an occupied slot swaps). Relic and consumable cards beside it.
  Confirm sends `inventory.arrange`.

### Verification

- Engine tests: validation, default army, placement on 5/6/8-wide boards, rearrange command accepted/rejected
  by phase and content, replay reproduces state (AGENTS.md contract harness).
- Perf: `tools/perf/profile_all.sh` on every encounter scene that gains the case, before and after; no
  regression; ratchet if improved.
- Demos (CLAUDE.md): PNG still of the case asset (`demos/assets/piece-case.png`), play-view stills of an
  encounter with the case, PNG of the rearrange screen and in-fight cards (`demos/other/`).

## Settled after review (my calls, open to correction)

1. **FEN encounters** (`BattleParameters.Fen`): none exist in `run/*.json` today. An authored FEN keeps its own
   white side (a fixed puzzle). Every generated battle uses the inventory. `StandardRules` doesn't change that.
2. **Enemy placement and hashes:** the enemy is placed in its own half and never on ranks 0–1, which are held for
   the player even before the player is placed. Splitting placement in two will move existing seeded positions,
   golden traces and state hashes. Regenerating those fixtures in step 1 is expected and fine.
3. **When the army is placed:** once, on the first `Enter` of a battle that hasn't started yet. From then on it is
   frozen into the battle's own state, so a later inventory change can't touch a fight in progress. A rematch
   builds a fresh battle and so places from the inventory as it is then. Undo never reaches back before placement:
   the placed position is the battle's first undo point.
4. **Town gate:** the player's king comes from the inventory in both games, and the existing rules for each game
   decide what losing it means. Game two carries over the pieces that survived game one, as it does today, not a
   fresh set from the case.
5. **Abilities:** inventory pieces go on the board with exactly the abilities (and ability variables) they carry,
   with no budget involved. Ids are checked against the live `Catalog` when the run starts and when the army is
   placed. An unknown id is an error.
6. **Blitz:** today Blitz gives the player the same ArmySpec at every rank, so Blitz and Board runs share one
   default ten. If ranks ever need different starting armies, the run definition's `inventory` is already the
   place to set it per run.
7. **Save and trace format:** filling `Inventory` changes digests. Regenerate fixtures, with no version bump
   beyond the payload's own `version: 1`.
8. **Which scenes get the case:** every scene that hosts a battle, which is every encounter scene. Shops don't
   get one. Each scene is profiled. A budget failure in one scene is fixed in that scene and doesn't block work on
   the others.

## Work split (subagents, in order)

1. Inventory data, validation, default army, placement at encounter entry, the rearrange command, removing the
   player ArmySpec, tests.
2. Case asset via TRELLIS → Blender → GLB (parallel with 1).
3. Case beside the board in encounter scenes, lift-out / fly-back, relic and consumable cards.
4. Rearrange screen from the map.

## Left to the builder

- Exact JSON field names, the command's name and shape, and how `Enter` detects a not-yet-placed battle.
- Default back-row order.
- Where exactly the case sits per scene, within each scene's camera envelope.
- Animation timing (keep it short).
