using System;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Notation;
using RogueChess.Runs;
using Xunit;
using Xunit.Sdk;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

public class EncounterContractTests
{
    private static RunCommand Enter => RunCommand.Create("world.move", new WorldMove(1, 1));
    private static RunCommand Command(string type) => RunCommand.Create(type, new { }, "event");
    private static RunDefinition EventDefinition() => new()
    {
        StartX = 0,
        Encounters = new() { new() { Id = "event", Kind = "event", X = 1, Y = 1 } },
    };
    private sealed record EventData(ulong Seed, int Claims = 0, int Total = 0);
    private sealed class EventHandler : IEncounterHandler
    {
        public string Version => "contract-event-v1";
        public EncounterDefinition Resolve(EncounterDefinition definition) => definition;
        public StatePayload Generate(EncounterDefinition definition, ulong seed)
            => StatePayload.From("event", new EventData(seed));
        public void Enter(EncounterContext context) { }
        public void Execute(EncounterContext context, RunCommand command)
        {
            if (command.Type == "noop") return;
            if (command.Type != "claim" && command.Type != "reject")
                throw new CommandRejectedException("Unsupported event command.");
            var data = context.Encounter.Data.As<EventData>("event");
            int roll = context.Random("reward", 100) + 1;
            data = data with { Claims = data.Claims + 1, Total = data.Total + roll };
            context.Encounter.Data = StatePayload.From("event", data);
            context.State.Inventory = StatePayload.From("reward", new { data.Total });
            context.State.NextEntityId++;
            context.AdjustTimer(10, "reward");
            if (command.Type == "reject") throw new CommandRejectedException("Rejected after mutation.");
            if (data.Claims == 2) context.Complete("claimed");
        }
    }

    [Theory]
    [InlineData(0UL)]
    [InlineData(73UL)]
    [InlineData(ulong.MaxValue)]
    public void Custom_event_obeys_replay_save_and_rollback_contract(ulong seed)
    {
        var session = EncounterContractHarness.Verify(seed, EventDefinition() with { TimerMs = 10000 }, new[]
        {
            new Step(Enter),
            new Step(Command("reject"), Accepted: false, DecisionMilliseconds: 123),
            new Step(Command("noop"), Accepted: false),
            new Step(Command("claim"), DecisionMilliseconds: 20, Verify: state =>
            {
                Assert.Equal(RunPhase.Encounter, state.Phase);
                Assert.Equal(1, state.Encounters.Single().Data.As<EventData>("event").Claims);
                Assert.Equal(2, state.NextEntityId);
                Assert.Equal(9990, state.TimerMs);
            }),
            new Step(Command("reject"), Accepted: false),
            new Step(Command("claim")),
            new Step(Command("claim"), Accepted: false),
        }, () => new EncounterRegistry().Register("event", new EventHandler()));
        Assert.Equal(RunPhase.Ended, session.State.Phase);
        Assert.Equal("claimed", session.State.Encounters.Single().Outcome);
        Assert.Equal(2, session.State.Encounters.Single().Data.As<EventData>("event").Claims);
        Assert.Equal(3, session.State.NextEntityId);
    }

    [Fact]
    public void Battle_variant_keeps_undo_across_save_and_replay()
    {
        var definition = new RunDefinition
        {
            StartX = 0,
            Encounters = new() { new() { Id = "battle", Kind = "battle", X = 1, Y = 1,
                Parameters = RunJson.Data(new BattleParameters
                {
                    Fen = Fen.StartPosition, StandardRules = true,
                    Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 1000, QuiescenceDepth = 1 },
                }) } },
        };
        var move = RunCommand.Create("battle.move", new BattleMove(12, 28), "battle");
        var undo = RunCommand.Create("battle.undo", new { }, "battle");
        EncounterContractHarness.Verify(42, definition, new[]
        {
            new Step(Enter), new Step(undo, Accepted: false),
            new Step(move, DecisionMilliseconds: 123),
            new Step(undo, Verify: state => Assert.Equal(1, state.UndosUsed)),
            new Step(move),
            new Step(RunCommand.Create("battle.resign", new { }, "battle"),
                Verify: state => Assert.Equal("enemy", state.Encounters.Single().Outcome)),
            new Step(move, Accepted: false),
        });
    }

    // Prove that the harness detects a handler depending on process-local history:
    // restoring at the decision point creates a fresh handler, so the next roll differs.
    private sealed class HiddenStateHandler : IEncounterHandler
    {
        private int _claims;
        public string Version => "broken-test-v1";
        public EncounterDefinition Resolve(EncounterDefinition definition) => definition;
        public StatePayload Generate(EncounterDefinition definition, ulong seed) => StatePayload.From("event", 0);
        public void Enter(EncounterContext context) { }
        public void Execute(EncounterContext context, RunCommand command)
        {
            if (command.Type == "reject") throw new CommandRejectedException("Rejected.");
            context.Encounter.Data = StatePayload.From("event", ++_claims);
        }
    }

    [Fact]
    public void Harness_detects_hidden_handler_state_on_continuation()
    {
        Assert.ThrowsAny<XunitException>(() => EncounterContractHarness.Verify(42, EventDefinition(), new[]
        {
            new Step(Enter), new Step(Command("reject"), Accepted: false),
            new Step(Command("claim")), new Step(Command("claim")),
        }, () => new EncounterRegistry().Register("event", new HiddenStateHandler())));
    }
}
