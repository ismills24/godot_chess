using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Rules;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>The town gate: a king race against kingless guards, then a second game with what you have left.</summary>
public class TownGateContractTests
{
    private static BattleState Battle(RunState state) => state.Encounters.Single().Data.As<BattleState>("battle");
    private static GameState Board(RunState state)
    {
        var catalog = ContentLibrary.CreateCatalog();
        var encounter = state.Encounters.Single();
        var parameters = RunJson.Decode<BattleParameters>(encounter.Definition.Parameters);
        BattleHandler.CreateBoardEffects(catalog, parameters.Stage(Battle(state).Stage));
        return GameState.Restore(Battle(state).Position, catalog);
    }
    private static RunCommand Move(string id, int from, int to) => RunCommand.Create("battle.move", new BattleMove(from, to), id);
    private static RunCommand Command(string id, string type) => RunCommand.Create(type, new { }, id);

    private static RunCommand LegalMove(RunState state)
    {
        var board = Board(state);
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(board, moves);
        var move = moves.OrderBy(m => m.IsCapture ? 1 : 0).First();
        return RunCommand.Create("battle.move", new BattleMove(move.From, move.To, move.Promotion), state.Encounters.Single().Definition.Id);
    }

    private static RunDefinition Map()
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        return RunJson.Read<RunDefinition>(File.ReadAllText(Path.Combine(dir, "run", "prototype.json")));
    }

    /// <summary>The map's gate with game 1 set up by FEN: your king (d5) one step from the gate (d6), a knight and two
    /// pawns with it, and two kingless guard knights far off.</summary>
    private static RunDefinition GateOneStepAway()
    {
        var gate = Map().Encounters.Single(e => e.Kind == "town_gate");
        var parameters = RunJson.Decode<BattleParameters>(gate.Parameters) with
            { Fen = "n4n/3K2/6/6/PP4/1N4 w - - 0 1" };
        return new RunDefinition { Width = 3, Height = 3, StartX = 0,
            Encounters = new() { gate with { X = 1, Y = 1, Parameters = RunJson.Data(parameters) } } };
    }

    /// <summary>Game 1 is on the scene's plain wood board; game 2 asks for the gilded one (presentation only), and a
    /// battle that names no board style leaves it out of its JSON.</summary>
    [Fact]
    public void The_second_game_is_played_on_the_gilded_board()
    {
        var parameters = RunJson.Decode<BattleParameters>(Map().Encounters.Single(e => e.Kind == "town_gate").Parameters);
        Assert.Null(parameters.Stage(0).BoardStyle);
        Assert.Equal("gilded_wood", parameters.Stage(1).BoardStyle);
        Assert.DoesNotContain("boardStyle", RunJson.Data(parameters.Stage(0) with { Next = null }).GetRawText(), StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void The_map_gate_is_a_king_race_against_two_knights_and_three_pawns_then_a_rook_a_knight_and_four_pawns()
    {
        var gate = Map().Encounters.Single(e => e.Kind == "town_gate");
        var definition = new RunDefinition { Width = 3, Height = 3, StartX = 0, Encounters = new() { gate with { X = 1, Y = 1 } } };
        var session = RunSession.Start(7, definition);
        Assert.True(session.Execute(RunCommand.Create("world.move", new WorldMove(1, 1))).Accepted);
        var board = Board(session.State);
        var black = board.PiecesOnBoard(Side.Black).ToList();
        Assert.DoesNotContain(black, p => p.Def.IsRoyal);
        Assert.Equal(2, black.Count(p => p.Def.Id == "knight"));
        Assert.Equal(3, black.Count(p => p.Def.Id == "pawn"));
        Assert.Equal(5, black.Count);
        Assert.Contains(board.PiecesOnBoard(Side.White), p => p.Def.IsRoyal);
        Assert.Equal(new[] { "c6", "d6" }, Enumerable.Range(0, board.Area).Where(sq => board.TileAt(sq).Def == GoalTile.Instance)
            .Select(sq => $"{(char)('a' + board.FileOf(sq))}{board.RankOf(sq) + 1}"));
        Assert.Equal(GameOutcome.Ongoing, board.Rules.Evaluate(board));

        var next = RunJson.Decode<BattleParameters>(gate.Parameters).Next!;
        Assert.Equal(new[] { "rook", "knight" }, next.Enemy.RequiredPieces);
        Assert.Equal(12, next.Enemy.PieceValue);
        Assert.Equal(4, next.Enemy.MinimumPawns);
        Assert.True(next.Enemy.HasKing);
    }

    [Theory]
    [InlineData(1UL)]
    [InlineData(42UL)]
    public void Reaching_the_gate_starts_the_second_game_with_your_surviving_pieces(ulong seed)
    {
        const string id = "town-gate";
        var definition = GateOneStepAway();
        Assert.Equal(id, definition.Encounters.Single().Id);
        // Squares are rank * 6 + file: d5 = 4 * 6 + 3, d6 = 5 * 6 + 3.
        const int d5 = 27, d6 = 33;
        EncounterContractHarness.Verify(seed, definition, new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(1, 1)), Verify: state =>
            {
                Assert.Equal(0, Battle(state).Stage);
                Assert.DoesNotContain(Board(state).PiecesOnBoard(Side.Black), p => p.Def.IsRoyal);
            }),
            new Step(Command(id, "battle.undo"), Accepted: false),
            // Your king steps onto the gate (d5 -> d6): game 1 is won at once, and game 2 begins.
            new Step(Move(id, d5, d6), Verify: state =>
            {
                Assert.NotEqual(EncounterStatus.Completed, state.Encounters.Single().Status);
                Assert.Equal(1, Battle(state).Stage);
                Assert.Empty(Battle(state).UndoPositions);
                var board = Board(state);
                Assert.Equal(Side.White, board.SideToMove);
                Assert.Equal(0, board.Ply);
                // You keep exactly what you had: the king, the knight and two pawns.
                var white = board.PiecesOnBoard(Side.White).Select(p => p.Def.Id).OrderBy(x => x).ToArray();
                Assert.Equal(new[] { "king", "knight", "pawn", "pawn" }, white);
                // The captain's army: king, rook, knight, four pawns; reinforcements are on, the gate is gone.
                var black = board.PiecesOnBoard(Side.Black).ToList();
                Assert.Single(black, p => p.Def.IsRoyal);
                Assert.Single(black, p => p.Def.Id == "rook");
                Assert.Single(black, p => p.Def.Id == "knight");
                Assert.Equal(4, black.Count(p => p.Def.Id == "pawn"));
                Assert.Contains(board.Globals, g => g.Def is BoardEffectDef { Effect: ReinforcementsEffect });
                Assert.DoesNotContain(board.Globals, g => g.Def is BoardEffectDef { Effect: RoyalGoalEffect });
                Assert.All(Enumerable.Range(0, board.Area), sq => Assert.NotEqual(GoalTile.Instance, board.TileAt(sq).Def));
            }),
            // Undo can't take you back through the gate.
            new Step(Command(id, "battle.undo"), Accepted: false),
            new Step(LegalMove, Verify: state => Assert.Equal(1, Battle(state).Stage)),
            new Step(Command(id, "battle.undo"), Verify: state =>
            {
                Assert.Equal(1, Battle(state).Stage);
                Assert.Equal(0, Board(state).Ply);
            }),
            new Step(LegalMove),
            new Step(Command(id, "battle.resign"), Verify: state =>
            {
                Assert.Equal("enemy", state.Encounters.Single().Outcome);
                Assert.Equal(RunPhase.Ended, state.Phase);
            }),
        });
    }

    [Theory]
    [InlineData(1UL)]
    [InlineData(42UL)]
    public void Taking_the_last_guard_also_starts_the_second_game(ulong seed)
    {
        const string id = "town-gate";
        var gate = Map().Encounters.Single(e => e.Kind == "town_gate");
        // One guard pawn left on c3; your king (d4) is nowhere near the gate, your knight (b1) can take it.
        var parameters = RunJson.Decode<BattleParameters>(gate.Parameters) with { Fen = "6/6/3K2/2p3/PP4/1N4 w - - 0 1" };
        var definition = new RunDefinition { Width = 3, Height = 3, StartX = 0,
            Encounters = new() { gate with { X = 1, Y = 1, Parameters = RunJson.Data(parameters) } } };
        const int b1 = 1, c3 = 14;
        EncounterContractHarness.Verify(seed, definition, new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(1, 1)), Verify: state => Assert.Equal(0, Battle(state).Stage)),
            new Step(Move(id, b1, c3), Verify: state =>
            {
                Assert.NotEqual(EncounterStatus.Completed, state.Encounters.Single().Status);
                Assert.Equal(1, Battle(state).Stage);
                var board = Board(state);
                Assert.Equal(new[] { "king", "knight", "pawn", "pawn" },
                    board.PiecesOnBoard(Side.White).Select(p => p.Def.Id).OrderBy(x => x).ToArray());
                Assert.Single(board.PiecesOnBoard(Side.Black), p => p.Def.IsRoyal);
            }),
            // Undo can't bring the guards back.
            new Step(Command(id, "battle.undo"), Accepted: false),
        });
    }
}
