# Blitz classes, the Protagonist, and consumables in fights

Date: 2026-12-31 · Status: draft, awaiting approval

## Intent

Blitz runs start by choosing a **class**: the army, relics and consumables you begin the ladder with. Classes are
meant to be tuned and added often, so a class is **data, not code**: a new class is a new entry in a JSON file.

The first class is **the Protagonist**: no relics, one charge of a new consumable, **Pawn in a Bottle**, and an
army **chosen from three generated sets** as the first thing you do in the run.

Today a run's consumables are display-only cards (`ItemCards` in `common/encounter.gd`); nothing hands them to a
fight. The engine already supports them (`ConsumableDef`, `Move.UseConsumable`, a free action), so this work also
makes **consumables reach the fights**: on the board as charges, usable from the HUD, and spent from the run.

## Goals

- `run/classes.json` lists the classes. Each has an id, a name, a short description, its relics (up to 3), its
  consumables (up to 2), and its army: **either** a fixed set of pieces (piece id, case slot, optional abilities)
  **or** an army offer (`offers`, `pieceValue`, `minimumPawns`). It is validated at load (a fixed set the way the
  inventory is, `RunInventory.Validate`: one king, known ids, slots inside the 2x5 case).
- The New run screen shows a **Class** picker when the mode is Blitz (next to Rank). The chosen class sets the
  run's starting relics and consumables (and its pieces, for a fixed set) in `BlitzRun.Build` and is recorded on the run definition
  as `Class` (bookkeeping, like `Rank`). `--run-blitz=<rank>` gets an optional `--run-class=<id>`, defaulting to
  the first class.
- **The Protagonist:** army offer of 3 sets, piece value 12, at least 3 pawns. No relics. Consumables:
  `pawn-in-a-bottle`, empty.
- **Army offer:** each set is a king plus pieces worth exactly `pieceValue` (pawn 1, knight 3, bishop 3, rook 5,
  queen 9; the king is free and outside the budget), at least `minimumPawns` of them pawns, no abilities. A set
  holds at most 9 pieces besides the king (the case has 10 slots). The sets on offer are all different. Generated
  with `EncounterGenerator.GenerateArmy` (an `ArmySpec` with `HasKing`, the budget and the minimum pawns), seeded
  from the run, redrawn when a set breaks the slot cap or repeats another.
- **Choosing is the first stop of the run.** A class with an army offer puts a new stop kind, `army-draft`, before
  the ladder's first fight; the run starts inside it. Its saved state is the sets on offer; its one command,
  `draft.pick` (set index), writes the chosen set to the inventory and completes the stop. There is no leaving
  without picking. A class with a fixed set has no draft stop and starts with that set.
- **Arranging a chosen set in the case:** king at col 2 of the back row; pawns fill the front row from the centre
  out (cols 2, 1, 3, 0, 4), then the back row; other pieces, most valuable first, fill the back row from the centre
  out, then any slot left. The player can rearrange between games as today.
- **Pawn in a Bottle** (`pawn-in-a-bottle`): pick an empty square that a piece can stand on, anywhere except the
  opponent's back rank; a pawn of yours appears there. It **can't move on the turn it arrives**. Like every
  consumable it is a **free action**: you still make your move that turn, with another piece.
- **Uncorked** (`uncorked`): the status that stops the new pawn. It immobilizes the piece until the end of its
  owner's current turn, then is removed (same mechanism as Frozen with 1 turn, but its own name and look, no ice).
- **Consumables reach every fight** (Board and Blitz alike): when a battle starts, each consumable in the
  inventory's slots becomes white charges on the board (two slots holding the same kind = 2 charges). Black gets 0.
- **Using one spends it from the run immediately**: its inventory slot is emptied in the same command.
- **Undo stops at a consumable use.** Using a consumable clears the battle's undo history, so undo can only take
  back moves made after it. The used item never comes back.
