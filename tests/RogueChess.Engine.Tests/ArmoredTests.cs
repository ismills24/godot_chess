using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Core;
using RogueChess.Engine.Encounters;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>Armored: each armor point cancels one death, then the armor breaks.</summary>
public class ArmoredTests
{
    private static GameState Rogue(string fen) => Fen.Parse(fen, RuleSet.Rogue);
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece? At(GameState s, string name) => s.PieceAt(Sq(s, name));
    private static Piece Must(GameState s, string name) => At(s, name) ?? throw new InvalidOperationException($"no piece on {name}");
    private static int? Points(Piece p) => p.GetAbility(ArmoredAbility.Instance)?.Var(ArmoredAbility.PointsVar);

    private static void Grant(GameState s, string square, AbilityDef ability, params int[] vars)
    {
        s.GrantAbility(Must(s, square), ability, vars);
        s.ClearHistory();
    }

    private sealed class Line
    {
        private readonly GameState _s;
        private readonly Stack<(int Mark, string Dump, ulong Hash)> _before = new();

        public Line(GameState s) => _s = s;

        public TurnResult Play(string move)
        {
            var m = MoveText.FindLegal(_s, move) ?? throw new InvalidOperationException($"{move} is not legal:\n{_s.Dump()}");
            _before.Push((_s.UndoDepth, _s.Dump(), _s.Hash));
            var result = Game.PlayTurn(_s, m, new ResolveOptions(Trace: true));
            Assert.True(result.Accepted, result.RejectReason);
            Assert.Equal(_s.ComputeHashFromScratch(), _s.Hash);
            return result;
        }

        public void UnwindAll()
        {
            while (_before.Count > 0)
            {
                var (mark, dump, hash) = _before.Pop();
                _s.UndoTo(mark);
                Assert.Equal(hash, _s.Hash);
                Assert.Equal(dump, _s.Dump());
            }
        }
    }

    [Fact]
    public void One_point_blocks_a_capture_breaks_and_the_attacker_stays_put()
    {
        var s = Rogue("4k3/8/8/p7/8/8/8/R3K3 w - - 0 1");
        Grant(s, "a5", ArmoredAbility.Instance);
        var pawn = Must(s, "a5");
        var line = new Line(s);

        line.Play("a1a5");

        Assert.Same(pawn, At(s, "a5"));
        Assert.Null(Points(pawn)); // broken: the ability is gone
        Assert.Equal("rook", Must(s, "a1").Def.Id);
        line.UnwindAll();
        Assert.Equal(1, Points(pawn));
    }

    [Fact]
    public void Each_point_blocks_one_capture_then_the_piece_can_be_taken()
    {
        var s = Rogue("4k3/8/8/p7/8/8/8/R3K3 w - - 0 1");
        Grant(s, "a5", ArmoredAbility.Instance, 2);
        var pawn = Must(s, "a5");
        var line = new Line(s);

        line.Play("a1a5");
        Assert.Equal(1, Points(pawn));
        line.Play("e8d8");
        line.Play("a1a5");
        Assert.Same(pawn, At(s, "a5"));
        Assert.Null(Points(pawn));
        line.Play("d8e8");
        line.Play("a1a5");
        Assert.False(pawn.IsOnBoard);
        Assert.Equal("rook", Must(s, "a5").Def.Id);
        line.UnwindAll();
    }

    [Fact]
    public void Armor_puts_out_the_fire_it_saved_the_piece_from()
    {
        var s = Rogue("4k3/8/8/8/8/8/P7/4K3 w - - 0 1");
        Grant(s, "a2", OnFireAbility.Instance, 1);
        Grant(s, "a2", ArmoredAbility.Instance);
        var pawn = Must(s, "a2");
        var line = new Line(s);

        line.Play("a2a3"); // the fire runs out at this turn's end: the armor takes it
        Assert.True(pawn.IsOnBoard);
        Assert.False(pawn.HasAbility(OnFireAbility.Instance));
        Assert.False(pawn.HasAbility(ArmoredAbility.Instance));
        line.Play("e8d8");
        line.Play("a3a4");
        Assert.Same(pawn, At(s, "a4"));
        line.UnwindAll();
    }

    [Fact]
    public void Armor_blocks_an_explosion()
    {
        var s = Rogue("4k3/8/8/8/1b6/p7/8/1R2K3 w - - 0 1");
        Grant(s, "b4", ExplodingAbility.Instance);
        Grant(s, "a3", ArmoredAbility.Instance);
        var pawn = Must(s, "a3");
        var line = new Line(s);

        line.Play("b1b4");

        Assert.Null(At(s, "b4"));
        Assert.Same(pawn, At(s, "a3"));
        Assert.False(pawn.HasAbility(ArmoredAbility.Instance));
        line.UnwindAll();
    }

    [Fact]
    public void A_starting_ability_takes_its_configured_vars()
    {
        var catalog = ContentLibrary.CreateCatalog();
        var spec = new ArmySpec
        {
            PieceValue = 9, MinimumPawns = 4, Pieces = new[] { "pawn", "rook" }, RequiredPieces = new[] { "rook" },
            StartingAbilities = new[] { "armored" }, StartingAbilityPieces = new[] { "pawn" }, StartingAbilityCount = 2,
            RandomStartingAbilityCarrier = true, StartingAbilityVars = new[] { 3 },
        };
        var army = EncounterGenerator.GenerateArmy(spec, catalog, 42);
        var white = EncounterGenerator.GenerateArmy(new ArmySpec { PieceValue = 4, MinimumPawns = 4 }, catalog, 7);

        Assert.Equal(4, army.Count(p => p.Def.Id == "pawn"));
        Assert.Equal(1, army.Count(p => p.Def.Id == "rook"));
        Assert.Equal(1, army.Count(p => p.Def.IsRoyal));
        Assert.Equal(6, army.Count);
        Assert.Equal(2, army.Count(p => p.Def.Id == "pawn" && p.Abilities.Contains(ArmoredAbility.Instance)));

        var s = EncounterGenerator.BuildBattle(white, army, 6, 6, 1);
        var armored = Enumerable.Range(0, s.Area).Select(sq => s.PieceAt(sq)).OfType<Piece>().Where(p => p.Side == Side.Black && p.HasAbility(ArmoredAbility.Instance)).ToList();
        Assert.Equal(2, armored.Count);
        Assert.All(armored, p => Assert.Equal((int?)3, Points(p)));
    }
}
