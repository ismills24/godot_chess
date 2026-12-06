using System;
using System.Collections.Generic;
using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

/// <summary>A scenario's commands must depend only on the supplied serialized state.
/// Factories must return fresh handlers/generators, with no shared mutable gameplay state.</summary>
internal static class EncounterContractHarness
{
    internal sealed record Step(Func<RunState, RunCommand> Command, bool Accepted = true,
        long DecisionMilliseconds = 0, Action<RunState>? Verify = null)
    {
        public Step(RunCommand command, bool Accepted = true, long DecisionMilliseconds = 0,
            Action<RunState>? Verify = null)
            : this(_ => command, Accepted, DecisionMilliseconds, Verify) { }
    }

    /// <summary>Checks JSON replay and checkpoint restore at every boundary, continuation after
    /// restore, earlier-checkpoint tail replay, and exact state/trace rollback on rejected actions.
    /// Full-state hashes include RNG streams, IDs, inventory and encounter/undo payloads.</summary>
    internal static RunSession Verify(ulong seed, RunDefinition definition, IReadOnlyList<Step> steps,
        Func<EncounterRegistry>? registryFactory = null, Func<IWorldGenerator>? generatorFactory = null)
    {
        Assert.Contains(steps, step => step.Accepted);
        Assert.Contains(steps, step => !step.Accepted);
        registryFactory ??= EncounterRegistry.CreateDefault;
        generatorFactory ??= () => new ConfiguredWorldGenerator();
        var live = RunSession.Start(seed, definition, registryFactory(), generatorFactory());
        var checkpoints = new List<RunSave>();

        RunSession Restore(RunSave save) => RunSession.Restore(RoundTrip(save), registryFactory(), generatorFactory());
        void CheckBoundary()
        {
            var trace = RoundTrip(live.Trace);
            var replay = RunSession.Replay(trace, registry: registryFactory(), generator: generatorFactory());
            Equal(live, replay);
            // Replay/restore may not mutate their source artifacts.
            Assert.Equal(RunJson.Hash(live.Trace), RunJson.Hash(trace));
            var save = RoundTrip(live.CaptureSave());
            string before = RunJson.Hash(save);
            Equal(live, Restore(save));
            Assert.Equal(before, RunJson.Hash(save));
            checkpoints.Add(save);
        }

        CheckBoundary();
        foreach (var step in steps)
        {
            var continued = Restore(live.CaptureSave());
            var command = RoundTrip(step.Command(live.State));
            string beforeState = RunJson.Hash(live.State), beforeTrace = RunJson.Hash(live.Trace);
            long beforeSequence = live.Sequence;
            var result = live.Execute(command, step.DecisionMilliseconds, beforeSequence);
            Assert.True(result.Accepted == step.Accepted, $"{command.Type}: expected accepted={step.Accepted}, got {result.Accepted}: {result.Reason}");
            var resumed = continued.Execute(RoundTrip(command), step.DecisionMilliseconds, beforeSequence);
            Assert.Equal(result.Accepted, resumed.Accepted);
            Assert.Equal(result.Reason, resumed.Reason);
            Equal(live, continued);
            Assert.Equal(beforeSequence + (step.Accepted ? 1 : 0), live.Sequence);
            if (!step.Accepted)
            {
                Assert.Equal(beforeState, RunJson.Hash(live.State));
                Assert.Equal(beforeTrace, RunJson.Hash(live.Trace));
                Assert.Empty(result.Effects);
            }
            else
            {
                Assert.Equal(RunJson.Hash(command), RunJson.Hash(live.Trace.Commands[^1].Command));
                Assert.Equal(step.DecisionMilliseconds, live.Trace.Commands[^1].DecisionMilliseconds);
            }
            step.Verify?.Invoke(live.State);
            CheckBoundary();
        }

        // Every earlier checkpoint must reproduce the final state through the recorded tail.
        foreach (var checkpoint in checkpoints)
            Equal(live, Restore(checkpoint with { Trace = live.Trace }));
        return live;
    }

    private static T RoundTrip<T>(T value) => RunJson.Read<T>(RunJson.Write(value));
    private static void Equal(RunSession expected, RunSession actual)
    {
        Assert.Equal(RunJson.Hash(expected.State), RunJson.Hash(actual.State));
        Assert.Equal(expected.Sequence, actual.Sequence);
        // Independently started sessions have different run IDs and creation timestamps.
        Assert.Equal(RunJson.Hash(expected.Trace.Commands), RunJson.Hash(actual.Trace.Commands));
    }
}
