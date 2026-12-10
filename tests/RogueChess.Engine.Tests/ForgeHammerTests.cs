using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>The forge's red-hot anvil (ForgeHammer): a square under a player piece is marked, then smashed.</summary>
public class ForgeHammerTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static GameState Rogue(string fen) => Fen.Parse(fen, RuleSet.Rogue);
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece? At(GameState s, string name) => s.PieceAt(Sq(s, name));
    private static string Name(IBoardView s, int sq) => $"{(char)('a' + s.FileOf(sq))}{s.RankOf(sq) + 1}";

    private static GameState WithHammer(string fen, ulong seed = 7, int interval = 3, int startTurn = 2, Action<GameState>? setup = null)
    {
        var s = Rogue(fen);
        s.SeedRandom(seed);
        s.AddGlobal(new BoardEffectDef(new TurnIntervalCondition(1), new ForgeHammerEffect(interval, startTurn)));
        setup?.Invoke(s);
        s.ClearHistory();
        return s;
    }

    private static List<int> Hot(IBoardView s)
        => Enumerable.Range(0, s.Area).Where(sq => s.TileAt(sq).Def == RedHotTile.Instance).ToList();

    private static TurnResult Play(GameState s, string move)
    {
        var m = MoveText.FindLegal(s, move) ?? throw new InvalidOperationException($"{move} is not legal:\n{s.Dump()}");
        var result = Game.PlayTurn(s, m, new ResolveOptions(Trace: true));
        Assert.True(result.Accepted, result.RejectReason);
        Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
        return result;
    }

    /// <summary>The kings step back and forth (White a1↔b1, Black h8↔g8): turns pass, nothing else moves.</summary>
    private static TurnResult Wait(GameState s)
    {
        bool white = s.SideToMove == Side.White;
        string from = white ? (At(s, "a1") != null ? "a1" : "b1") : (At(s, "h8") != null ? "h8" : "g8");
        string to = white ? (from == "a1" ? "b1" : "a1") : (from == "h8" ? "g8" : "h8");
        return Play(s, from + to);
    }

    /// <summary>Kings on a1 (White, to move) and h8; white rooks on c3, d4 and e5, which never move.</summary>
    private const string Rooks = "7k/8/8/4R3/3R4/2R5/8/K7 w - - 0 1";

    [Fact]
    public void Marks_before_the_players_2nd_turn_and_every_3rd_after_and_smashes_after_each_of_those_turns()
    {
        var s = WithHammer(Rooks);
        var marked = new List<int>();
        var smashed = new List<int>();
        for (int ply = 0; ply < 22; ply++)
        {
            var result = Wait(s);
            var facts = result.Trace!.AllFacts.ToList();
            if (ForgeHammerEffect.Marked(facts).Count > 0) marked.Add(ply);
            if (ForgeHammerEffect.Struck(facts).Count > 0) smashed.Add(ply);
            // A mark lands at the end of Black's turn and is still there as White's turn starts.
            Assert.Equal(marked.Contains(ply) ? 1 : 0, Hot(s).Count);
        }
        // White's turns are plies 0, 2, 4...: its turn k is ply 2(k-1). Marks before turns 2, 5, 8, 11 (plies 1, 7,
        // 13, 19), the smash at the end of turns 2, 5, 8. Three rooks: the 4th cycle finds only the king and skips.
        Assert.Equal(new[] { 1, 7, 13 }, marked);
        Assert.Equal(new[] { 2, 8, 14 }, smashed);
        Assert.DoesNotContain(s.PiecesOnBoard(Side.White), p => p.Def == StandardPieces.Rook);
        Assert.NotNull(At(s, "a1") ?? At(s, "b1"));
    }

    [Theory]
    [InlineData(1UL)]
    [InlineData(2UL)]
    [InlineData(3UL)]
    [InlineData(7UL)]
    [InlineData(11UL)]
    [InlineData(42UL)]
    public void A_piece_that_can_move_is_marked_before_a_blocked_one(ulong seed)
    {
        // The c3 pawn is blocked by Black's c4 pawn and has nothing to take; the f2 rook can move.
        var s = WithHammer("7k/8/8/8/2p5/2P5/5R2/K7 w - - 0 1", seed);
        Wait(s);
        Wait(s);
        Assert.Equal(new[] { Sq(s, "f2") }, Hot(s));
    }

    [Fact]
    public void A_blocked_piece_is_marked_when_no_other_can_move()
    {
        var s = WithHammer("7k/8/8/8/2p5/2P5/8/K7 w - - 0 1");
        Wait(s);
        Wait(s);
        Assert.Equal(new[] { Sq(s, "c3") }, Hot(s));
    }

    [Fact]
    public void The_smash_captures_the_piece_left_on_the_square_and_the_square_cools()
    {
        var s = WithHammer("7k/8/8/8/8/2R5/8/K7 w - - 0 1");
        Wait(s);
        Wait(s);
        Assert.Equal(new[] { Sq(s, "c3") }, Hot(s));
        var rook = At(s, "c3")!;

        var result = Wait(s);
        Assert.Null(At(s, "c3"));
        Assert.False(rook.IsOnBoard);
        Assert.Empty(Hot(s));
        Assert.Equal(TileDef.Standard, s.TileAt(Sq(s, "c3")).Def);
        var death = Assert.Single(result.Trace!.AllFacts, f => f.Kind == FactKinds.Died);
        Assert.Equal(ForgeHammerEffect.Cause, death.Cause);
        Assert.Equal(rook.Id, death.Piece!.Id);
        Assert.Equal(new[] { Sq(s, "c3") }, ForgeHammerEffect.Struck(result.Trace.AllFacts));
    }

    [Fact]
    public void Moving_the_piece_off_the_square_dodges_the_blow()
    {
        var s = WithHammer("7k/8/8/8/8/2R5/8/K7 w - - 0 1");
        Wait(s);
        Wait(s);
        Assert.Equal(new[] { Sq(s, "c3") }, Hot(s));

        var result = Play(s, "c3c6");
        Assert.Equal(StandardPieces.Rook, At(s, "c6")!.Def);
        Assert.Empty(Hot(s));
        Assert.DoesNotContain(result.Trace!.AllFacts, f => f.Kind == FactKinds.Died);
        // The hammer still came down, on the empty square.
        Assert.Equal(new[] { Sq(s, "c3") }, ForgeHammerEffect.Struck(result.Trace.AllFacts));
    }

    [Fact]
    public void A_piece_that_moves_onto_the_red_hot_square_is_smashed_whoever_it_belongs_to()
    {
        // A red-hot square nobody stands on: the white rook steps onto it and is smashed.
        var s = WithHammer("7k/8/8/8/8/2R5/8/K7 w - - 0 1", setup: g => g.SetTile(Sq(g, "c5"), RedHotTile.Instance));
        Play(s, "c3c5");
        Assert.Null(At(s, "c5"));
        Assert.Empty(Hot(s));

        // A black knight on a red-hot square when White's turn ends is smashed too.
        var t = WithHammer("7k/8/8/2n5/8/8/8/K7 w - - 0 1", setup: g => g.SetTile(Sq(g, "c5"), RedHotTile.Instance));
        var result = Wait(t);
        Assert.Null(At(t, "c5"));
        Assert.Equal(ForgeHammerEffect.Cause, Assert.Single(result.Trace!.AllFacts, f => f.Kind == FactKinds.Died).Cause);
    }

    [Fact]
    public void The_smash_waits_for_the_players_turn_to_end()
    {
        // Marked squares are only struck when White's turn ends, never Black's.
        var s = WithHammer("7k/8/8/8/8/2R5/8/K7 b - - 0 1", setup: g => g.SetTile(Sq(g, "c3"), RedHotTile.Instance));
        Wait(s);
        Assert.Equal(new[] { Sq(s, "c3") }, Hot(s));
        Assert.NotNull(At(s, "c3"));
        Wait(s);
        Assert.Empty(Hot(s));
        Assert.Null(At(s, "c3"));
    }

    [Fact]
    public void The_king_is_never_marked()
    {
        for (ulong seed = 0; seed < 64; seed++)
        {
            var s = WithHammer("7k/8/8/8/3N4/8/1P6/K7 w - - 0 1", seed);
            Wait(s);
            Wait(s);
            int hot = Assert.Single(Hot(s));
            var piece = s.PieceAt(hot)!;
            Assert.Equal(Side.White, piece.Side);
            Assert.False(piece.Def.IsRoyal, $"seed {seed} marked the king on {Name(s, hot)}");
        }
    }

    [Fact]
    public void With_only_the_king_left_the_cycle_is_skipped()
    {
        var s = WithHammer("7k/8/8/8/8/8/8/K7 w - - 0 1");
        for (int ply = 0; ply < 12; ply++)
        {
            var result = Wait(s);
            Assert.Empty(Hot(s));
            Assert.Empty(ForgeHammerEffect.Marked(result.Trace!.AllFacts));
        }
    }

    [Fact]
    public void A_piece_on_another_tile_is_not_marked_so_the_tile_is_kept()
    {
        var s = WithHammer("7k/8/8/8/8/2R5/8/K7 w - - 0 1", setup: g => g.SetTile(Sq(g, "c3"), GuardianTile.Instance));
        Wait(s);
        Wait(s);
        Assert.Empty(Hot(s));
        Assert.Equal(GuardianTile.Instance, s.TileAt(Sq(s, "c3")).Def);
    }

    [Fact]
    public void Armor_blocks_the_smash_and_breaks()
    {
        var s = WithHammer("7k/8/8/8/8/2R5/8/K7 w - - 0 1", setup: g => g.GrantAbility(g.PieceAt(Sq(g, "c3"))!, ArmoredAbility.Instance));
        Wait(s);
        Wait(s);
        Assert.Equal(new[] { Sq(s, "c3") }, Hot(s));

        var result = Wait(s);
        var rook = At(s, "c3");
        Assert.NotNull(rook);
        Assert.False(rook!.HasAbility(ArmoredAbility.Instance));
        Assert.Empty(Hot(s));
        Assert.DoesNotContain(result.Trace!.AllFacts, f => f.Kind == FactKinds.Died);
        Assert.Contains(result.Trace.AllFacts, f => f.Kind == FactKinds.PieceChanged && f.Cause == ArmoredAbility.BrokenCause);
    }

    [Fact]
    public void Two_points_of_armor_dent_once_and_the_next_blow_still_needs_the_last_point()
    {
        var s = WithHammer("7k/8/8/8/8/2R5/8/K7 w - - 0 1", interval: 1,
            setup: g => g.GrantAbility(g.PieceAt(Sq(g, "c3"))!, ArmoredAbility.Instance, 2));
        Wait(s); Wait(s); Wait(s);
        Assert.Equal(1, At(s, "c3")!.GetAbility(ArmoredAbility.Instance)!.Var(ArmoredAbility.PointsVar));
        Wait(s); Wait(s);
        Assert.False(At(s, "c3")!.HasAbility(ArmoredAbility.Instance));
        Wait(s); Wait(s);
        Assert.Null(At(s, "c3"));
    }

    [Fact]
    public void The_marks_are_seeded_undone_with_the_turn_and_replay_the_same()
    {
        List<string> Line(ulong seed, GameState? keep = null)
        {
            var s = keep ?? WithHammer(Rooks, seed);
            var seen = new List<string>();
            for (int ply = 0; ply < 16; ply++)
            {
                Wait(s);
                seen.Add(string.Join(",", Hot(s).Select(sq => Name(s, sq))) + "|" + s.Hash);
            }
            return seen;
        }

        Assert.Equal(Line(3), Line(3));
        // Different seeds pick different rooks somewhere along the way.
        var picks = Enumerable.Range(0, 16).Select(seed => string.Join(";", Line((ulong)seed).Select(x => x.Split('|')[0]))).Distinct().Count();
        Assert.True(picks > 1, "every seed marked the same squares");

        // Undo every turn back to the start: each position comes back exactly, then the same line replays.
        var game = WithHammer(Rooks, 5);
        var before = new Stack<(int Mark, string Dump, ulong Hash)>();
        for (int ply = 0; ply < 10; ply++)
        {
            before.Push((game.UndoDepth, game.Dump(), game.Hash));
            Wait(game);
        }
        while (before.Count > 0)
        {
            var (mark, dump, hash) = before.Pop();
            game.UndoTo(mark);
            Assert.Equal(hash, game.Hash);
            Assert.Equal(dump, game.Dump());
        }
        Assert.Equal(Line(5), Line(5, game));
    }

    [Fact]
    public void Reads_from_json_with_defaults_and_rejects_bad_params()
    {
        var entry = JsonDocument.Parse("""
            { "name": "Red-hot anvil", "condition": { "type": "TurnInterval", "params": { "interval": 1 } },
              "effect": { "type": "ForgeHammer" } }
            """).RootElement;
        var (def, _) = BoardEffectJson.Create(entry, Catalog);
        var hammer = Assert.IsType<ForgeHammerEffect>(((BoardEffectDef)def).Effect);
        Assert.Equal((3, 2, Side.White), (hammer.Interval, hammer.StartTurn, hammer.Side));

        var custom = BoardEffectJson.ParseEffect(JsonDocument.Parse("""{ "type": "ForgeHammer", "params": { "interval": 2, "startTurn": 1, "side": "black" } }""").RootElement);
        Assert.Equal((2, 1, Side.Black), (((ForgeHammerEffect)custom).Interval, ((ForgeHammerEffect)custom).StartTurn, ((ForgeHammerEffect)custom).Side));

        foreach (var bad in new[] { """{ "interval": 0 }""", """{ "startTurn": 0 }""", """{ "side": "green" }""", """{ "interval": "3" }""" })
            Assert.Throws<FormatException>(() => BoardEffectJson.ParseEffect(JsonDocument.Parse($$"""{ "type": "ForgeHammer", "params": {{bad}} }""").RootElement));
        Assert.NotNull(Catalog.FindTile("red-hot"));
    }
}