- **HUD:** the consumable cards become clickable on your turn. A targeted one (Pawn in a Bottle, Fortify) enters a
  pick-a-square mode like casting the banked spell: legal targets highlighted, click one to use, click the card
  again or press Escape to cancel. An untargeted one (Haste Draught) is used on click.
- A demo GIF of Pawn in a Bottle, per CLAUDE.md: `<demosDir>/consumables/pawn-in-a-bottle.gif` via a
  `DemoScenario`.

- **UI stays minimal:** the user plans a full UI overhaul later. The draft screen is three plain buttons, each
  listing its set's pieces; the consumable cards just become clickable. No art or polish.

## Non-goals

- UI polish of any of this (a full overhaul comes later).
- More classes, or classes in Board runs (Board keeps the default inventory).
- Relics reaching fights. The Protagonist has none; relics stay display-only for now.
- The AI using consumables: the enemy holds none.
- A bottle pawn joining the case. It belongs to that fight only, and isn't added to the inventory.

## Anti-goals

- Undo giving back a used consumable, or the board and inventory disagreeing about what is left.
- Code changes being needed to add or tune a class.

## Approaches

**Where the army is chosen:** on the New run screen (simple, but restarting rerolls the sets for free) or inside
the run (chosen: saved with the run, no rerolling). Inside the run, as **a ladder stop (chosen)**, which gets
saves, resume and replays from the existing encounter machinery, or as a pending choice on the run itself, which
would teach the core run code, saves and replays a new concept for the same result.

**When a used consumable leaves the inventory:**

- **A. At the end of each fight:** charges on the board, leftovers written back when the fight ends. Undo would
  give a used item back, which the user ruled out.
- **B. The moment it is used (chosen):** the command that uses it also empties its inventory slot, and the undo
  history is cleared, so nothing can bring it back. The user picked "undo stops at the bottle" over "undo goes back
  past it but the bottle stays spent".

## Details

- **Battle start** (`BattleHandler.Enter`, first entry): after `PlaceFormation`, give the inventory's consumables
  as white charges. **A later game of the same battle** (town gate game two, `BattleParameters.Next`) gets the
  consumables the inventory holds then, so a bottle used in game one is gone in game two.
- **Using one:** `BattleMove` gains a consumable flag (and the global index or consumable id) so the command
  names it, the same way `Spell` does today. The handler matches it against the legal moves, plays it, empties
  one inventory slot holding that consumable (the first, left to right), and clears `UndoPositions`.
- **Targets:** Pawn in a Bottle's `GenerateTargets` offers every empty square without a blocking tile (wall,
  etc.), excluding the opponent's back rank (rank `Height - 1` for white). This is many targets on an empty board;
  the AI's search sees them only as white's options and its node budget bounds the cost.
- **Value** for the AI's material count: 1 (a pawn).
- **The placed pawn** is a normal pawn otherwise: it can promote later, give check, block check. Placing it is
  legal only where the result leaves your king safe (the legal-move filter already ensures this).
- **Saves:** new content and a new run-definition field: bump `RunSession.ContentVersion` to v5 (old saves are
  refused, as with v4).
- Encounter changes follow the trace, RNG, state and replay contract in `AGENTS.md`, with its contract test
  harness.

## Left to the builder

- Uncorked's exact look on the board (a small cork/bottle marker, or a tint), in keeping with the status markers.
- How the HUD card shows it is selected and how its charges read.
- How the draft stop is drawn on the ladder map (any plain marker).
- Where the bottle pawn's piece-case slot mapping lands in a multi-game battle (`CaseSlots.Map` already hands
  left-over white pieces to free slots).

## Calls made without the user (open to change)

- The arrangement rule for a chosen set, the 9-piece cap, distinct sets, and no abilities in the sets.
- The bottle can't target walls or other blocking tiles; it can target your own back rank.
- Undo is cleared by any consumable use, not just the bottle.
- The class picker appears only for Blitz.
