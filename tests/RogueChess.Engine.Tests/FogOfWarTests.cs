using System.Linq;
using System.Text.Json;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>Fog of war: the player sees only squares within a vision radius of their pieces.</summary>
public class FogOfWarTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static GameState Rogue(string fen) => Fen.Parse(fen, RuleSet.Rogue);
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);

    private static GameState WithFog(string fen, int radius)
    {
        var s = Rogue(fen);
        s.AddGlobal(new BoardEffectDef(GameStartCondition.Instance, new FogOfWarEffect(radius)));
        s.ClearHistory();
        return s;
    }

    private static string[] Visible(GameState s, Side viewer)
    {
        var visible = Visibility.VisibleSquares(s, viewer)!;
        return Enumerable.Range(0, s.Area).Where(sq => visible[sq])
            .Select(sq => $"{(char)('a' + s.FileOf(sq))}{s.RankOf(sq) + 1}").OrderBy(n => n).ToArray();
    }

    [Fact]
    public void NoFog_EverythingVisible()
    {
        var s = Rogue("7k/8/8/8/8/8/8/K7 w - - 0 1");
        Assert.Null(Visibility.VisionRadius(s));
        Assert.Null(Visibility.VisibleSquares(s, Side.White));
        Assert.False(FogView.IsHidden(s, null, Sq(s, "h8")));
    }

    [Fact]
    public void Radius1_SeesNeighboursIncludingDiagonals()
    {
        var s = WithFog("7k/8/8/3K4/8/8/8/8 w - - 0 1", 1);
        Assert.Equal(1, Visibility.VisionRadius(s));
        Assert.Equal(new[] { "c4", "c5", "c6", "d4", "d5", "d6", "e4", "e5", "e6" }, Visible(s, Side.White));
    }

    [Fact]
    public void Radius2_SeesTwoAway()
    {
        var s = WithFog("7k/8/8/8/8/8/8/K7 w - - 0 1", 2);
        Assert.Equal(new[] { "a1", "a2", "a3", "b1", "b2", "b3", "c1", "c2", "c3" }, Visible(s, Side.White));
    }

    [Fact]
    public void Radius0_OnlyOwnSquares()
    {
        var s = WithFog("7k/8/8/8/8/8/1P6/K7 w - - 0 1", 0);
        Assert.Equal(new[] { "a1", "b2" }, Visible(s, Side.White));
    }

    [Fact]
    public void Radius1_DoesNotWrapAcrossFiles()
    {
        // 6x6: a king on the h-edge (f-file) must not light up the a-file of the next rank.
        var s = WithFog("k5/6/6/5K/6/6 w - - 0 1", 1);
        Assert.Equal(new[] { "e2", "e3", "e4", "f2", "f3", "f4" }, Visible(s, Side.White));
    }

    [Fact]
    public void Black_view_is_computed_from_black_pieces()
    {
        var s = WithFog("7k/8/8/8/8/8/8/K7 w - - 0 1", 1);
        Assert.Equal(new[] { "g7", "g8", "h7", "h8" }, Visible(s, Side.Black));
    }

    [Fact]
    public void Smallest_radius_wins_when_two_fogs_are_on_the_board()
    {
        var s = WithFog("7k/8/8/8/8/8/8/K7 w - - 0 1", 3);
        s.AddGlobal(new BoardEffectDef(GameStartCondition.Instance, new FogOfWarEffect(1)));
        Assert.Equal(1, Visibility.VisionRadius(s));
    }

    [Fact]
    public void Fog_does_not_change_the_game()
    {
        var plain = Rogue("7k/8/8/8/8/8/8/K7 w - - 0 1");
        var fog = WithFog("7k/8/8/8/8/8/8/K7 w - - 0 1", 1);
        Game.BeginGame(fog);
        Assert.Equal(plain.PiecesOnBoard().Count(), fog.PiecesOnBoard().Count());
        Assert.All(Enumerable.Range(0, fog.Area), sq => Assert.True(fog.TileAt(sq).Def.IsDefault));
    }

    [Fact]
    public void Json_LoadsFogOfWar()
    {
        var entry = JsonDocument.Parse("""
            { "name": "Fog of war", "condition": { "type": "GameStart" },
              "effect": { "type": "FogOfWar", "params": { "visionRadius": 2 } } }
            """).RootElement;
        var (def, _) = BoardEffectJson.Create(entry);
        var effect = Assert.IsType<FogOfWarEffect>(((BoardEffectDef)def).Effect);
        Assert.Equal(2, effect.VisionRadius);
    }

    [Fact]
    public void Json_RejectsNegativeRadius()
    {
        var entry = JsonDocument.Parse("""
            { "condition": { "type": "GameStart" }, "effect": { "type": "FogOfWar", "params": { "visionRadius": -1 } } }
            """).RootElement;
        Assert.Throws<System.FormatException>(() => BoardEffectJson.Create(entry));
    }

    [Fact]
    public void HiddenEnemy_IsHidden_and_own_pieces_never_are()
    {
        var s = WithFog("7k/8/8/8/8/8/8/K7 w - - 0 1", 1);
        var visible = Visibility.VisibleSquares(s, Side.White);
        Assert.True(FogView.IsHidden(s, visible, Sq(s, "h8")));
        Assert.False(FogView.IsHidden(s, visible, Sq(s, "a1")));
        Assert.False(FogView.IsHidden(s, visible, Sq(s, "b2")));
    }

    [Fact]
    public void Hidden_enemy_with_an_ability_is_powered_and_shows_no_identity()
    {
        var s = WithFog("7k/8/8/8/8/8/8/K6r w - - 0 1", 1);
        var rook = s.PieceAt(Sq(s, "h1"))!;
        s.GrantAbility(rook, ArmoredAbility.Instance);
        var visible = Visibility.VisibleSquares(s, Side.White);
        Assert.True(FogView.IsHidden(s, visible, rook.Square));
        Assert.True(FogView.IsPowered(rook));
        Assert.False(FogView.IsPowered(s.PieceAt(Sq(s, "h8"))!));
    }
}
