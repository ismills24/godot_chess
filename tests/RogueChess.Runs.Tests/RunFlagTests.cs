using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Notation;
using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

/// <summary>The run flags Blitz uses: a linear ladder, a loss ending the run, and gold.</summary>
public class RunFlagTests
{
    private const string MateInOne = "4k3/8/8/8/8/8/4R3/4K3 w - - 0 1";
    private static EncounterDefinition Stop(string id, int x, int? gold) => new()
    {
        Id = id, Name = id, Kind = "battle", X = x, Y = 0, Gold = gold,
        Parameters = RunJson.Data(new BattleParameters { Fen = MateInOne, StandardRules = false,
            Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 1000, QuiescenceDepth = 1 } }),
    };
    private static RunDefinition Ladder() => new()
    {
        Width = 4, Height = 1, StartX = 0, StartY = 0, Mode = "blitz", Rank = "novice",
        Linear = true, EndOnLoss = true, Gold = 0,
        Encounters = new() { Stop("a", 1, 5), Stop("b", 2, 10), Stop("c", 3, null) },
    };
    private static RunCommand Go(int x) => RunCommand.Create("world.move", new WorldMove(x, 0));
    private static RunCommand Win(string id) => RunCommand.Create("battle.move", new BattleMove(12, 60), id);
    private static RunCommand Resign(string id) => RunCommand.Create("battle.resign", new { }, id);

    [Fact]
    public void Linear_run_rejects_skipping_and_backtracking()
    {
        var session = RunSession.Start(1, Ladder());
        Assert.False(session.Execute(Go(2)).Accepted);          // can't jump ahead (also not adjacent)
        Assert.True(session.Execute(Go(1)).Accepted);
        Assert.True(session.Execute(Win("a")).Accepted);
        Assert.Equal(RunPhase.Overworld, session.State.Phase);
        Assert.False(session.Execute(Go(0)).Accepted);          // no walking back
        Assert.True(session.Execute(Go(2)).Accepted);
        Assert.Equal("b", session.State.ActiveEncounterId);
    }

    [Fact]
    public void Linear_run_never_offers_a_rematch()
    {
        var definition = Ladder() with { Encounters = new() { Stop("a", 1, 5), Stop("b", 3, 10) } };
        var session = RunSession.Start(1, definition);
        session.Execute(Go(1));
        session.Execute(Win("a"));
        Assert.False(session.Execute(Go(0)).Accepted);
        Assert.False(session.Execute(Go(1)).Accepted);
    }

    [Fact]
    public void Win_adds_the_stops_gold_and_tells_the_ui()
    {
        var session = RunSession.Start(1, Ladder());
        session.Execute(Go(1));
        var result = session.Execute(Win("a"));
        Assert.Equal(5, session.State.Gold);
        Assert.Contains(result.Effects, e => e is GoldChanged { Delta: 5 });
        session.Execute(Go(2));
        session.Execute(Win("b"));
        Assert.Equal(15, session.State.Gold);
    }

    [Fact]
    public void Loss_ends_an_end_on_loss_run_without_gold()
    {
        var session = RunSession.Start(1, Ladder());
        session.Execute(Go(1));
        Assert.True(session.Execute(Resign("a")).Accepted);
        Assert.Equal(RunPhase.Ended, session.State.Phase);
        Assert.Equal(0, session.State.Gold);
        Assert.False(session.Execute(Go(2)).Accepted);
    }

    [Fact]
    public void Running_out_of_time_gives_no_gold()
    {
        var session = RunSession.Start(1, Ladder() with { TimerMs = 1000 });
        session.Execute(Go(1));
        Assert.True(session.Execute(Win("a"), decisionMilliseconds: 5000).Accepted);
        Assert.Equal(RunPhase.Ended, session.State.Phase);
        Assert.Equal(0, session.State.Gold);
    }

    [Fact]
    public void Winning_the_last_stop_ends_a_linear_run()
    {
        var session = RunSession.Start(1, Ladder());
        foreach (var (x, id) in new[] { (1, "a"), (2, "b"), (3, "c") })
        {
            Assert.True(session.Execute(Go(x)).Accepted);
            Assert.True(session.Execute(Win(id)).Accepted);
        }
        Assert.Equal(RunPhase.Ended, session.State.Phase);
        Assert.Equal(15, session.State.Gold);                   // the last stop gives none
        Assert.All(session.State.Encounters, e => Assert.Equal("player", e.Outcome));
    }

    [Fact]
    public void Ladder_with_gold_replays_and_restores()
    {
        var session = RunSession.Start(3, Ladder());
        session.Execute(Go(1));
        session.Execute(Win("a"));
        session.Execute(Go(2));
        var replayed = RunSession.Replay(RunJson.Read<RunTrace>(RunJson.Write(session.Trace)));
        Assert.Equal(RunJson.Hash(session.State), RunJson.Hash(replayed.State));
        var restored = RunSession.Restore(RunJson.Read<RunSave>(RunJson.Write(session.CaptureSave())));
        Assert.Equal(5, restored.State.Gold);
        Assert.True(restored.Execute(Win("b")).Accepted);
        Assert.Equal(15, restored.State.Gold);
    }

    [Fact]
    public void Board_runs_have_no_gold_and_keep_rematches_and_losses_open()
    {
        var definition = Ladder() with { Mode = null, Rank = null, Linear = false, EndOnLoss = false, Gold = null,
            Encounters = new() { Stop("a", 1, null), Stop("b", 2, null), Stop("c", 3, null) } };
        string json = RunJson.Write(definition);
        Assert.DoesNotContain("\"gold\"", json, System.StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("linear", json, System.StringComparison.OrdinalIgnoreCase);
        var session = RunSession.Start(1, definition);
        Assert.DoesNotContain("gold", RunJson.Write(session.State), System.StringComparison.OrdinalIgnoreCase);
        session.Execute(Go(1));
        session.Execute(Resign("a"));
        Assert.Equal(RunPhase.Overworld, session.State.Phase);
        Assert.Null(session.State.Gold);
        Assert.True(session.Execute(Go(2)).Accepted);
        session.Execute(Win("b"));
        Assert.True(session.State.Encounters[1].Replayable);
    }
    /// <summary>Wins, but the same command takes the last of the run clock (as a board effect could).</summary>
    private sealed class DrainingWin : IEncounterHandler
    {
        public string Version => "draining-win-v1";
        public EncounterDefinition Resolve(EncounterDefinition definition) => definition;
        public StatePayload Generate(EncounterDefinition definition, ulong seed) => StatePayload.From("event", 0);
        public void Enter(EncounterContext context) { }
        public void Execute(EncounterContext context, RunCommand command)
        {
            context.AdjustTimer(-1_000_000, "drain");
            context.Complete("player");
        }
    }

    [Fact]
    public void A_win_on_the_command_that_runs_the_clock_out_pays_no_gold()
    {
        var definition = Ladder() with { TimerMs = 1000, Encounters = new() { Stop("a", 1, 5) with { Kind = "drain", Parameters = RunJson.Data(new { }) } } };
        var session = RunSession.Start(1, definition, new EncounterRegistry().Register("drain", new DrainingWin()));
        session.Execute(Go(1));
        Assert.True(session.Execute(RunCommand.Create("win", new { }, "a")).Accepted);
        Assert.Equal(RunPhase.Ended, session.State.Phase);
        Assert.Equal(0, session.State.Gold);
    }
}
