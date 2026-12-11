# Town gate: two games in one encounter (design)

## What the user asked for

**Game 1** is played on a 6x6 board.
- The enemy has no king. Its army is 2 knights and 3 pawns.
- The player wins by getting their king to one of the two middle squares of the enemy's back rank (c6 and d6).
- The player's army is the usual one: a king and a 10-point budget that includes a knight and a bishop.

**Game 2** starts as soon as the king arrives.
- The player keeps the pieces that survived game 1.
- The enemy has a king plus 1 rook, 1 knight and 4 pawns.
- The Reinforcements board effect is active.
- The win condition is the usual one: capture the king.

## Builder's calls

- **The win is immediate.** It happens the moment a king lands on a goal square, whether by a plain move or a capture. This differs from the coin, where the king has to survive a reply.
- **Engine: `GoalTile` (id `gate`).** A royal that lands on it wins for its side (WonSlot). Because it counts as `IsRoyalGoal`, the AI's existing goal-distance term pulls the player's king toward it and makes the enemy defend it.
- **Engine: the `RoyalGoal` board effect** has the parameters `{ squares, side = white }`.
  - It fires at GameStart and turns the listed squares into goal tiles.
  - It also declares that the opponent of `side` plays without a king, through `GlobalDef.SparesRoyalLoss(side)`. `RuleSet.Evaluate` then doesn't award a win just because the opponent has no royals. The AI already handles a side that starts with no royal (`_blackHadRoyals`).
- **Runs: stages.** `BattleParameters.Next` (optional; omitted from the JSON when null) holds the next game. `BattleState.Stage` (omitted when 0) says which game is active.
  - When the player wins a game that has a `Next`, the handler doesn't complete the encounter. It builds the next game instead.
  - The player's army in game 2 is their surviving pieces, with their abilities and ability variables. They are placed by the usual `EncounterGenerator.BuildBattle`, which fills the home ranks.
  - The enemy army and the board effects come from `Next`, with the seeds `enemy/stage1`, `placement/stage1` and `battle/stage1`.
  - Undo can't step back into game 1: the undo history is cleared when game 2 starts.
  - The new game arrives as one `BattleStep` with `NewGame: true`.
- **View.** `InnMatch` emits a `StageStarted` signal for a new-game frame. `encounter.gd` rebuilds the board for it, with no slide animations, and calls the overridable hook `_stage_started(stage)`. The town gate uses that hook to say a line.
- **Reinforcements in game 2.**
  - Side black, the `soldier` roster, `pieceValue` 3.
  - Every 5 turns from turn 4.
  - Spawn squares: the back-rank squares the king doesn't start on, `a6`, `b6`, `e6`, `f6`.
- **Rematches** scale only game 1's enemy budget, as for any battle. Game 2 is unchanged.

## Approaches considered

1. **Stages inside `BattleHandler` (picked).** It reuses everything a battle has: saving, replay, undo, the clock and the view.
2. **A separate `GateHandler`.** It would duplicate the battle plumbing that AGENTS.md says to share.
3. **Two map encounters with the army carried between them.** The run state has no per-piece carry-over, and the map would show two nodes for what is one place.
