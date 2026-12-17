using System.Linq;
using RogueChess.Runs;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>The shop stop: a placeholder you can only leave (buying comes later).</summary>
public class ShopTests
{
    private static RunDefinition Definition() => new()
    {
        Width = 3, Height = 1, StartX = 0, Linear = true, EndOnLoss = true, Gold = 7,
        Encounters = new()
        {
            new() { Id = "shop-1", Name = "The shop", Kind = "shop", X = 1, Y = 0 },
            new() { Id = "shop-2", Name = "The shop", Kind = "shop", X = 2, Y = 0 },
        },
    };

    [Fact]
    public void Shop_obeys_the_contract_and_leaving_is_not_a_loss()
    {
        var leave = RunCommand.Create("shop.leave", new { }, "shop-1");
        var session = EncounterContractHarness.Verify(4, Definition(), new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(1, 0)), Verify: s => Assert.Equal("shop-1", s.ActiveEncounterId)),
            new Step(RunCommand.Create("shop.buy", new { }, "shop-1"), Accepted: false),
            new Step(RunCommand.Create("battle.resign", new { }, "shop-1"), Accepted: false),
            new Step(leave, Verify: s =>
            {
                Assert.Equal(RunPhase.Overworld, s.Phase);
                Assert.Equal("left", s.Encounters[0].Outcome);
                Assert.Equal(7, s.Gold);
            }),
            new Step(leave, Accepted: false),
            new Step(RunCommand.Create("world.move", new WorldMove(2, 0))),
        });
        Assert.Equal("shop-2", session.State.ActiveEncounterId);
    }
}
