using System;
using System.Linq;
using System.Text.Json;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>The town gate's first game: the enemy has no king, and your king wins by reaching a goal square.</summary>
public class RoyalGoalTests
{
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);

    /// <summary>6x6, no black king: white king d4, black knight a5 and pawn f5; goals c6 and d6.</summary>
    private static GameState Gate(string fen = "6/n4p/3K2/6/6/6 w - - 0 1")
    {
        var s = Fen.Parse(fen, RuleSet.Rogue);
        s.AddGlobal(new BoardEffectDef(GameStartCondition.Instance, new RoyalGoalEffect(new[] { "c6", "d6" })));
        Game.BeginGame(s);
        s.ClearHistory();
        return s;
    }

    private static TurnResult Play(GameState s, string move)
    {
        var m = MoveText.FindLegal(s, move) ?? throw new InvalidOperationException($"{move} is not legal:\n{s.Dump()}");
        var result = Game.PlayTurn(s, m);
        Assert.True(result.Accepted, result.RejectReason);
        Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
        return result;
    }

    [Fact]
    public void Goal_tiles_are_placed_at_game_start()
    {
        var s = Gate();
        Assert.Equal(GoalTile.Instance, s.TileAt(Sq(s, "c6")).Def);
        Assert.Equal(GoalTile.Instance, s.TileAt(Sq(s, "d6")).Def);
        Assert.True(GoalTile.Instance.IsRoyalGoal);
    }

    [Fact]
    public void A_kingless_enemy_does_not_hand_you_the_win()
    {
        var s = Gate();
        Assert.Equal(GameOutcome.Ongoing, s.Rules.Evaluate(s));
    }

    [Fact]
    public void Without_the_effect_a_missing_enemy_king_is_still_a_win()
    {
        var s = Fen.Parse("6/n4p/3K2/6/6/6 w - - 0 1", RuleSet.Rogue);
        Assert.Equal(GameOutcome.WhiteWins, s.Rules.Evaluate(s));
    }

    [Fact]
    public void Your_king_reaching_a_goal_square_wins_at_once()
    {
        var s = Gate("6/n4p/3K2/6/6/6 w - - 0 1");
        Play(s, "d4d5");
        Assert.Equal(GameOutcome.Ongoing, s.Rules.Evaluate(s));
        Play(s, "a5b3");
        Play(s, "d5d6");
        Assert.True(s.HasWon(Side.White));
        Assert.Equal(GameOutcome.WhiteWins, s.Rules.Evaluate(s));
    }

    [Fact]
    public void A_king_capturing_onto_the_goal_also_wins()
    {
        // A black pawn stands on c6; the white king on d5 takes it.
        var s = Gate("2p3/n2K2/6/6/6/6 w - - 0 1");
        Play(s, "d5c6");
        Assert.True(s.HasWon(Side.White));
    }

    [Fact]
    public void Another_piece_on_the_goal_does_not_win()
    {
        var s = Gate("6/n5/1N4/6/6/K5 w - - 0 1");
        Play(s, "b4c6");
        Assert.False(s.HasWon(Side.White));
        Assert.Equal(GameOutcome.Ongoing, s.Rules.Evaluate(s));
    }

    [Fact]
    public void Losing_your_king_still_loses()
    {
        // The goal spares only the enemy's missing king: a side whose king is gone has lost.
        var s = Gate("6/n5/6/6/6/1N4 w - - 0 1");
        Assert.Equal(GameOutcome.BlackWins, s.Rules.Evaluate(s));
    }

    [Fact]
    public void Taking_every_kingless_piece_wins_too()
    {
        // The last guard, a pawn on c5, is taken by the knight: the enemy has nothing left.
        var s = Gate("6/2p3/6/1N4/6/K5 w - - 0 1");
        Play(s, "b3c5");
        Assert.Equal(GameOutcome.WhiteWins, s.Rules.Evaluate(s));
    }

    [Fact]
    public void Json_loads_RoyalGoal()
    {
        var entry = JsonDocument.Parse("""
            { "name": "The gate", "condition": { "type": "GameStart" },
              "effect": { "type": "RoyalGoal", "params": { "squares": ["c6", "d6"], "side": "white" } } }
            """).RootElement;
        var (def, _) = BoardEffectJson.Create(entry);
        var effect = Assert.IsType<RoyalGoalEffect>(((BoardEffectDef)def).Effect);
        Assert.Equal(new[] { "c6", "d6" }, effect.SquareNames);
        Assert.Equal(Side.White, effect.Side);
        Assert.True(def.SparesRoyalLoss(Side.Black));
        Assert.False(def.SparesRoyalLoss(Side.White));
    }
}
