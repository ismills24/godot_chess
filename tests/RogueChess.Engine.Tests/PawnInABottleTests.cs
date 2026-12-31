using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.Consumables;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>Pawn in a Bottle: place a pawn anywhere but the enemy's back rank; Uncorked keeps it still that turn.</summary>
public class PawnInABottleTests
{
    private static GameState Rogue(string fen)
    {
        var s = Fen.Parse(fen, RuleSet.Rogue);
        PawnInABottle.Instance.Give(s, 1, 0);
        s.ClearHistory();
        return s;
    }
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);

    private static List<string> Legal(GameState s)
    {
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(s, moves);
        return moves.Select(m => MoveText.Format(s, m)).ToList();
    }

    private static void Play(GameState s, string move)
    {
        var m = MoveText.FindLegal(s, move) ?? throw new InvalidOperationException($"{move} is not legal: {string.Join(" ", Legal(s))}");
        Assert.True(Game.PlayTurn(s, m).Accepted);
    }

    private static IEnumerable<string> Uses(GameState s) => Legal(s).Where(m => m.StartsWith("use:pawn-in-a-bottle@"))
        .Select(m => m["use:pawn-in-a-bottle@".Length..]);

    [Fact]
    public void Offers_every_empty_square_but_the_enemy_back_rank()
    {
        var s = Rogue("5k/6/6/6/6/K5 w - - 0 1");
        var expected = new List<string>();
        for (int rank = 1; rank <= 5; rank++)
            foreach (char file in "abcdef")
                if ($"{file}{rank}" != "a1") expected.Add($"{file}{rank}");
        Assert.Equal(expected.OrderBy(x => x), Uses(s).OrderBy(x => x));
    }

    [Fact]
    public void Skips_walls()
    {
        var s = Rogue("5k/6/6/6/6/K5 w - - 0 1");
        s.SetTile(Sq(s, "c3"), WallTile.Instance);
        s.ClearHistory();
        Assert.DoesNotContain("c3", Uses(s));
        Assert.Contains("c4", Uses(s));
    }

    [Fact]
    public void Placed_pawn_cannot_move_this_turn_but_can_next_turn()
    {
        var s = Rogue("5k/6/6/6/6/K5 w - - 0 1");
        Play(s, "use:pawn-in-a-bottle@c3");
        var pawn = s.PieceAt(Sq(s, "c3"));
        Assert.NotNull(pawn);
        Assert.Equal(StandardPieces.Pawn, pawn!.Def);
        Assert.Equal(Side.White, pawn.Side);
        Assert.DoesNotContain(Legal(s), m => m.StartsWith("c3"));
        Play(s, "a1b1");
        Play(s, "f6e6");
        Assert.Contains("c3c4", Legal(s));
        Assert.False(s.PieceAt(Sq(s, "c3"))!.HasAbility(UncorkedAbility.Instance));
    }

    [Fact]
    public void Use_is_a_free_action_and_spends_the_charge()
    {
        var s = Rogue("5k/6/6/6/6/K5 w - - 0 1");
        Play(s, "use:pawn-in-a-bottle@d4");
        Assert.Equal(Side.White, s.SideToMove);
        Assert.Equal(0, PawnInABottle.Instance.Charges(s, Side.White));
        Assert.Empty(Uses(s));
    }

    [Fact]
    public void No_targets_when_no_square_qualifies()
    {
        // Every square is taken except the enemy's back rank (rank 6).
        var s = Rogue("5k/pppppp/pppppp/PPPPPP/PPPPPP/KPPPPP w - - 0 1");
        Assert.Empty(Uses(s));
    }
}
