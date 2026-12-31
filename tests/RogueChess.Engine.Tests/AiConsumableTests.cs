using RogueChess.Engine.AI;
using RogueChess.Engine.Content.Consumables;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>The AI doesn't search the opponent's consumable uses: a player holding a Pawn in a Bottle neither slows
/// the enemy's search nor changes its move.</summary>
public class AiConsumableTests
{
    private static readonly AgentProfile Profile = AgentProfile.Club with { TimeBudgetMs = 0, NodeBudget = 400_000, Seed = 1 };

    private static AgentDecision Decide(string fen, int whiteBottles)
    {
        var s = Fen.Parse(fen, RuleSet.Rogue);
        if (whiteBottles > 0) PawnInABottle.Instance.Give(s, whiteBottles, 0);
        s.ClearHistory();
        return new AgentFactory().Create(Profile).Decide(s);
    }

    [Theory]
    [InlineData("2k3/pp2pp/2n3/3P2/PP3P/2K1R1 b - - 0 1")]
    [InlineData("r1k3/p2bpp/1pn3/3P2/PPB2P/2K1R1 b - - 0 1")]
    public void A_player_bottle_does_not_change_the_enemy_search(string fen)
    {
        var plain = Decide(fen, 0);
        var bottled = Decide(fen, 1);
        Assert.Equal(plain.Move, bottled.Move);
        Assert.Equal(plain.Nodes, bottled.Nodes);
    }
}
