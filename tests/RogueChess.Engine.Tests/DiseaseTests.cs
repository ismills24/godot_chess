using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>Diseases: contagious statuses with a spread rule and effects (<see cref="DiseaseAbility"/>).</summary>
public class DiseaseTests
{
    private static GameState Rogue(string fen)
    {
        var s = Fen.Parse(fen, RuleSet.Rogue);
        s.SeedRandom(11);
        return s;
    }

    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece? At(GameState s, string name) => s.PieceAt(Sq(s, name));
    private static Piece Must(GameState s, string name) => At(s, name) ?? throw new InvalidOperationException($"no piece on {name}");

    private static void Infect(GameState s, string square, AbilityDef disease)
    {
        s.GrantAbility(Must(s, square), disease);
        s.ClearHistory();
    }

    private static int Age(Piece p, DiseaseAbility d) => p.GetAbility(d)?.Var(DiseaseAbility.AgeVar) ?? -1;

    private static DiseaseAbility Disease(DiseaseSpread spread, params DiseaseEffect[] effects)
        => new("test-disease", "Test Disease", spread, effects);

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
    public void Age_counts_the_carriers_own_turn_ends_only()
    {
        var d = Disease(DiseaseSpread.None);
        var s = Rogue("7k/8/8/8/8/8/8/R6K w - - 0 1");
        Infect(s, "a1", d);
        var line = new Line(s);
        var rook = Must(s, "a1");
        line.Play("a1a2");
        Assert.Equal(1, Age(rook, d));
        line.Play("h8g8");
        Assert.Equal(1, Age(rook, d));
        line.Play("a2a3");
        Assert.Equal(2, Age(rook, d));
        line.UnwindAll();
    }

    [Fact]
    public void Kill_destroys_the_carrier_after_its_turns()
    {
        var d = Disease(DiseaseSpread.None, DiseaseEffect.Kill(2));
        var s = Rogue("7k/8/8/8/8/8/8/R6K w - - 0 1");
        Infect(s, "a1", d);
        var line = new Line(s);
        var rook = Must(s, "a1");
        line.Play("a1a2");
        Assert.True(rook.IsOnBoard);
        line.Play("h8g8");
        var result = line.Play("a2a3");
        Assert.False(rook.IsOnBoard);
        Assert.Contains(result.Trace!.AllFacts, f => f.Kind == FactKinds.Died && f.Piece == rook && f.Cause == Causes.Disease);
        line.UnwindAll();
    }

    [Fact]
    public void All_adjacent_spread_infects_every_neighbour_friend_or_foe_but_not_further()
    {
        var d = Disease(DiseaseSpread.AllAdjacent(1));
        // White rook d4; neighbours: white pawn c3, black knight e5. Black pawn f6 is two away.
        var s = Rogue("7k/8/5p2/4n3/3R4/2P5/8/7K w - - 0 1");
        Infect(s, "d4", d);
        var line = new Line(s);
        line.Play("h1g1");
        Assert.True(Must(s, "c3").HasAbility(d));
        Assert.True(Must(s, "e5").HasAbility(d));
        Assert.False(Must(s, "f6").HasAbility(d));
        Assert.Equal(0, Age(Must(s, "c3"), d)); // infected this turn end: not ticked by it
        line.UnwindAll();
    }

    [Fact]
    public void Spread_waits_for_the_interval()
    {
        var d = Disease(DiseaseSpread.AllAdjacent(2));
        var s = Rogue("7k/8/8/8/8/1P6/R7/7K w - - 0 1");
        Infect(s, "a2", d);
        var line = new Line(s);
        line.Play("h1g1");
        Assert.False(Must(s, "b3").HasAbility(d));
        line.Play("h8g8");
        line.Play("g1h1");
        Assert.True(Must(s, "b3").HasAbility(d));
        line.UnwindAll();
    }

    [Fact]
    public void Random_adjacent_spread_infects_exactly_count_pieces()
    {
        var d = Disease(DiseaseSpread.RandomAdjacent(1, count: 1));
        var s = Rogue("7k/8/8/2ppp3/2pRp3/2ppp3/8/7K w - - 0 1");
        Infect(s, "d4", d);
        var line = new Line(s);
        line.Play("h1g1");
        Assert.Equal(2, s.PiecesOnBoard().Count(p => p.HasAbility(d)));
        line.UnwindAll();
    }

    [Fact]
    public void Range_two_reaches_pieces_two_squares_away()
    {
        var d = Disease(DiseaseSpread.AllWithin(2, 1));
        var s = Rogue("7k/8/8/5p2/3R4/8/8/7K w - - 0 1");
        Infect(s, "d4", d);
        var line = new Line(s);
        line.Play("h1g1");
        Assert.True(Must(s, "f5").HasAbility(d));
        line.UnwindAll();
    }

