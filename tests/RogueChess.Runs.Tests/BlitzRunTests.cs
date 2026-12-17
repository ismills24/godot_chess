using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using RogueChess.Runs;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>Blitz: a ranked ladder built from run/blitz.json and the places of run/prototype.json.</summary>
public class BlitzRunTests
{
    private static string Repo(string file)
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        return Path.Combine(dir, "run", file);
    }
    private static RunDefinition Places() => RunJson.Read<RunDefinition>(File.ReadAllText(Repo("prototype.json")));
    private static BlitzConfig Shipped() => RunJson.Read<BlitzConfig>(File.ReadAllText(Repo("blitz.json")));
    /// <summary>The shipped config with two ranks whose numbers all differ, to see each land.</summary>
    private static BlitzConfig TwoRanks() => Shipped() with
    {
        Ranks = new()
        {
            new() { Id = "low", Name = "Low", TimerMs = 111_000, AiDepth = 1, PieceValue = 7, AbilityValue = 1, PieceBonus = 0, AbilityBonus = 0 },
            new() { Id = "high", Name = "High", TimerMs = 222_000, AiDepth = 3, PieceValue = 15, AbilityValue = 5, PieceBonus = 4, AbilityBonus = 2 },
        },
    };
    private static BattleParameters Params(EncounterDefinition e) => RunJson.Decode<BattleParameters>(e.Parameters);

    [Fact]
    public void Ladder_order_and_layout()
    {
        var run = BlitzRun.Build(1, "novice", Shipped(), Places());
        Assert.Equal(new[] { "regular", "regular", "shop", "miniboss", "regular", "regular", "miniboss", "shop", "boss" }, Shipped().Ladder);
        Assert.Equal((10, 1, 0, 0), (run.Width, run.Height, run.StartX, run.StartY));
        Assert.Equal(9, run.Encounters.Count);
        for (int i = 0; i < 9; i++) Assert.Equal((i + 1, 0), (run.Encounters[i].X, run.Encounters[i].Y));
        Assert.Equal(new[] { "regular", "regular", "shop" }, run.Encounters.Take(3).Select(e => e.Kind));
        Assert.Equal("shop", run.Encounters[7].Kind);
        Assert.Equal(run.Encounters.Count, run.Encounters.Select(e => e.Id).Distinct().Count());
        Assert.Equal(("blitz", "novice", true, true, 0), (run.Mode, run.Rank, run.Linear, run.EndOnLoss, run.Gold));
    }

    [Fact]
    public void Minibosses_are_distinct_from_the_pool_and_seeded()
    {
        var pool = Places().Encounters.Where(e => Shipped().MinibossPool.Contains(e.Id)).Select(e => e.Kind).ToHashSet();
        Assert.Equal(5, pool.Count);
        Assert.DoesNotContain("town_gate", pool);
        var draws = new HashSet<string>();
        for (ulong seed = 0; seed < 200; seed++)
        {
            var run = BlitzRun.Build(seed, "novice", Shipped(), Places());
            var bosses = new[] { run.Encounters[3], run.Encounters[6] };
            Assert.All(bosses, b => Assert.Contains(b.Kind, pool));
            Assert.NotEqual(bosses[0].Kind, bosses[1].Kind);
            draws.Add(bosses[0].Kind + "/" + bosses[1].Kind);
            Assert.Equal(RunJson.Hash(run), RunJson.Hash(BlitzRun.Build(seed, "novice", Shipped(), Places())));
        }
        Assert.True(draws.Count >= 10, $"only {draws.Count} miniboss pairs over 200 seeds");
    }

    [Fact]
    public void Boss_is_the_gate()
    {
        var boss = BlitzRun.Build(3, "novice", Shipped(), Places()).Encounters[^1];
        Assert.Equal("town_gate", boss.Kind);
        Assert.NotNull(Params(boss).Next);
    }

    [Fact]
    public void Gold_per_stop()
    {
        var run = BlitzRun.Build(3, "novice", Shipped(), Places());
        Assert.Equal(new int?[] { 5, 5, null, 10, 5, 5, 10, null, null }, run.Encounters.Select(e => e.Gold));
    }

    [Fact]
    public void Rank_values_land_in_timer_depth_and_budgets()
    {
        var places = Places();
        var low = BlitzRun.Build(3, "low", TwoRanks(), places);
        var high = BlitzRun.Build(3, "high", TwoRanks(), places);
        Assert.Equal(111_000, low.TimerMs);
        Assert.Equal(222_000, high.TimerMs);
        // Regular fights take the rank's budgets outright.
        var regular = Params(high.Encounters[0]);
        Assert.Equal((15, 5, 3), (regular.Enemy.PieceValue, regular.Enemy.AbilityValue, regular.Ai.MaxDepth));
        Assert.Null(regular.BoardEffects);
        Assert.Null(regular.Enemy.Pieces);
        Assert.Equal(1, Params(low.Encounters[0]).Ai.MaxDepth);
        // Themed fights keep their own numbers plus the rank's bonus, on every game.
        var gate = places.Encounters.Single(e => e.Id == "town-gate");
        var baseGate = Params(gate);
        var gateHigh = Params(high.Encounters[^1]);
        Assert.Equal(baseGate.Enemy.PieceValue + 4, gateHigh.Enemy.PieceValue);
        Assert.Equal(baseGate.Enemy.AbilityValue + 2, gateHigh.Enemy.AbilityValue);
        Assert.Equal(baseGate.Next!.Enemy.PieceValue + 4, gateHigh.Next!.Enemy.PieceValue);
        Assert.Equal((3, 3), (gateHigh.Ai.MaxDepth, gateHigh.Next.Ai.MaxDepth));
        Assert.Equal(baseGate.Enemy.PieceValue, Params(low.Encounters[^1]).Enemy.PieceValue);
        // The miniboss keeps its character (the inn's Bouncer, the forge's Armored...).
        var mini = high.Encounters[3];
        var source = places.Encounters.Single(e => e.Kind == mini.Kind);
        Assert.Equal(Params(source).Enemy.StartingAbilities, Params(mini).Enemy.StartingAbilities);
        Assert.Equal(Params(source).Enemy.PieceValue + 4, Params(mini).Enemy.PieceValue);
        Assert.Equal(Params(source).BoardEffects?.Count, Params(mini).BoardEffects?.Count);
    }

    [Fact]
    public void Unknown_rank_throws()
        => Assert.Throws<FormatException>(() => BlitzRun.Build(1, "nope", Shipped(), Places()));

    [Fact]
    public void Shipped_blitz_json_has_the_eight_ranks_and_every_one_starts()
    {
        var config = Shipped();
        Assert.Equal(new[] { "novice", "beginner", "recreational", "intermediate", "advanced", "competitive", "master", "grand-master" },
            config.Ranks.Select(r => r.Id));
        Assert.Equal("Grand Master", config.Ranks[^1].Name);
        foreach (var rank in config.Ranks)
        {
            var session = RunSession.Start(7, BlitzRun.Build(7, rank.Id, config, Places()));
            Assert.Equal(RunPhase.Overworld, session.State.Phase);
            Assert.Equal(0, session.State.Gold);
            Assert.True(session.State.Linear);
        }
    }

    [Fact]
    public void Blitz_run_obeys_the_contract()
    {
        var definition = BlitzRun.Build(12, "novice", Shipped(), Places());
        var illegal = RunCommand.Create("battle.move", new BattleMove(0, 35), "regular-1");
        var session = EncounterContractHarness.Verify(12, definition, new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(2, 0)), Accepted: false),
            new Step(RunCommand.Create("world.move", new WorldMove(1, 0)), Verify: s => Assert.Equal("regular-1", s.ActiveEncounterId)),
            new Step(illegal, Accepted: false),
            new Step(RunCommand.Create("battle.resign", new { }, "regular-1")),
        });
        Assert.Equal(RunPhase.Ended, session.State.Phase);
        Assert.Equal(0, session.State.Gold);
    }
}
