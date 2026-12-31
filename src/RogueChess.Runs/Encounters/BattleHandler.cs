using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Serialization;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Core;
using RogueChess.Engine.Encounters;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;

namespace RogueChess.Runs;

public sealed record BattleParameters
{
    public string? Fen { get; init; }
    public bool StandardRules { get; init; }
    public int Width { get; init; } = 6;
    public int Height { get; init; } = 6;
    /// <summary>Kept so older definitions still read; never used. The player's army is the run's inventory, placed
    /// when the battle is first entered. Not written out, so it no longer reaches resolved encounters or hashes.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public ArmySpec? Player { get; init; }
    public ArmySpec Enemy { get; init; } = new() { PieceValue = 8 };
    public AgentProfile Ai { get; init; } = AgentProfile.Casual with { TimeBudgetMs = 0 };
    public bool AllowUndo { get; init; } = true;
    /// <summary>Board effects active for the whole battle, in the map format
    /// (<c>{ "id", "name", "condition": {...}, "effect": { "type", "params" } }</c>), e.g. the bartender's beer spill.
    /// Left out of the JSON when absent, so runs without effects keep their hashes.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public List<JsonElement>? BoardEffects { get; init; }
    /// <summary>The next game of a multi-game battle (the town gate): when the player wins this one, the encounter
    /// goes on with a fresh board built from <c>Next</c>, the player keeping only the pieces they have left (with
    /// their abilities); <c>Next.Player</c> is ignored. Left out of the JSON when absent.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public BattleParameters? Next { get; init; }
    /// <summary>Presentation only: the board's finish for this game (inn/chess_set.gd board styles, e.g. the town
    /// gate's second game on "gilded_wood"); absent, the scene's own board. Never read by the rules. Left out of the
    /// JSON when absent.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? BoardStyle { get; init; }

    /// <summary>The parameters of game <paramref name="stage"/> (0 = this one, 1 = <see cref="Next"/>...).</summary>
    public BattleParameters Stage(int stage)
    {
        var p = this;
        for (int i = 0; i < stage; i++) p = p.Next ?? throw new InvalidOperationException($"The battle has no game {stage + 1}.");
        return p;
    }
}
public sealed class BattleState
{
    public GameStateSnapshot Position { get; set; } = new();
    public List<GameStateSnapshot> UndoPositions { get; set; } = new();
    /// <summary>Which game of a multi-game battle is being played (<see cref="BattleParameters.Next"/>); 0, the first,
    /// is left out of the JSON so single-game battles keep their hashes.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public int Stage { get; set; }
    /// <summary>Whether the battle has begun: the player's army is on the board and the game's start has run. A
    /// generated battle is stored unstarted (the enemy side and board effects only) and starts on its first entry,
    /// from the run's inventory as it is then; a FEN battle is a fixed position and starts at generation. Left out of
    /// the JSON while false.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool Started { get; set; }
    /// <summary>Whether the run's consumables have been put on the board as the player's charges (on first entry,
    /// for generated and FEN battles alike). Left out of the JSON while false.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool Equipped { get; set; }
    /// <summary>Undo can't go back below this many <see cref="UndoPositions"/>: a used consumable is gone for good. The
    /// list itself is kept, so its first entry stays the formation (the piece case reads it). Left out of the JSON at 0.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public int UndoFloor { get; set; }
    /// <summary>Whether a <c>battle.undo</c> has a position to go back to.</summary>
    [JsonIgnore]
    public bool CanUndo => UndoPositions.Count > UndoFloor;
}
public interface IBattleUndoPolicy
{
    string Version { get; }
    void Apply(EncounterContext context);
}
public sealed class FreeBattleUndo : IBattleUndoPolicy
{
    public string Version => "free-v1";
    public void Apply(EncounterContext context) { }
}

