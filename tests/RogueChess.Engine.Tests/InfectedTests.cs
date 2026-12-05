using System;
using System.Collections.Generic;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>Infected: a captured carrier releases a 3x3 gas cloud of slow Rot (<see cref="InfectedAbility"/>).</summary>
public class InfectedTests
{
    private static readonly DiseaseAbility Rot = DiseaseAbility.Rot;

    private static GameState Rogue(string fen)
    {
        var s = Fen.Parse(fen, RuleSet.Rogue);
        s.SeedRandom(11);
        return s;
    }

    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece Must(GameState s, string name) => s.PieceAt(Sq(s, name)) ?? throw new InvalidOperationException($"no piece on {name}");

    private static GameState WithAbilities(string fen, params (string Square, AbilityDef Ability)[] grants)
    {
        var s = Rogue(fen);
        foreach (var (square, ability) in grants) s.GrantAbility(Must(s, square), ability);
        s.ClearHistory();
        return s;
    }

    private static bool HasSlowRot(Piece p)
        => p.GetAbility(Rot) is { } rot && rot.Var(DiseaseAbility.DowngradeEveryVar) == InfectedAbility.Instance.DowngradeEvery;

    /// <summary>Plays moves, checking the hash, and unwinds them all to check undo restores everything.</summary>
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
    public void Capturing_it_gasses_every_piece_in_the_3x3_friend_or_foe_and_the_capturer()
    {
        // The black infected knight on d5. Around it: black pawn c6, white bishop e6, black rook c4, white pawn e4.
        // The black pawn on f7 is two squares away.
        var s = WithAbilities("7k/5p2/2p1B3/3n4/2r1P3/8/8/K2Q4 w - - 0 1", ("d5", InfectedAbility.Instance));
        var line = new Line(s);
        var queen = Must(s, "d1");
        var result = line.Play("d1d5");

        Assert.True(HasSlowRot(queen));
        foreach (var sq in new[] { "c6", "e6", "c4", "e4" }) Assert.True(HasSlowRot(Must(s, sq)), sq);
        Assert.False(Must(s, "f7").HasAbility(Rot));
        Assert.False(Must(s, "a1").HasAbility(Rot));
        Assert.Contains(result.Trace!.AllFacts, f => f.Kind == FactKinds.PieceChanged && f.Added
                                                     && f.Piece == queen && f.Cause == InfectedAbility.Cause);
        line.UnwindAll();
        Assert.False(queen.HasAbility(Rot));
    }

    [Fact]
    public void The_gas_rot_drops_a_rank_every_4_turns_not_2()
    {
        var s = WithAbilities("7k/8/8/3p4/8/8/8/K2Q4 w - - 0 1", ("d5", InfectedAbility.Instance));
        var line = new Line(s);
        var queen = Must(s, "d1");
        line.Play("d1d5");                   // sick 1 turn
        line.Play("h8h7"); line.Play("d5d6"); // 2: plain Rot would have dropped it by now
        Assert.Equal(StandardPieces.Queen, queen.Def);
        line.Play("h7h8"); line.Play("d6d5"); // 3
        Assert.Equal(StandardPieces.Queen, queen.Def);
        line.Play("h8h7"); line.Play("d5d6"); // 4
        Assert.Equal(StandardPieces.Rook, queen.Def);
        line.UnwindAll();
    }

    [Fact]
    public void Plain_rot_still_drops_a_rank_every_2_turns()
    {
        var s = WithAbilities("7k/8/8/8/8/8/8/K2Q4 w - - 0 1", ("d1", Rot));
        var line = new Line(s);
        var queen = Must(s, "d1");
        line.Play("d1d2"); line.Play("h8h7"); line.Play("d2d1");
        Assert.Equal(StandardPieces.Rook, queen.Def);
        line.UnwindAll();
    }

    [Fact]
    public void Slow_rot_stays_slow_when_it_spreads()
    {
        // Rot spreads to every neighbour every 3 turns; the rook's infection drops a rank every 4.
        var s = Rogue("7k/8/8/8/8/1P6/R7/7K w - - 0 1");
        s.GrantAbility(Must(s, "a2"), Rot, DiseaseAbility.InfectionVars(4));
        s.ClearHistory();
        var line = new Line(s);
        line.Play("h1g1"); line.Play("h8g8"); line.Play("g1h1"); line.Play("g8h8"); line.Play("h1g1");
        Assert.True(HasSlowRot(Must(s, "b3")));
        line.UnwindAll();
    }

    [Fact]
    public void A_shot_counts_as_a_capture()
    {
        // The marksman rook shoots the infected knight on a5 from a1; the white pawn b4 is in the cloud, the rook isn't.
        var s = WithAbilities("7k/8/8/n7/1P6/8/8/R6K w - - 0 1",
            ("a5", InfectedAbility.Instance), ("a1", MarksmanAbility.Instance));
        var line = new Line(s);
        line.Play("a1a5@marksman");
        Assert.True(HasSlowRot(Must(s, "b4")));
        Assert.False(Must(s, "a1").HasAbility(Rot));
        line.UnwindAll();
    }

    [Fact]
    public void Dying_some_other_way_releases_no_gas()
    {
        // The rook takes the exploding pawn b5; the blast kills the infected knight c5. That isn't a capture, so the
        // white pawn d4 (in the knight's cloud, out of the blast) stays healthy.
        var s = WithAbilities("7k/8/8/Rpn5/3P4/8/8/K7 w - - 0 1",
            ("b5", ExplodingAbility.Instance), ("c5", InfectedAbility.Instance));
        var line = new Line(s);
        var knight = Must(s, "c5");
        line.Play("a5b5");
        Assert.False(knight.IsOnBoard);
        Assert.False(Must(s, "d4").HasAbility(Rot));
        line.UnwindAll();
    }

    [Fact]
    public void Already_rotting_pieces_keep_their_own_infection()
    {
        var s = WithAbilities("7k/8/8/3n4/4P3/8/8/K2Q4 w - - 0 1", ("d5", InfectedAbility.Instance), ("e4", Rot));
        var line = new Line(s);
        line.Play("d1d5");
        Assert.Equal(0, Must(s, "e4").GetAbility(Rot)!.Var(DiseaseAbility.DowngradeEveryVar));
        line.UnwindAll();
    }
}
