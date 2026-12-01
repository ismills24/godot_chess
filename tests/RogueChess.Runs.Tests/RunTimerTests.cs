using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Notation;
using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

/// <summary>The run clock: one budget for the whole run, charged only for time spent deciding in battles.</summary>
public class RunTimerTests
{
    private static RunDefinition Definition(long? timerMs) => new()
    {
        Width = 3, Height = 3, StartX = 0, TimerMs = timerMs,
        Encounters = new()
        {
            new() { Id = "inn", Name = "Inn", Kind = "bartender", X = 1, Y = 1,
                Parameters = RunJson.Data(new BattleParameters { Fen = Fen.StartPosition, StandardRules = true,
                    Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 1000, QuiescenceDepth = 1 } }) },
        },
    };
    private static RunCommand Enter => RunCommand.Create("world.move", new WorldMove(1, 1));
    private static RunCommand Move => RunCommand.Create("battle.move", new BattleMove(12, 28), "inn");

    [Fact] public void The_clock_starts_from_the_definition_and_only_battle_decisions_are_charged()
    {
        var session = RunSession.Start(3, Definition(300_000));
        Assert.Equal(300_000, session.State.TimerMs);
        Assert.True(session.Execute(Enter, decisionMilliseconds: 50_000).Accepted);
        Assert.Equal(300_000, session.State.TimerMs); // walking the map is free
        Assert.True(session.Execute(Move, decisionMilliseconds: 12_345).Accepted);
        Assert.Equal(300_000 - 12_345, session.State.TimerMs);
    }

    [Fact] public void Running_out_while_deciding_ends_the_run_without_playing_the_move()
    {
        var session = RunSession.Start(3, Definition(10_000));
        session.Execute(Enter);
        var before = session.State.Encounters[0].Data;
        var result = session.Execute(Move, decisionMilliseconds: 10_000);
        Assert.True(result.Accepted);
        var state = session.State;
        Assert.True(state.OutOfTime);
        Assert.Equal(RunPhase.Ended, state.Phase);
        Assert.Null(state.ActiveEncounterId);
        Assert.Equal("timeout", state.Encounters[0].Outcome);
        Assert.False(state.Encounters[0].Replayable);
        Assert.Equal(RunJson.Hash(before), RunJson.Hash(state.Encounters[0].Data));
        Assert.Empty(result.Effects.OfType<BattleStep>());
    }

    [Fact] public void The_timeout_command_is_only_accepted_once_time_is_out()
    {
        var session = RunSession.Start(3, Definition(10_000));
        session.Execute(Enter);
        var timeout = RunCommand.Create(RunSession.TimeoutCommand, new { }, "inn");
        Assert.False(session.Execute(timeout, decisionMilliseconds: 9_000).Accepted);
        Assert.Equal(10_000, session.State.TimerMs);
        Assert.True(session.Execute(timeout, decisionMilliseconds: 10_500).Accepted);
        Assert.Equal(0, session.State.TimerMs);
        Assert.Equal(RunPhase.Ended, session.State.Phase);
    }

    [Fact] public void Time_carries_over_between_games_and_replays_identically()
    {
        var session = RunSession.Start(3, Definition(300_000));
        session.Execute(Enter);
        session.Execute(Move, decisionMilliseconds: 4_000);
        session.Execute(RunCommand.Create("battle.resign", new { }, "inn"), decisionMilliseconds: 1_000);
        Assert.Equal(RunPhase.Ended, session.State.Phase); // the only encounter was lost
        Assert.Equal(295_000, session.State.TimerMs);
        var replayed = RunSession.Replay(RunJson.Read<RunTrace>(RunJson.Write(session.Trace)));
        Assert.Equal(RunJson.Hash(session.State), RunJson.Hash(replayed.State));
    }

    [Fact] public void Adjusting_the_clock_never_goes_below_zero_and_tells_the_ui()
    {
        var state = new RunState { TimerMs = 5_000 };
        Assert.Equal(3_000, state.AdjustTimer(3_000));
        Assert.Equal(-8_000, state.AdjustTimer(-60_000));
        Assert.True(state.OutOfTime);
        var context = new EncounterContext(new RunState { TimerMs = 1_000 }, new EncounterState(), 1, default);
        Assert.Equal(2_000, context.AdjustTimer(2_000, "chrono-capture"));
        Assert.Equal(new TimerChanged(2_000, "chrono-capture"), Assert.Single(context.Effects));
    }

    [Fact] public void A_run_without_a_clock_has_none_and_is_never_charged()
    {
        var session = RunSession.Start(3, Definition(null));
        session.Execute(Enter);
        Assert.True(session.Execute(Move, decisionMilliseconds: 10_000_000).Accepted);
        Assert.Null(session.State.TimerMs);
        Assert.Equal(0, session.State.AdjustTimer(5_000));
        Assert.DoesNotContain("timerMs", RunJson.Write(session.State));
    }
}