public sealed class BattleHandler : IEncounterHandler
{
    private readonly Catalog _catalog = ContentLibrary.CreateCatalog();
    private readonly IBattleUndoPolicy _undoPolicy;
    /// <summary>The largest board side any battle may use, scene boards included.</summary>
    public const int MaxBoardSide = 10;
    // Kept so the handler version (and existing run manifests) still name scene encounters.
    private readonly bool _requireInnBoard;
    public string Version => $"battle-v1/{_undoPolicy.Version}/inn={_requireInnBoard}";
    public BattleHandler(IBattleUndoPolicy? undoPolicy = null, bool requireInnBoard = false)
        { _undoPolicy = undoPolicy ?? new FreeBattleUndo(); _requireInnBoard = requireInnBoard; }

    public EncounterDefinition Resolve(EncounterDefinition definition)
    {
        var parameters = Validated(RunJson.Decode<BattleParameters>(definition.Parameters));
        var resolved = definition with { Parameters = RunJson.Data(parameters) };
        return resolved;
    }
    /// <summary>Checks one game's parameters (and the games after it), returning them with the AI's wall-clock cutoff off.</summary>
    private BattleParameters Validated(BattleParameters parameters, bool isNext = false)
    {
        if (parameters.Width < 2 || parameters.Width > MaxBoardSide || parameters.Height < 2 || parameters.Height > MaxBoardSide
            || parameters.Enemy.PieceValue < 0 || parameters.Enemy.PieceValue > 100
            || parameters.Enemy.AbilityValue < 0 || parameters.Enemy.AbilityValue > 100
            || parameters.Enemy.MinimumPawns < 0 || parameters.Enemy.MinimumPawns > 20)
            throw new FormatException("Invalid battle dimensions or army budget.");
        // The resolved profile, including disabled wall-clock cutoff, is embedded in the run header.
        var ai = parameters.Ai with { TimeBudgetMs = 0 };
        if (ai.MaxDepth < 1 || ai.MaxDepth > 12 || ai.NodeBudget < 1 || ai.NodeBudget > 2_000_000
            || ai.TableBits < 8 || ai.TableBits > 20 || ai.QuiescenceDepth < 0 || ai.QuiescenceDepth > 12)
            throw new FormatException("AI requires bounded deterministic work limits.");
        _ = new AgentFactory().Create(ai);
        try { _ = CreateBoardEffects(_catalog, parameters); }
        catch (Exception e) when (e is not FormatException) { throw new FormatException($"Invalid board effect: {e.Message}", e); }
        parameters = parameters with { Ai = ai };
        // A generated first game puts the player's 5-wide, 2-deep case on ranks 0-1, clear of the enemy's half.
        if (parameters.Fen == null && !isNext && (parameters.Width < RunInventory.Columns || parameters.Height < 3))
            throw new FormatException($"A generated battle needs a board at least {RunInventory.Columns} wide and 3 deep for the player's army.");
        // Validate a FEN before a run can start. Every board, scene or not, is at most 10x10.
        if (parameters.Fen != null)
        {
            var state = Fen.Parse(parameters.Fen, parameters.StandardRules ? RuleSet.Standard : RuleSet.Rogue);
            if (state.Width > MaxBoardSide || state.Height > MaxBoardSide)
                throw new FormatException($"Boards can be at most {MaxBoardSide}x{MaxBoardSide}.");
        }
        if (parameters.Next is { } next)
        {
            if (next.Fen != null) throw new FormatException("A later game is built from the player's surviving pieces; it can't have a FEN.");
            parameters = parameters with { Next = Validated(next, isNext: true) };
        }
        return parameters;
    }
    /// <summary>Each rematch the enemy army's piece budget grows: +1 for the first and second, a second copy of
    /// its starting ability (the bartender's second Bouncer) instead for the third, then +1 every rematch after.</summary>
    public EncounterDefinition Rematch(EncounterDefinition definition, int round)
    {
        if (round <= 0) return definition;
        var p = RunJson.Decode<BattleParameters>(definition.Parameters);
        var enemy = p.Enemy with { PieceValue = Math.Min(100, p.Enemy.PieceValue + RematchPieceBonus(round)) };
        if (round >= 3 && enemy.StartingAbilities is { Count: > 0 })
            enemy = enemy with { StartingAbilityCount = (enemy.StartingAbilityCount ?? 1) + 1 };
        return definition with { Parameters = RunJson.Data(p with { Enemy = enemy }) };
    }
    /// <summary>How much the enemy's piece budget has grown by rematch <paramref name="round"/>.</summary>
    public static int RematchPieceBonus(int round) => round <= 2 ? Math.Max(0, round) : round - 1;
    public StatePayload Generate(EncounterDefinition definition, ulong seed)
    {
        var p = RunJson.Decode<BattleParameters>(definition.Parameters);
        var rules = p.StandardRules ? RuleSet.Standard : RuleSet.Rogue;
        // A generated battle holds only the enemy (in its own half, never on the player's ranks 0-1) until it is
        // entered: the player's army comes from the inventory then (see Enter). p.Player is no longer read.
        var state = p.Fen != null ? Fen.Parse(p.Fen, rules) : EncounterGenerator.BuildBattle(Array.Empty<ArmyPiece>(),
            EncounterGenerator.GenerateArmy(p.Enemy, _catalog, RunRandom.Derive(seed, "enemy")),
            p.Width, p.Height, RunRandom.Derive(seed, "placement"), rules);
        foreach (var (def, vars) in CreateBoardEffects(_catalog, p)) state.AddGlobal(def, vars);
        state.SeedRandom(RunRandom.Derive(seed, "battle"));
        bool started = p.Fen != null;
        if (started) Begin(state);
        return StatePayload.From("battle", new BattleState { Position = state.Capture(), Started = started });
    }
    public void Enter(EncounterContext context)
    {
        var battle = context.Encounter.Data.As<BattleState>("battle");
        var parameters = RunJson.Decode<BattleParameters>(context.Encounter.Definition.Parameters);
        CreateBoardEffects(_catalog, parameters.Stage(battle.Stage));
        var board = GameState.Restore(battle.Position, _catalog);
        if (!battle.Started)
        {
            // First entry: the player's army goes on from the case as it is now, and from here on it is the battle's
            // own. The placed position is the earliest undo point.
            EncounterGenerator.PlaceFormation(board, RunInventory.Read(context.State.Inventory).ToArmy(_catalog));
            Begin(board);
            battle.Started = true;
            battle.UndoPositions.Clear();
            battle.UndoFloor = 0;
        }
        if (!battle.Equipped)
        {
            Equip(board, context.State);
            board.ClearHistory();
            battle.Equipped = true;
        }
        Advance(context, ref board, battle, parameters);
        battle.Position = board.Capture();
        context.Encounter.Data = StatePayload.From("battle", battle);
    }
    public void Execute(EncounterContext context, RunCommand command)
    {
        var battle = context.Encounter.Data.As<BattleState>("battle");
        var parameters = RunJson.Decode<BattleParameters>(context.Encounter.Definition.Parameters);
        CreateBoardEffects(_catalog, parameters.Stage(battle.Stage));
        var board = GameState.Restore(battle.Position, _catalog);
        switch (command.Type)
        {
            case "battle.move":
                if (board.SideToMove != Side.White) throw new CommandRejectedException("Wait for your turn.");
                var requested = RunJson.Decode<BattleMove>(command.Parameters);
                var legal = new List<Move>();
                MoveGenerator.GenerateLegal(board, legal);
                if (requested.Consumable is { } consumableId)
                {
                    var use = legal.FirstOrDefault(m => m.IsConsumable && m.To == requested.To
                        && board.Globals[m.Aux].Def.Id == consumableId);
                    if (!use.IsConsumable) throw new CommandRejectedException("You can't use that here.");
                    Play(context, board, use);
                    context.State.Inventory = RunInventory.Read(context.State.Inventory).Spend(consumableId).ToPayload();
                    // A used item is gone for good: undo can't go back past it.
                    battle.UndoFloor = battle.UndoPositions.Count;
                    Advance(context, ref board, battle, parameters);
                    break;
                }
                var candidates = legal.Where(m => !m.IsConsumable && m.From == requested.From && m.To == requested.To
                    && m.Is(MoveFlags.Free) == requested.Free && m.IsSpell == requested.Spell
                    && (requested.Promotion < 0 || m.Promotion == requested.Promotion)).ToList();
                if (candidates.Count == 0) throw new CommandRejectedException("That move is not legal.");
                battle.UndoPositions.Add(board.Capture());
                Play(context, board, candidates[0]);
                Advance(context, ref board, battle, parameters);
                break;
            case "battle.undo":
                if (!parameters.Stage(battle.Stage).AllowUndo || !battle.CanUndo) throw new CommandRejectedException("No move to undo.");
                _undoPolicy.Apply(context); // Inventory costs survive board restoration, and transaction rollback covers rejection.
                board = GameState.Restore(battle.UndoPositions[^1], _catalog);
                battle.UndoPositions.RemoveAt(battle.UndoPositions.Count - 1);
                context.State.UndosUsed++;
                break;
            case "battle.resign":
                context.Complete("enemy");
                break;
            default: throw new CommandRejectedException($"Unsupported battle command '{command.Type}'.");
        }
        battle.Position = board.Capture();
        context.Encounter.Data = StatePayload.From("battle", battle);
    }
    /// <summary>Build the battle's board effects and register them in <paramref name="catalog"/> so saved positions
    /// that hold them can be restored. Effect ids are derived from their condition and effect, so this is stable.</summary>
    /// <summary>Registers the board effects of every game of the battle (<see cref="BattleParameters.Next"/>), so a saved
    /// position from any of them can be restored.</summary>
    public static void RegisterBoardEffects(Catalog catalog, BattleParameters parameters)
    {
        for (var p = parameters; p != null; p = p.Next) CreateBoardEffects(catalog, p);
    }
    public static List<(GlobalDef Def, int[] Vars)> CreateBoardEffects(Catalog catalog, BattleParameters parameters)
    {
        var effects = new List<(GlobalDef, int[])>();
        foreach (var entry in parameters.BoardEffects ?? new())
        {
            string type = entry.TryGetProperty("effect", out var effect) && effect.TryGetProperty("type", out var t)
                ? t.GetString() ?? "" : "";
            var factory = catalog.FindBoardEffect(type) ?? throw new FormatException($"Unknown board effect '{type}'.");
            var (def, vars) = factory(entry);
            if (catalog.FindGlobal(def.Id) == null) catalog.AddGlobal(def);
            effects.Add((catalog.FindGlobal(def.Id)!, vars));
        }
        return effects;
    }
    private void Advance(EncounterContext context, ref GameState board, BattleState battle, BattleParameters parameters)
    {
        var p = parameters.Stage(battle.Stage);
        var outcome = board.Rules.Evaluate(board);
        // The enemy plays until its turn passes: a free action (a spell, a consumable) leaves it to move again.
        // Free actions spend what they use, so this ends; the cap only guards against a content bug.
        for (int actions = 0; outcome == GameOutcome.Ongoing && board.SideToMove == Side.Black; actions++)
        {
            if (actions >= MaxEnemyActionsPerTurn) throw new InvalidOperationException("The enemy kept acting without ending its turn.");
            var profile = p.Ai with { TimeBudgetMs = 0, Seed = RunRandom.Derive(context.Seed, $"ai/{context.Encounter.Definition.Id}") };
            var decision = new AgentFactory().Create(profile).Decide(board.Clone(), context.Cancellation);
            context.Cancellation.ThrowIfCancellationRequested();
            if (decision.Move is not { } move) throw new InvalidOperationException("AI did not return a move for an ongoing game.");
            Play(context, board, move);
            outcome = board.Rules.Evaluate(board);
        }
        // A won game with another after it: the battle goes on with the next game instead of ending.
        if (outcome == GameOutcome.WhiteWins && p.Next != null)
        {
            board = StartNextGame(context, board, battle, parameters);
            return;
        }
        if (outcome != GameOutcome.Ongoing) context.Complete(outcome switch
        {
            GameOutcome.WhiteWins => "player", GameOutcome.BlackWins => "enemy", _ => "draw",
        });
    }
    private const int MaxEnemyActionsPerTurn = 16;