    [Fact]
    public void Target_filter_and_spared_kings_are_respected()
    {
        var d = Disease(new DiseaseSpread(1, Range: 1, Count: 0, Targets: DiseaseTargets.Enemies, SparesKings: true));
        var s = Rogue("8/8/8/4n3/3Rk3/2P5/8/7K w - - 0 1");
        Infect(s, "d4", d);
        var line = new Line(s);
        line.Play("h1g1");
        Assert.True(Must(s, "e5").HasAbility(d));  // enemy
        Assert.False(Must(s, "e4").HasAbility(d)); // enemy king, spared
        Assert.False(Must(s, "c3").HasAbility(d)); // ally
        line.UnwindAll();
    }

    [Fact]
    public void Downgrade_drops_a_rank_every_interval_and_kills_a_pawn()
    {
        var d = Disease(DiseaseSpread.None, DiseaseEffect.Downgrade(1));
        var s = Rogue("7k/8/8/8/8/8/8/Q6K w - - 0 1");
        Infect(s, "a1", d);
        var line = new Line(s);
        var piece = Must(s, "a1");
        line.Play("h1g1");
        Assert.Equal(StandardPieces.Rook, piece.Def);
        line.Play("h8g8"); line.Play("g1h1");
        Assert.Equal(StandardPieces.Bishop, piece.Def);
        line.Play("g8h8"); line.Play("h1g1");
        Assert.Equal(StandardPieces.Knight, piece.Def);
        line.Play("h8g8"); line.Play("g1h1");
        Assert.Equal(StandardPieces.Pawn, piece.Def);
        Assert.True(piece.HasAbility(d)); // still sick after changing shape
        line.Play("g8h8");
        var result = line.Play("h1g1");
        Assert.False(piece.IsOnBoard);
        Assert.Contains(result.Trace!.AllFacts, f => f.Kind == FactKinds.Died && f.Piece == piece && f.Cause == Causes.Disease);
        line.UnwindAll();
    }

    [Fact]
    public void A_one_off_downgrade_happens_once()
    {
        var d = Disease(DiseaseSpread.None, DiseaseEffect.Downgrade(1, repeat: false));
        var s = Rogue("7k/8/8/8/8/8/8/Q6K w - - 0 1");
        Infect(s, "a1", d);
        var line = new Line(s);
        var piece = Must(s, "a1");
        line.Play("h1g1"); line.Play("h8g8"); line.Play("g1h1");
        Assert.Equal(StandardPieces.Rook, piece.Def);
        line.UnwindAll();
    }

    [Fact]
    public void Kings_are_not_downgraded()
    {
        var d = Disease(DiseaseSpread.None, DiseaseEffect.Downgrade(1));
        var s = Rogue("7k/8/8/8/8/8/8/7K w - - 0 1");
        Infect(s, "h1", d);
        var line = new Line(s);
        line.Play("h1g1");
        Assert.Equal(StandardPieces.King, Must(s, "g1").Def);
        line.UnwindAll();
    }

    [Fact]
    public void Paralyze_stops_the_carrier_moving_and_a_cure_frees_it()
    {
        var d = new DiseaseAbility("test-paralysis", "Paralysis", DiseaseSpread.None,
            new[] { DiseaseEffect.Paralyze(1) }, cureAfter: 3);
        var s = Rogue("7k/8/8/8/8/8/8/R6K w - - 0 1");
        Infect(s, "a1", d);
        var line = new Line(s);
        var rook = Must(s, "a1");
        line.Play("a1a2"); // age 1: paralyzed from now on
        line.Play("h8g8");
        Assert.Null(MoveText.FindLegal(s, "a2a3"));
        line.Play("h1g1"); // age 2
        line.Play("g8h8");
        Assert.Null(MoveText.FindLegal(s, "a2a3"));
        line.Play("g1h1"); // age 3: cured
        Assert.False(rook.HasAbility(d));
        line.Play("h8g8");
        Assert.NotNull(MoveText.FindLegal(s, "a2a3"));
        line.UnwindAll();
    }

    [Fact]
    public void Plague_spreads_through_a_crowd_and_kills_deterministically()
    {
        string Run()
        {
            var s = Rogue("k7/8/8/2pppp2/2pQRp2/2pppp2/8/7K w - - 0 1");
            Infect(s, "d4", DiseaseAbility.Plague);
            var line = new Line(s);
            foreach (var m in new[] { "h1g1", "a8b8", "g1h1", "b8a8", "h1g1", "a8b8", "g1h1", "b8a8", "h1g1" })
                line.Play(m);
            string dump = s.Dump();
            Assert.Null(At(s, "d4")); // the queen died after 4 of its turns
            line.UnwindAll();
            return dump;
        }
        Assert.Equal(Run(), Run());
    }

    [Fact]
    public void Built_in_diseases_are_in_the_catalog_and_describe_themselves()
    {
        var c = ContentLibrary.CreateCatalog();
        foreach (var d in DiseaseAbility.BuiltIn)
        {
            Assert.Same(d, c.FindAbility(d.Id));
            Assert.Same(d, c.FindAbility(d.Name));
            Assert.False(string.IsNullOrWhiteSpace(d.Describe()));
        }
        Assert.Equal("Spreads to one random piece next to it every 2 turns. Dies after 4 turns.", DiseaseAbility.Plague.Describe());
    }
}
