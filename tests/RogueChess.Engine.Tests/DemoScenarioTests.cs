using System;
using System.Collections.Generic;
using System.Linq;
using GodotChess.Experiments.Demos;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;
using Xunit.Abstractions;

namespace RogueChess.Engine.Tests;

/// <summary>Every feature demo (experiments/demos) plays its script legally with the real engine.</summary>
public class DemoScenarioTests
{
    private readonly ITestOutputHelper _out;
    public DemoScenarioTests(ITestOutputHelper output) => _out = output;

    public static IEnumerable<object[]> Ids => DemoScenarios.Ids.Select(id => new object[] { id });

    [Theory]
    [MemberData(nameof(Ids))]
    public void Demo_plays_its_script(string id)
    {
        var demo = DemoScenarios.Find(id)!;
        var s = demo.Build();
        foreach (var step in demo.Steps)
        {
            if (step.Move.StartsWith("show:"))
            {
                int from = MoveText.ParseSquare(s, step.Move[5..]);
                Assert.NotNull(s.PieceAt(from));
                continue;
            }
            var m = MoveText.FindLegal(s, step.Move);
            Assert.True(m.HasValue, $"{id}: {step.Move} is not legal\n{s.Dump()}");
            var result = Game.PlayTurn(s, m!.Value, new ResolveOptions(Trace: true));
            Assert.True(result.Accepted, $"{id}: {step.Move} rejected: {result.RejectReason}");
            _out.WriteLine($"--- {step.Move}");
            foreach (var f in result.Trace!.AllFacts.Where(f => f.Kind is not (FactKinds.TurnStarted or FactKinds.TurnEnded)))
                _out.WriteLine($"  {f.Kind} {f.Piece?.Def.Id} {f.From}->{f.To} {f.Cause} {f.NewDef?.Id} {f.Ability?.Id} {f.NewTile?.Def.Id} {f.NewValue}");
        }
    }

    [Fact]
    public void The_coin_demo_starts_with_the_coin_on_d4_and_ends_with_white_winning()
    {
        var demo = DemoScenarios.Find("coin")!;
        var s = demo.Build();
        Assert.Equal("coin", s.TileAt(MoveText.ParseSquare(s, "d4")).Def.Id);
        foreach (var step in demo.Steps)
        {
            Assert.Equal(GameOutcome.Ongoing, s.Rules.Evaluate(s));
            Assert.True(Game.PlayTurn(s, MoveText.FindLegal(s, step.Move)!.Value).Accepted);
        }
        Assert.Equal(GameOutcome.WhiteWins, s.Rules.Evaluate(s));
    }
}
