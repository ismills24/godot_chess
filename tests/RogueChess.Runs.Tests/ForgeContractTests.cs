using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Core;
using RogueChess.Engine.Rules;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

public class ForgeContractTests
{
    private static BattleState Battle(RunState state) => state.Encounters.Single().Data.As<BattleState>("battle");
    private static RunCommand Command(string type) => RunCommand.Create(type, new { }, "forge");
    private static GameState Board(RunState state)
    {
        var catalog = ContentLibrary.CreateCatalog();
        var encounter = state.Encounters.Single();
        BattleHandler.CreateBoardEffects(catalog, RunJson.Decode<BattleParameters>(encounter.Definition.Parameters));
        return GameState.Restore(Battle(state).Position, catalog);
    }
    private static List<int> Hot(GameState board)
        => Enumerable.Range(0, board.Area).Where(sq => board.TileAt(sq).Def.Id == "red-hot").ToList();

    private static RunCommand LegalMove(RunState state)
    {
        var board = Board(state);
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(board, moves);
        // Never the piece on the red-hot square, nor onto it: the piece there is left to the hammer.
        var hot = Hot(board);
        var move = moves.First(m => !hot.Contains(m.From) && !hot.Contains(m.To));
        return RunCommand.Create("battle.move", new BattleMove(move.From, move.To, move.Promotion), "forge");
    }

    /// <summary>The map's forge (run/prototype.json, kind "forge"), alone on a 3x3 map one step away.</summary>
    private static RunDefinition Forge()
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        var map = RunJson.Read<RunDefinition>(File.ReadAllText(Path.Combine(dir, "run", "prototype.json")));
        var forge = map.Encounters.Single(e => e.Kind == "forge");
        Assert.Equal("forge", forge.Id);
        return new RunDefinition { Width = 3, Height = 3, StartX = 0, Encounters = new() { forge with { X = 1, Y = 1 } } };
    }

    [Theory]
    [InlineData(1UL)]
    [InlineData(42UL)]
    public void Forge_is_an_ordinary_battle_with_save_replay_undo_and_leave(ulong seed)
    {
        var definition = Forge();
        var parameters = RunJson.Decode<BattleParameters>(definition.Encounters.Single().Parameters);
        var effect = Assert.Single(parameters.BoardEffects!);
        Assert.Equal("ForgeHammer", effect.GetProperty("effect").GetProperty("type").GetString());
        Assert.Equal(0, parameters.Ai.TimeBudgetMs);
        Assert.Equal(new[] { "armored" }, parameters.Enemy.StartingAbilities);
        // The piece the smith heated before your 2nd turn, which the moves below leave where it stands.
        int markedId = -1;
        void Marked(RunState state)
        {
            // Your 2nd turn starts with one red-hot square, under one of your pieces, never the king.
            var board = Board(state);
            Assert.Equal(Side.White, board.SideToMove);
            int hot = Assert.Single(Hot(board));
            var piece = board.PieceAt(hot)!;
            Assert.Equal(Side.White, piece.Side);
            Assert.False(piece.Def.IsRoyal);
            markedId = piece.Id;
        }
        EncounterContractHarness.Verify(seed, definition, new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(1, 1)), Verify: state =>
            {
                // The smith's army: king, rook, four pawns, two of them armored with one point each.
                var board = Board(state);
                var black = Enumerable.Range(0, board.Area).Select(sq => board.PieceAt(sq)).OfType<Piece>()
                    .Where(p => p.Side == Side.Black).ToList();
                Assert.Equal(6, black.Count);
                Assert.Equal(4, black.Count(p => p.Def.Id == "pawn"));
                Assert.Equal(1, black.Count(p => p.Def.Id == "rook"));
                Assert.Equal(1, black.Count(p => p.Def.IsRoyal));
                var armored = black.Where(p => p.HasAbility(ArmoredAbility.Instance)).ToList();
                Assert.Equal(2, armored.Count);
                Assert.All(armored, p => Assert.Equal("pawn", p.Def.Id));
                Assert.All(armored, p => Assert.Equal(1, p.GetAbility(ArmoredAbility.Instance)!.Var(ArmoredAbility.PointsVar)));
            }),
            new Step(Command("battle.undo"), Accepted: false),
            new Step(RunCommand.Create("battle.move", new BattleMove(-1, -1), "forge"), Accepted: false),
            new Step(LegalMove, Verify: state =>
            {
                Assert.Equal(Side.White, Battle(state).Position.SideToMove);
                Assert.Equal(2, Battle(state).Position.History.Length);
                Marked(state);
            }),
            new Step(Command("battle.undo"), Verify: state =>
            {
                Assert.Empty(Battle(state).Position.History);
                Assert.Equal(1, state.UndosUsed);
                // The undo takes the mark back with the turn.
                Assert.Empty(Hot(Board(state)));
            }),
            new Step(LegalMove, Verify: Marked),
            new Step(LegalMove, Verify: state =>
            {
                // Your turn ended with the piece still on the square: the hammer took it, and the square cooled.
                var board = Board(state);
                Assert.Empty(Hot(board));
                Assert.False(board.GetPiece(markedId)?.IsOnBoard ?? false, "the hammer missed the piece left on the red-hot square");
            }),
            new Step(LegalMove, Verify: state => Assert.Empty(Hot(Board(state)))),
            new Step(Command("battle.resign"), Verify: state =>
            {
                Assert.Equal("enemy", state.Encounters.Single().Outcome);
                Assert.Equal(RunPhase.Ended, state.Phase);
            }),
            new Step(Command("battle.undo"), Accepted: false),
        });
    }
}
