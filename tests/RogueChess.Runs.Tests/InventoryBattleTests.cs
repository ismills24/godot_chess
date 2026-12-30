using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Engine.Rules;
using RogueChess.Runs;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>Every generated battle places the player's army from the run's inventory, on first entry.</summary>
public class InventoryBattleTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static RunDefinition Prototype()
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        return RunJson.Read<RunDefinition>(File.ReadAllText(Path.Combine(dir, "run", "prototype.json")));
    }

    // The prototype starts at (2,0); the inn (bartender) is at (2,1) and (1,0) is free for the test's rearranging stop.
    private const string Inn = "hanging-pawn";
    private static RunCommand Walk(int x, int y) => RunCommand.Create("world.move", new WorldMove(x, y));
    private static RunCommand Command(string type, object? parameters = null) => RunCommand.Create(type, parameters ?? new { }, Inn);

    private static GameState Board(RunState state, string id = Inn)
    {
        var catalog = ContentLibrary.CreateCatalog();
        var encounter = state.Encounters.Single(e => e.Definition.Id == id);
        var battle = encounter.Data.As<BattleState>("battle");
        BattleHandler.RegisterBoardEffects(catalog, RunJson.Decode<BattleParameters>(encounter.Definition.Parameters));
        return GameState.Restore(battle.Position, catalog);
    }
    private static BattleState Battle(RunState state) => state.Encounters.Single(e => e.Definition.Id == Inn).Data.As<BattleState>("battle");

    /// <summary>White's pieces as (piece id, file, rank), sorted.</summary>
    private static List<(string, int, int)> White(GameState board) => board.PiecesOnBoard(Side.White)
        .Select(p => (p.Def.Id, board.FileOf(p.Square), board.RankOf(p.Square))).OrderBy(t => t).ToList();
    /// <summary>The formation of <paramref name="inventory"/> on a 6-wide board (file = col, as (6-5)/2 = 0).</summary>
    private static List<(string, int, int)> Formation(RunInventory inventory) => inventory.Pieces
        .Select(p => (p.Piece, p.Col, p.Row)).OrderBy(t => t).ToList();
    private static int KingFile(GameState board) => board.FileOf(board.PiecesOnBoard(Side.White).Single(p => p.Def.IsRoyal).Square);

    /// <summary>The default case with the king and queen swapped: the king on col 3.</summary>
    private static RunInventory Swapped() => RunInventory.Default() with
    {
        Pieces = RunInventory.Default().Pieces.Select(p => p.Piece switch
        {
            "king" => p with { Col = 3 }, "queen" => p with { Col = 2 }, _ => p,
        }).ToList(),
    };

    /// <summary>Test-only seam until <c>inventory.arrange</c> exists: walking onto this stop rewrites the inventory
    /// and leaves, as rearranging on the map will.</summary>
    private sealed class ArrangeStop : IEncounterHandler
    {
        public string Version => "test-arrange-v1";
        public EncounterDefinition Resolve(EncounterDefinition definition) => definition;
        public StatePayload Generate(EncounterDefinition definition, ulong seed) => StatePayload.From("arrange", new { });
        public void Enter(EncounterContext context)
        {
            context.State.Inventory = RunJson.Decode<RunInventory>(context.Encounter.Definition.Parameters).ToPayload();
            context.Complete(EncounterContext.Left);
        }
        public void Execute(EncounterContext context, RunCommand command) => throw new CommandRejectedException("Nothing to do here.");
    }

    /// <summary>Test-only seam: the inn's battle, plus <c>test.arrange</c> (rewrite the inventory mid-fight) and
    /// <c>test.win</c> (end the fight won, so a rematch can be played).</summary>
    private sealed class SeamBattle : IEncounterHandler
    {
        private readonly BattleHandler _inner = new(requireInnBoard: true);
        public string Version => _inner.Version;
        public EncounterDefinition Resolve(EncounterDefinition definition) => _inner.Resolve(definition);
        public StatePayload Generate(EncounterDefinition definition, ulong seed) => _inner.Generate(definition, seed);
        public EncounterDefinition Rematch(EncounterDefinition definition, int round) => _inner.Rematch(definition, round);
        public void Enter(EncounterContext context) => _inner.Enter(context);
        public void Execute(EncounterContext context, RunCommand command)
        {
            if (command.Type == "test.arrange") context.State.Inventory = RunJson.Decode<RunInventory>(command.Parameters).ToPayload();
            else if (command.Type == "test.win") context.Complete("player");
            else _inner.Execute(context, command);
        }
    }

    private static EncounterRegistry Registry()
    {
        var registry = new EncounterRegistry().Register("bartender", new SeamBattle()).Register("arrange", new ArrangeStop());
        foreach (var kind in Prototype().Encounters.Select(e => e.Kind).Distinct().Where(k => k != "bartender"))
            registry.Register(kind, EncounterRegistry.CreateDefault().Get(kind));
        return registry;
    }

    private static RunDefinition WithArrangeStop(RunInventory inventory)
    {
        var definition = Prototype();
        return definition with { Encounters = definition.Encounters.Append(new EncounterDefinition
            { Id = "arrange", Kind = "arrange", X = 1, Y = 0, Parameters = RunJson.Data(inventory) }).ToList() };
    }

    private static RunCommand QuietMove(RunState state)
    {
        var board = Board(state);
        var legal = new List<Move>();
        MoveGenerator.GenerateLegal(board, legal);
        var move = legal.First(m => !m.IsFreeAction && !m.IsCapture && board.PieceAt(m.From)!.Def.IsPawn);
        return Command("battle.move", new BattleMove(move.From, move.To, move.Promotion));
    }

    [Fact]
    public void First_fight_uses_inventory_layout()
    {
        var session = RunSession.Start(5, Prototype());
        Assert.True(session.Execute(Walk(2, 1)).Accepted);
        var board = Board(session.State);
        Assert.Equal(6, board.Width);
        Assert.Equal(Formation(RunInventory.Default()), White(board));
        Assert.Equal(2, KingFile(board));
        Assert.Equal(0, board.RankOf(board.PiecesOnBoard(Side.White).Single(p => p.Def.IsRoyal).Square));
        Assert.True(Battle(session.State).Started);
        // The enemy never stands on the player's two ranks.
        Assert.All(board.PiecesOnBoard(Side.Black), p => Assert.True(board.RankOf(p.Square) >= 2));
    }

    [Fact]
    public void Generated_battles_wait_for_the_player_and_fen_battles_are_ready()
    {
        var session = RunSession.Start(5, Prototype());
        var battle = Battle(session.State);
        Assert.False(battle.Started);
        Assert.Empty(Board(session.State).PiecesOnBoard(Side.White));
        Assert.DoesNotContain("started", RunJson.Write(battle), StringComparison.OrdinalIgnoreCase);
        // An authored FEN is a fixed puzzle: its own white side, ready at generation.
        var fen = new EncounterDefinition { Id = "puzzle", Kind = "battle",
            Parameters = RunJson.Data(new BattleParameters { Fen = RogueChess.Engine.Notation.Fen.StartPosition, StandardRules = true }) };
        Assert.True(new BattleHandler().Generate(fen, 1).As<BattleState>("battle").Started);
    }

    [Theory]
    [InlineData(4, 6)]
    [InlineData(6, 2)]
    public void A_generated_battle_too_small_for_the_case_is_refused(int width, int height)
    {
        var definition = new RunDefinition { StartX = 0, Encounters = new() { new() { Id = "small", Kind = "battle", X = 1, Y = 1,
            Parameters = RunJson.Data(new BattleParameters { Width = width, Height = height }) } } };
        Assert.Throws<FormatException>(() => RunSession.Start(1, definition));
    }

    [Fact]
    public void Rearranged_layout_is_used_by_pre_generated_encounter()
    {
        var session = RunSession.Start(5, WithArrangeStop(Swapped()), Registry());
        Assert.True(session.Execute(Walk(1, 0)).Accepted);
        Assert.Equal(Swapped(), RunInventory.Read(session.State.Inventory));
        Assert.True(session.Execute(Walk(2, 1)).Accepted);
        var board = Board(session.State);
        Assert.Equal(3, KingFile(board));
        Assert.Equal(Formation(Swapped()), White(board));
    }

    [Fact]
    public void Rematch_uses_current_layout_and_running_fight_is_frozen()
    {
        var session = RunSession.Start(5, Prototype(), Registry());
        Assert.True(session.Execute(Walk(2, 1)).Accepted);
        Assert.Equal(2, KingFile(Board(session.State)));
        // The case changes mid-fight: the fight in progress keeps its pieces where they are.
        Assert.True(session.Execute(Command("test.arrange", Swapped())).Accepted);
        Assert.Equal(2, KingFile(Board(session.State)));
        Assert.True(session.Execute(QuietMove(session.State)).Accepted);
        Assert.Equal(2, KingFile(Board(session.State)));
        // A rematch is a fresh battle, placed from the case as it is now.
        Assert.True(session.Execute(Command("test.win")).Accepted);
        Assert.True(session.Execute(Walk(2, 0)).Accepted);
        Assert.True(session.Execute(Walk(2, 1)).Accepted);
        Assert.Equal(1, session.State.Encounters.Single(e => e.Definition.Id == Inn).Rematches);
        Assert.Equal(Formation(Swapped()), White(Board(session.State)));
    }

    [Fact]
    public void Undo_never_returns_to_empty_board()
    {
        var session = RunSession.Start(5, Prototype());
        Assert.True(session.Execute(Walk(2, 1)).Accepted);
        Assert.Empty(Battle(session.State).UndoPositions);
        Assert.False(session.Execute(Command("battle.undo")).Accepted);
        Assert.True(session.Execute(QuietMove(session.State)).Accepted);
        Assert.True(session.Execute(Command("battle.undo")).Accepted);
        Assert.Equal(10, Board(session.State).PiecesOnBoard(Side.White).Count());
        Assert.Equal(Formation(RunInventory.Default()), White(Board(session.State)));
        Assert.False(session.Execute(Command("battle.undo")).Accepted);
    }

    [Fact]
    public void Inventory_unchanged_after_losing_pieces()
    {
        var session = RunSession.Start(5, Prototype());
        Assert.True(session.Execute(Walk(2, 1)).Accepted);
        // Walk pieces forward until the enemy takes some, then give up the fight.
        for (int turn = 0; turn < 60 && Board(session.State).PiecesOnBoard(Side.White).Count() >= 9
            && session.State.ActiveEncounterId == Inn; turn++)
        {
            var board = Board(session.State);
            var legal = new List<Move>();
            MoveGenerator.GenerateLegal(board, legal);
            var move = legal.Where(m => !m.IsFreeAction && !board.PieceAt(m.From)!.Def.IsRoyal)
                .OrderByDescending(m => board.RankOf(m.To)).ThenBy(m => m.From).ThenBy(m => m.To).First();
            Assert.True(session.Execute(Command("battle.move", new BattleMove(move.From, move.To, move.Promotion))).Accepted);
        }
        Assert.True(Board(session.State).PiecesOnBoard(Side.White).Count() < 10, "The test expected the enemy to take a piece.");
        if (session.State.ActiveEncounterId == Inn) Assert.True(session.Execute(Command("battle.resign")).Accepted);
        var inventory = RunInventory.Read(session.State.Inventory);
        Assert.Equal(10, inventory.Pieces.Count);
        Assert.Equal(RunInventory.Default(), inventory);
    }

    [Theory]
    [InlineData(0UL)]
    [InlineData(31UL)]
    public void Placing_from_the_inventory_obeys_the_replay_contract(ulong seed)
    {
        EncounterContractHarness.Verify(seed, WithArrangeStop(Swapped()), new[]
        {
            new Step(Walk(1, 0), Verify: s => Assert.Equal(Swapped(), RunInventory.Read(s.Inventory))),
            new Step(Command("battle.undo"), Accepted: false),
            new Step(Walk(2, 1), Verify: s =>
            {
                Assert.True(Battle(s).Started);
                Assert.Equal(Formation(Swapped()), White(Board(s)));
            }),
            new Step(Command("battle.undo"), Accepted: false),
            new Step(QuietMove, DecisionMilliseconds: 40),
            new Step(Command("battle.undo"), Verify: s => Assert.Equal(Formation(Swapped()), White(Board(s)))),
            new Step(Command("battle.resign"), Verify: s => Assert.Equal(10, RunInventory.Read(s.Inventory).Pieces.Count)),
        }, Registry);
    }
}