    /// <summary>Runs the game's start (turn-start effects, GameStart board effects) on a fully set-up board.</summary>
    private static void Begin(GameState state)
    {
        Game.BeginGame(state);
        state.ClearHistory();
    }

    /// <summary>
    /// Builds the next game of the battle: the player's pieces still on <paramref name="won"/> (with their abilities and
    /// ability variables) against a fresh enemy army, both placed as a battle's armies always are, with the next game's
    /// board effects. Undo can't go back into the game just won.
    /// </summary>
    private GameState StartNextGame(EncounterContext context, GameState won, BattleState battle, BattleParameters parameters)
    {
        int stage = battle.Stage + 1;
        var next = parameters.Stage(stage);
        var carried = won.PiecesOnBoard(Side.White).OrderBy(piece => piece.Square).Select(Carry).ToList();
        string id = context.Encounter.Definition.Id;
        var state = EncounterGenerator.BuildBattle(carried,
            EncounterGenerator.GenerateArmy(next.Enemy, _catalog, RunRandom.Derive(context.Seed, $"{id}/enemy/stage{stage}")),
            next.Width, next.Height, RunRandom.Derive(context.Seed, $"{id}/placement/stage{stage}"),
            next.StandardRules ? RuleSet.Standard : RuleSet.Rogue);
        foreach (var (def, vars) in CreateBoardEffects(_catalog, next)) state.AddGlobal(def, vars);
        Equip(state, context.State);
        state.SeedRandom(RunRandom.Derive(context.Seed, $"{id}/battle/stage{stage}"));
        Game.BeginGame(state);
        state.ClearHistory();
        battle.Stage = stage;
        battle.UndoPositions.Clear();
        battle.UndoFloor = 0;
        context.Effects.Add(new BattleStep(state.Capture(), -1, -1, false, NewGame: true));
        return state;
    }

