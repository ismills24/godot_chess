using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Consumables;
using RogueChess.Engine.Core;
using RogueChess.Engine.Encounters;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using RogueChess.Runs;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>Consumables in run battles: the inventory's consumables become the player's charges when a battle starts,
/// using one empties its slot at once, and undo can't go back past a use.</summary>
public class ConsumableBattleTests
{
    private const string Bottle = "pawn-in-a-bottle";
    private static RunCommand Enter => RunCommand.Create("world.move", new WorldMove(1, 1));

    private static RunInventory Holding(params string?[] consumables) => RunInventory.Default() with { Consumables = consumables };

    private static RunDefinition Definition(RunInventory player) => new()
    {
        StartX = 0,
        Inventory = player.ToPayload(),
        Encounters = new() { new() { Id = "battle", Kind = "battle", X = 1, Y = 1,
            Parameters = RunJson.Data(new BattleParameters
            {
                Width = 6, Height = 6,
                Enemy = new ArmySpec { PieceValue = 8, MinimumPawns = 3, Pieces = new[] { "pawn", "knight", "bishop" } },
                Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 1500, QuiescenceDepth = 1 },
            }) } },
    };

    private static GameState Board(RunState state)
    {
        var catalog = ContentLibrary.CreateCatalog();
        var encounter = state.Encounters.Single();
        var battle = encounter.Data.As<BattleState>("battle");
        BattleHandler.RegisterBoardEffects(catalog, RunJson.Decode<BattleParameters>(encounter.Definition.Parameters));
        return GameState.Restore(battle.Position, catalog);
    }
    private static BattleState Battle(RunState state) => state.Encounters.Single().Data.As<BattleState>("battle");
    private static RunInventory Inventory(RunState state) => RunInventory.Read(state.Inventory);
    private static int Charges(RunState state, Side side) => PawnInABottle.Instance.Charges(Board(state), side);

    private static RunCommand Use(int target, string id = Bottle, string encounter = "battle")
        => RunCommand.Create("battle.move", new BattleMove(-1, target, Consumable: id), encounter);

    /// <summary>The first square the bottle may go to, on rank 2 (in front of the player's pawns).</summary>
    private static int BottleSquare(RunState state)
    {
        var board = Board(state);
        var targets = new List<int>();
        PawnInABottle.Instance.GenerateTargets(board, Side.White, targets);
        return targets.First(t => board.RankOf(t) == 2);
    }

    /// <summary>The player's first legal quiet move by a non-royal piece that doesn't hang it.</summary>
    private static RunCommand QuietMove(RunState state)
    {
        var board = Board(state);
        var legal = new List<Move>();
        MoveGenerator.GenerateLegal(board, legal);
        var m = legal.First(m => !m.IsFreeAction && !m.IsCapture && !m.Is(MoveFlags.Ability)
            && board.PieceAt(m.From) is { Def.IsRoyal: false } && !Hangs(board, m));
        return RunCommand.Create("battle.move", new BattleMove(m.From, m.To, m.Promotion, m.Is(MoveFlags.Free)), "battle");
    }
    private static bool Hangs(GameState board, Move move)
    {
        var after = board.Clone();
        if (!Game.PlayTurn(after, move).Accepted) return true;
        var replies = new List<Move>();
        MoveGenerator.GenerateLegal(after, replies);
        return replies.Any(r => r.IsCapture && r.To == move.To);
    }

    [Fact]
    public void Battle_start_gives_the_inventory_consumables_as_white_charges()
    {
        var session = RunSession.Start(3, Definition(Holding(Bottle, null)));
        Assert.True(session.Execute(Enter).Accepted);
        Assert.Equal(1, Charges(session.State, Side.White));
        Assert.Equal(0, Charges(session.State, Side.Black));
    }

    [Fact]
    public void Two_slots_of_one_kind_give_two_charges()
    {
        var session = RunSession.Start(3, Definition(Holding(Bottle, Bottle)));
        Assert.True(session.Execute(Enter).Accepted);
        Assert.Equal(2, Charges(session.State, Side.White));
    }

    [Fact]
    public void No_consumables_means_none_in_play()
    {
        var session = RunSession.Start(3, Definition(Holding(null, null)));
        Assert.True(session.Execute(Enter).Accepted);
        Assert.DoesNotContain(Board(session.State).Globals, g => g.Def is ConsumableDef);
    }

    [Fact]
    public void Using_a_consumable_empties_its_slot_immediately()
    {
        var session = RunSession.Start(3, Definition(Holding(Bottle, null)));
        Assert.True(session.Execute(Enter).Accepted);
        int square = BottleSquare(session.State);
        var result = session.Execute(Use(square));
        Assert.True(result.Accepted, result.Reason);
        var state = session.State;
        Assert.Equal(new string?[] { null, null }, Inventory(state).Consumables);
        Assert.Equal(Side.White, Board(state).SideToMove);
        Assert.Equal(StandardPieces.Pawn, Board(state).PieceAt(square)?.Def);
        Assert.Equal(Side.White, Board(state).PieceAt(square)?.Side);
        Assert.Equal(0, Charges(state, Side.White));
    }

    [Fact]
    public void Using_two_of_two_empties_one_slot_at_a_time()
    {
        var session = RunSession.Start(3, Definition(Holding(Bottle, Bottle)));
        Assert.True(session.Execute(Enter).Accepted);
        Assert.True(session.Execute(Use(BottleSquare(session.State))).Accepted);
        Assert.Equal(new string?[] { null, Bottle }, Inventory(session.State).Consumables);
        Assert.Equal(1, Charges(session.State, Side.White));
        Assert.True(session.Execute(Use(BottleSquare(session.State))).Accepted);
        Assert.Equal(new string?[] { null, null }, Inventory(session.State).Consumables);
    }

    [Fact]
    public void Unknown_or_spent_consumable_is_rejected()
    {
        var session = RunSession.Start(3, Definition(Holding(Bottle, null)));
        Assert.True(session.Execute(Enter).Accepted);
        int square = BottleSquare(session.State);
        Assert.False(session.Execute(Use(square, "fortify-potion")).Accepted);
        Assert.False(session.Execute(Use(square, "no-such-thing")).Accepted);
        Assert.True(session.Execute(Use(square)).Accepted);
        Assert.False(session.Execute(Use(BottleSquare(session.State))).Accepted);
    }

    [Fact]
    public void A_plain_move_request_never_plays_a_consumable()
    {
        var session = RunSession.Start(3, Definition(Holding(Bottle, null)));
        Assert.True(session.Execute(Enter).Accepted);
        int square = BottleSquare(session.State);
        Assert.False(session.Execute(RunCommand.Create("battle.move", new BattleMove(-1, square), "battle")).Accepted);
        Assert.Equal(1, Charges(session.State, Side.White));
    }

    [Fact]
    public void Undo_stops_at_a_consumable_use_and_the_run_replays_exactly()
    {
        int square = -1;
        GameStateSnapshot? afterBottle = null;
        EncounterContractHarness.Verify(5, Definition(Holding(Bottle, null)), new[]
        {
            new Step(Enter),
            new Step(state => QuietMove(state)),
            new Step(state => Use(square = BottleSquare(state)), Verify: state =>
            {
                Assert.Equal(new string?[] { null, null }, Inventory(state).Consumables);
                afterBottle = Battle(state).Position;
            }),
            // Undo can't take the bottle back, nor the move before it.
            new Step(RunCommand.Create("battle.undo", new { }, "battle"), Accepted: false),
            new Step(state => QuietMove(state)),
            new Step(RunCommand.Create("battle.undo", new { }, "battle"), Verify: state =>
            {
                Assert.Equal(RunJson.Hash(afterBottle!), RunJson.Hash(Battle(state).Position));
                Assert.Equal(StandardPieces.Pawn, Board(state).PieceAt(square)?.Def);
                Assert.Equal(new string?[] { null, null }, Inventory(state).Consumables);
            }),
            new Step(RunCommand.Create("battle.undo", new { }, "battle"), Accepted: false),
        });
    }

    /// <summary>The piece case beside the board reads the formation from the first undo position: a bottle used mid-game
    /// must stop undo without losing it.</summary>
    [Fact]
    public void A_mid_game_bottle_keeps_the_formation_as_the_first_undo_position()
    {
        var session = RunSession.Start(5, Definition(Holding(Bottle, null)));
        Assert.True(session.Execute(Enter).Accepted);
        string formation = RunJson.Hash(Battle(session.State).Position);
        Assert.True(session.Execute(QuietMove(session.State)).Accepted);
        Assert.True(session.Execute(Use(BottleSquare(session.State))).Accepted);
        Assert.False(session.Execute(RunCommand.Create("battle.undo", new { }, "battle")).Accepted);
        Assert.True(session.Execute(QuietMove(session.State)).Accepted);
        Assert.Equal(formation, RunJson.Hash(Battle(session.State).UndoPositions[0]));
        Assert.True(session.Execute(RunCommand.Create("battle.undo", new { }, "battle")).Accepted);
        Assert.False(session.Execute(RunCommand.Create("battle.undo", new { }, "battle")).Accepted);
        Assert.Equal(formation, RunJson.Hash(Battle(session.State).UndoPositions[0]));
    }

    private static RunDefinition GateDefinition(RunInventory player)
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        var map = RunJson.Read<RunDefinition>(File.ReadAllText(Path.Combine(dir, "run", "prototype.json")));
        var gate = map.Encounters.Single(e => e.Kind == "town_gate");
        // One guard pawn left on c3; your knight (b1) can take it, which starts the second game.
        var parameters = RunJson.Decode<BattleParameters>(gate.Parameters) with { Fen = "6/6/3K2/2p3/PP4/1N4 w - - 0 1" };
        return new RunDefinition { Width = 3, Height = 3, StartX = 0, Inventory = player.ToPayload(),
            Encounters = new() { gate with { X = 1, Y = 1, Parameters = RunJson.Data(parameters) } } };
    }

    [Fact]
    public void Game_two_gets_only_what_is_left()
    {
        const string id = "town-gate";
        const int b1 = 1, c3 = 14, f1 = 5;
        EncounterContractHarness.Verify(1, GateDefinition(Holding(Bottle, Bottle)), new[]
        {
            new Step(Enter, Verify: state => Assert.Equal(2, Charges(state, Side.White))),
            new Step(Use(f1, encounter: id), Verify: state => Assert.Equal(new string?[] { null, Bottle }, Inventory(state).Consumables)),
            new Step(RunCommand.Create("battle.move", new BattleMove(b1, c3), id), Verify: state =>
            {
                Assert.Equal(1, Battle(state).Stage);
                Assert.Equal(1, Charges(state, Side.White));
                Assert.Equal(new string?[] { null, Bottle }, Inventory(state).Consumables);
            }),
            new Step(RunCommand.Create("battle.undo", new { }, id), Accepted: false),
        });
    }
}
