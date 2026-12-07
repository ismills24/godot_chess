using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

/// <summary>Freeing a trapped ally added <see cref="BattleMove.Free"/>; plain moves must serialize exactly as
/// before it existed, so recorded runs keep their bytes and hashes.</summary>
public class BattleMoveJsonTests
{
    [Fact]
    public void A_plain_move_leaves_free_out_of_the_json()
    {
        string json = RunJson.Write(new BattleMove(12, 28));
        Assert.DoesNotContain("ree", json);
        Assert.DoesNotContain("pell", json);
        Assert.Equal(new BattleMove(12, 28), RunJson.Read<BattleMove>(json));
    }

    [Fact]
    public void A_free_move_round_trips()
    {
        var move = new BattleMove(3, 15, Free: true);
        Assert.Equal(move, RunJson.Read<BattleMove>(RunJson.Write(move)));
    }

    [Fact]
    public void A_spell_round_trips()
    {
        var move = new BattleMove(-1, 15, Spell: true);
        Assert.Equal(move, RunJson.Read<BattleMove>(RunJson.Write(move)));
    }
}
