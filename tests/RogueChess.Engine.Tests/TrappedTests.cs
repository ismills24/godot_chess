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

/// <summary>
/// Trapped: a piece that can't be used until a friendly piece frees it. Freeing is a move of its own
/// ("c1c3@free"): any ally whose normal capture reaches the trapped piece may free it, stays where it is, and
/// the status comes off. It costs the turn.
/// </summary>
public class TrappedTests
{
    private static GameState Rogue(string fen) => Fen.Parse(fen, RuleSet.Rogue);
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece Must(GameState s, string name) => s.PieceAt(Sq(s, name)) ?? throw new InvalidOperationException($"no piece on {name}");

    private static GameState WithTrapped(string fen, params string[] squares)
    {
        var s = Rogue(fen);
        foreach (var sq in squares) s.GrantAbility(Must(s, sq), TrappedAbility.Instance);
        s.ClearHistory();
        return s;
    }

    private static List<string> Moves(GameState s, string? from = null)
    {
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(s, moves);
        return moves.Where(m => from == null || m.From == Sq(s, from)).Select(m => MoveText.Format(s, m)).ToList();
    }

    private static TurnResult Play(GameState s, string text)
    {
        var m = MoveText.FindLegal(s, text) ?? throw new InvalidOperationException($"{text} is not legal: {string.Join(" ", Moves(s))}");
        var result = Game.PlayTurn(s, m, new ResolveOptions(Trace: true));
        Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
        return result;
    }

    [Fact]
    public void Trapped_is_in_the_catalog()
    {
        var catalog = ContentLibrary.CreateCatalog();
        Assert.Same(TrappedAbility.Instance, catalog.FindAbility("trapped"));
        Assert.True(TrappedAbility.Instance.FreedByAlly);
        Assert.True(TrappedAbility.Instance.Value < 0);
    }

    [Fact]
    public void A_trapped_piece_cannot_move_or_capture()
    {
        // The rook on a1 could take the pawn on a6, but it's trapped.
        var s = WithTrapped("k5/p5/6/6/6/R4K w - - 0 1", "a1");
        Assert.Empty(Moves(s, "a1"));
        Assert.NotEmpty(Moves(s, "f1"));
    }

    [Fact]
    public void A_trapped_piece_threatens_nothing()
    {
        // The black king on a6 stands on the trapped rook's file: no check.
        var s = WithTrapped("k5/6/6/6/6/R4K b - - 0 1", "a1");
        Assert.False(MoveGenerator.IsInCheck(s, Side.Black));
        Assert.Contains("a6a5", Moves(s, "a6"));
    }

    [Fact]
    public void Trapped_never_wears_off_by_itself()
    {
        var s = WithTrapped("k5/6/6/6/6/R4K w - - 0 1", "a1");
        for (int i = 0; i < 3; i++)
        {
            Play(s, "f1f2");
            Play(s, "a6b6");
            Play(s, "f2f1");
            Play(s, "b6a6");
        }
        Assert.True(Must(s, "a1").HasAbility(TrappedAbility.Instance));
        Assert.Empty(Moves(s, "a1"));
    }

    [Fact]
    public void Freeing_is_offered_along_the_rescuers_capture_lines_only()
    {
        // Trapped queen on c3. Rook a3 reaches it along the rank; rook a1 doesn't; king f1 doesn't.
        var s = WithTrapped("k5/6/6/R1Q3/6/R4K w - - 0 1", "c3");
        Assert.Contains("a3c3@free", Moves(s, "a3"));
        Assert.DoesNotContain(Moves(s, "a1"), m => m.EndsWith("@free"));
        Assert.DoesNotContain(Moves(s, "f1"), m => m.EndsWith("@free"));
    }

    [Fact]
    public void A_blocked_line_cannot_free()
    {
        // Rook a3, a knight on b3 in the way, trapped queen on c3.
        var s = WithTrapped("k5/6/6/RNQ3/6/5K w - - 0 1", "c3");
        Assert.DoesNotContain("a3c3@free", Moves(s, "a3"));
    }

    [Fact]
    public void An_untrapped_ally_is_not_a_target()
    {
        var s = Rogue("k5/6/6/R1Q3/6/5K w - - 0 1");
        Assert.DoesNotContain(Moves(s), m => m.EndsWith("@free"));
    }

    [Fact]
    public void A_pawn_frees_on_its_capture_diagonal_not_straight_ahead()
    {
        // Pawn c2; trapped knights on b3 (its capture diagonal) and c3 (straight ahead).
        var s = WithTrapped("k5/6/6/1NN3/2P3/5K w - - 0 1", "b3", "c3");
        var pawn = Moves(s, "c2");
        Assert.Contains("c2b3@free", pawn);
        Assert.DoesNotContain("c2c3@free", pawn);
    }

    [Fact]
    public void Freeing_removes_the_status_keeps_the_rescuer_in_place_and_passes_the_turn()
    {
        var s = WithTrapped("k5/6/6/R1Q3/6/5K w - - 0 1", "c3");
        var rook = Must(s, "a3");
        var queen = Must(s, "c3");
        var result = Play(s, "a3c3@free");
        Assert.True(result.Accepted);
        Assert.Equal(Sq(s, "a3"), rook.Square);
        Assert.Equal(Sq(s, "c3"), queen.Square);
        Assert.False(queen.HasAbility(TrappedAbility.Instance));
        Assert.Equal(Side.Black, s.SideToMove);
        // Free again: the queen moves normally on White's next turn.
        Play(s, "a6b6");
        Assert.Contains("c3c6", Moves(s, "c3"));
    }

    [Fact]
    public void Freeing_is_undone_exactly()
    {
        var s = WithTrapped("k5/6/6/R1Q3/6/5K w - - 0 1", "c3");
        string start = s.Dump();
        ulong hash = s.Hash;
        Play(s, "a3c3@free");
        Assert.NotEqual(hash, s.Hash);
        s.UndoTo(0);
        Assert.Equal(hash, s.Hash);
        Assert.Equal(start, s.Dump());
        Assert.True(Must(s, "c3").HasAbility(TrappedAbility.Instance));
    }

    [Fact]
    public void An_enemy_can_still_capture_a_trapped_piece()
    {
        var s = WithTrapped("k5/6/6/2Q3/6/2r2K b - - 0 1", "c3");
        Assert.Contains("c1c3", Moves(s, "c1"));
    }

    [Fact]
    public void A_trapped_rescuer_cannot_free_anyone()
    {
        var s = WithTrapped("k5/6/6/R1Q3/6/5K w - - 0 1", "a3", "c3");
        Assert.DoesNotContain(Moves(s), m => m.EndsWith("@free"));
    }

    [Fact]
    public void Freeing_names_the_trapped_piece_in_the_trace()
    {
        var s = WithTrapped("k5/6/6/R1Q3/6/5K w - - 0 1", "c3");
        int queen = Must(s, "c3").Id;
        var result = Play(s, "a3c3@free");
        var facts = result.Trace!.AllFacts.ToList();
        Assert.Contains(facts, f => f.Kind == FactKinds.PieceChanged && f.Piece?.Id == queen && f.Cause == Causes.Freed);
        Assert.DoesNotContain(facts, f => f.Kind == FactKinds.Moved);
    }
}