    /// <summary>The run's consumables as the player's charges on <paramref name="board"/>: one global per kind.</summary>
    private void Equip(GameState board, RunState run)
    {
        foreach (var (def, charges) in RunInventory.Read(run.Inventory).ConsumableCharges(_catalog)) def.Give(board, charges, 0);
    }

    private static ArmyPiece Carry(Piece piece) => new(piece.Def, piece.Abilities.Select(a => a.Def).ToList(),
        piece.Abilities.ToDictionary(a => a.Def, a => Enumerable.Range(0, a.VarCount).Select(a.Var).ToArray()));

    private static void Play(EncounterContext context, GameState board, Move move)
    {
        bool enemy = board.SideToMove == Side.Black;
        var result = Game.PlayTurn(board, move);
        if (!result.Accepted) throw new InvalidOperationException($"Battle resolution failed: {result.RejectReason}");
        board.ClearHistory();
        context.Effects.Add(new BattleStep(board.Capture(), move.IsSpell || move.IsConsumable ? move.To : move.From, move.To, enemy));
        // Clock time the engine gives or takes from your side (Chrono capture, clock relics) goes on the run clock.
        if (result.WhiteClockDeltaMs != 0) context.AdjustTimer(result.WhiteClockDeltaMs, "battle");
    }
}
