# Fog of war: design

## Intent

A board effect that limits what the player sees. The player sees everything within a
**vision radius** of any of their pieces. Enemies outside that range still show on their real
squares, but as a generic "unknown piece". An unknown piece with any ability shows as
"unknown piece with a power", which doesn't say which piece it is or which power it has.
Squares out of sight are drawn much darker, on any board.

## Goals

- Engine: `FogOfWarEffect(visionRadius)`, with JSON
  `{ "condition": { "type": "GameStart" }, "effect": { "type": "FogOfWar", "params": { "visionRadius": 1 } } }`.
- Visible squares are those within Chebyshev distance `visionRadius` of any of the player's
  (White's) pieces. Diagonals count as 1.
- The effect is active whenever the board holds a fog-of-war global. It needs no proposals and
  no extra state, because what is visible follows from the position, which keeps undo and
  replay free.
- A pure `Visibility` helper computes the visible squares for a side, or "everything" when
  there is no fog.
- `InnMatch` filters what it gives the view:
  - `Pieces()`: a hidden enemy goes out with symbol `?` and `powered: true/false`, with no
    badges and no Armored look.
  - `Tiles()` leaves out tiles on hidden squares.
  - `Describe()` says "Unknown piece" or "Unknown piece (empowered)", and nothing for a hidden
    empty square.
  - `DarkSquares()` lists the squares to shade.
- `chess_set.gd`:
  - Draws `?` pieces with the unknown and unknown-powered models.
  - Swaps the model when a piece is revealed or hidden again. The existing "symbol changed"
    rebuild already does this.
  - `show_vision(dark_squares)` draws the darkness overlay and updates on every refresh or move.

## Assets (built by subagents in parallel)

1. The unknown enemy piece, plus a "has a power" variant (for example, a glowing mark or
   aura). Both are built through the asset pipeline and sized like the wood HD pieces.
2. A darkness overlay for each square. It makes hidden squares much darker on any board style
   and size. It uses the shared shader library and stays within the budgets in
   docs/PERFORMANCE.md.

## Non-goals

- The enemy AI keeps full vision.
- Fog of war is not placed on a map or in an encounter yet. A sandbox map is enough to try it.
- No partial memory ("last seen as a knight").

## Anti-goals

- No hidden information reaches the view, not even in the hover text, ability tags or the
  Armored look.
- The fog doesn't change game state, the move trace or the hash.

## Approaches

- **A (picked).** The engine computes visibility, and `InnMatch` filters before the view.
  This is leak-proof and testable.
- **B.** Hide only in the board view. Rejected, because the full data still reaches the view
  and can't be tested.
- **C.** Repaint dark tiles every turn. Rejected, because it clashes with real tiles and fills
  the move trace.

## Builder's calls

- The pieces captured off-board keep their real look. A captured enemy is revealed as it
  leaves the board.
- The last-move marks and the check mark still show, because positions are known anyway.
- Tests cover visibility at radius 1 and 2, loading from JSON, and filtered piece data. The
  demos are a still of the assets and a fog-of-war GIF or still for board-effects.
