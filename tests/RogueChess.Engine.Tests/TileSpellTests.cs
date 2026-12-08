using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.Spells;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>
/// Tile spells: the Mason, Pyromancer and Cryomancer bank Raise Wall, Ignite and Freeze at the end of every 4th turn
/// of their owner. Each turns any empty square of plain floor, anywhere on the board, into its tile (wall, fire, ice).
/// </summary>
public class TileSpellTests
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
        Assert.Same(TileSpell.RaiseWall, PeriodicSpellGenerator.Mason.Spell);
        Assert.Same(TileSpell.RaiseWall, Spells.FromId("raise-wall"));
        Assert.Same(TileSpell.RaiseWall, Spells.FromCode(TileSpell.RaiseWall.Code));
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
        Assert.Same(TileSpell.RaiseWall, s.Spell(Side.White));
    }

    [Fact]
    public void Raise_wall_targets_every_empty_plain_square_including_next_to_kings()
    {
        var s = WithMason();
        s.SetTile(Sq(s, "c3"), FireTile.Instance);
        s.GiveSpell(Side.White, TileSpell.RaiseWall);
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
            Assert.Same(TileSpell.RaiseWall, s.Spell(Side.White));
        }
    }

    [Fact]
    public void Casting_raises_a_wall_that_stops_a_slider_and_keeps_the_turn()
    {
        var s = WithMason();
        s.GiveSpell(Side.White, TileSpell.RaiseWall);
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
        s.GiveSpell(Side.White, TileSpell.RaiseWall);
        ulong hash = s.Hash;
        int mark = s.UndoDepth;
        Play(s, "spell:raise-wall@d2");
        s.UndoTo(mark);
        Assert.Equal(hash, s.Hash);
        Assert.True(s.TileAt(Sq(s, "d2")).Def.IsDefault);
        Assert.Same(TileSpell.RaiseWall, s.Spell(Side.White));
    }

    [Theory]
    [InlineData("pyromancer", "ignite")]
    [InlineData("cryomancer", "freeze")]
    [InlineData("mason", "raise-wall")]
    public void Each_generator_is_registered_with_its_spell(string generator, string spell)
    {
        var catalog = ContentLibrary.CreateCatalog();
        var g = Assert.IsType<PeriodicSpellGenerator>(catalog.FindAbility(generator));
        Assert.Same(Spells.FromId(spell), g.Spell);
        Assert.Equal(4, g.Interval);
        Assert.Same(g.Spell, Spells.FromCode(g.Spell.Code));
    }

    [Fact]
    public void Ignite_sets_an_empty_square_on_fire_with_the_fire_mages_timers()
    {
        var s = WithMason();
        s.GiveSpell(Side.White, TileSpell.Ignite);
        Assert.DoesNotContain("spell:ignite@d4", Moves(s)); // a piece
        Play(s, "spell:ignite@d2");

        var tile = s.TileAt(Sq(s, "d2"));
        Assert.Same(FireTile.Instance, tile.Def);
        Assert.Equal(4, tile.Var(StatusTile.TurnsLeftVar));
        Assert.Equal(3, tile.Var(StatusTile.StatusTurnsVar));
        Assert.Equal(Side.White, s.SideToMove);

        Play(s, "f1e1");
        Play(s, "d4d2"); // the rook walks into the fire
        Assert.True(Must(s, "d2").HasAbility(OnFireAbility.Instance));
        Assert.DoesNotContain(Moves(s), m => m.StartsWith("spell:ignite@d2"));
    }

    [Fact]
    public void Freeze_ices_an_empty_square_and_freezes_the_piece_that_enters()
    {
        var s = WithMason();
        s.GiveSpell(Side.White, TileSpell.Freeze);
        Play(s, "spell:freeze@d2");
        var tile = s.TileAt(Sq(s, "d2"));
        Assert.Same(FreezeTile.Instance, tile.Def);
        Assert.Equal(4, tile.Var(StatusTile.TurnsLeftVar));

        Play(s, "f1e1");
        Play(s, "d4d2");
        Assert.True(Must(s, "d2").HasAbility(FrozenAbility.Instance));
    }

    [Fact]
    public void A_fire_or_ice_spell_cannot_overwrite_a_wall()
    {
        var s = WithMason();
        s.SetTile(Sq(s, "d2"), WallTile.Instance);
        s.GiveSpell(Side.White, TileSpell.Ignite);
        Assert.False(Game.PlayTurn(s, Move.CastSpell(Sq(s, "d2"))).Accepted);
        Assert.Same(WallTile.Instance, s.TileAt(Sq(s, "d2")).Def);
    }
}
