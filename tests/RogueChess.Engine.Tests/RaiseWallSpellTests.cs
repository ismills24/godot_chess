using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Spells;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>
/// The Mason banks a Raise Wall at the end of every 4th turn of its owner. Raise Wall turns any empty square of
/// plain floor into a wall, anywhere on the board, next to any piece.
/// </summary>
public class RaiseWallSpellTests
{
    private static GameState Rogue(string fen) => Fen.Parse(fen, RuleSet.Rogue);
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece Must(GameState s, string name) => s.PieceAt(Sq(s, name)) ?? throw new InvalidOperationException($"no piece on {name}");

    private static List<string> Moves(GameState s)
    {
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(s, moves);
        return moves.Select(m => MoveText.Format(s, m)).ToList();
    }

    private static void Play(GameState s, string text)
    {
        var m = MoveText.FindLegal(s, text) ?? throw new InvalidOperationException($"{text} is not legal: {string.Join(" ", Moves(s))}");
        var result = Game.PlayTurn(s, m, new ResolveOptions(Trace: true));
        Assert.True(result.Accepted, result.RejectReason);
        Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
    }

    // White: king f1, knight b1 with Mason. Black: king a6, rook d4.
    private const string Board = "k5/6/3r2/6/6/1N3K w - - 0 1";

    private static GameState WithMason()
    {
        var s = Rogue(Board);
        s.GrantAbility(Must(s, "b1"), PeriodicSpellGenerator.Mason);
        s.ClearHistory();
        return s;
    }

    [Fact]
    public void The_mason_and_raise_wall_are_registered()
    {
        var catalog = ContentLibrary.CreateCatalog();
        Assert.Same(PeriodicSpellGenerator.Mason, catalog.FindAbility("mason"));
        Assert.Same(RaiseWallSpell.Instance, PeriodicSpellGenerator.Mason.Spell);
        Assert.Same(RaiseWallSpell.Instance, Spells.FromId("raise-wall"));
        Assert.Same(RaiseWallSpell.Instance, Spells.FromCode(RaiseWallSpell.Instance.Code));
        Assert.Equal(Spells.All.Count, Spells.All.Select(x => x.Code).Distinct().Count());
    }

    [Fact]
    public void The_mason_banks_a_raise_wall_at_the_end_of_its_owners_fourth_turn()
    {
        var s = WithMason();
        foreach (var (w, b) in new[] { ("f1f2", "a6b6"), ("f2f1", "b6a6"), ("f1f2", "a6b6") })
        {
            Play(s, w);
            Play(s, b);
        }
        Assert.Null(s.Spell(Side.White));
        Play(s, "f2f1");
        Assert.Same(RaiseWallSpell.Instance, s.Spell(Side.White));
    }

    [Fact]
    public void Raise_wall_targets_every_empty_plain_square_including_next_to_kings()
    {
        var s = WithMason();
        s.SetTile(Sq(s, "c3"), FireTile.Instance);
        s.GiveSpell(Side.White, RaiseWallSpell.Instance);
        var targets = Moves(s).Where(m => m.StartsWith("spell:")).ToHashSet();

        Assert.Equal(36 - 4 - 1, targets.Count); // 6x6, minus 4 pieces, minus the fire square
        Assert.Contains("spell:raise-wall@a5", targets); // next to the enemy king
        Assert.Contains("spell:raise-wall@e1", targets); // next to its own king
        Assert.Contains("spell:raise-wall@d3", targets); // next to the enemy rook
        Assert.DoesNotContain("spell:raise-wall@c3", targets); // another tile
        Assert.DoesNotContain("spell:raise-wall@d4", targets); // a piece

        foreach (var bad in new[] { "d4", "b1", "c3" })
        {
            Assert.False(Game.PlayTurn(s, Move.CastSpell(Sq(s, bad))).Accepted, bad);
            Assert.Same(RaiseWallSpell.Instance, s.Spell(Side.White));
        }
    }

    [Fact]
    public void Casting_raises_a_wall_that_stops_a_slider_and_keeps_the_turn()
    {
        var s = WithMason();
        s.GiveSpell(Side.White, RaiseWallSpell.Instance);
        Play(s, "spell:raise-wall@d2");

        Assert.Same(WallTile.Instance, s.TileAt(Sq(s, "d2")).Def);
        Assert.Null(s.Spell(Side.White));
        Assert.Equal(Side.White, s.SideToMove);

        Play(s, "f1e1");
        var black = Moves(s);
        Assert.Contains("d4d2", black);         // it may land on the wall (and break it)...
        Assert.DoesNotContain("d4d1", black);   // ...but can't slide past it
    }

    [Fact]
    public void Undo_removes_the_wall_and_restores_the_bank()
    {
        var s = WithMason();
        s.GiveSpell(Side.White, RaiseWallSpell.Instance);
        ulong hash = s.Hash;
        int mark = s.UndoDepth;
        Play(s, "spell:raise-wall@d2");
        s.UndoTo(mark);
        Assert.Equal(hash, s.Hash);
        Assert.True(s.TileAt(Sq(s, "d2")).Def.IsDefault);
        Assert.Same(RaiseWallSpell.Instance, s.Spell(Side.White));
    }
}
