using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Encounters;
using RogueChess.Runs;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>The regular enemy: a plain battle (no board effects) whose army may buy any piece and any power.</summary>
public class RegularEncounterTests
{
    private static BattleParameters Regular(int pieces = 20, int powers = 6) => new()
    {
        Width = 6, Height = 6,
        Player = new() { PieceValue = 10, MinimumPawns = 4, RequiredPieces = new[] { "knight", "bishop" } },
        Enemy = new() { PieceValue = pieces, AbilityValue = powers, MinimumPawns = 3 },
        Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 2000, QuiescenceDepth = 1 },
    };
    private static RunDefinition Definition() => new()
    {
        StartX = 0,
        Encounters = new() { new() { Id = "regular-1", Name = "Regular enemy", Kind = "regular", X = 1, Y = 1,
            Parameters = RunJson.Data(Regular()) } },
    };

    [Fact]
    public void Regular_is_a_registered_kind_and_starts_with_no_board_effects()
    {
        var session = RunSession.Start(5, Definition());
        var regular = session.State.Encounters.Single();
        Assert.Null(RunJson.Decode<BattleParameters>(regular.Definition.Parameters).BoardEffects);
        Assert.Contains("regular", session.Trace.Header.Handlers.Keys);
    }

    [Fact]
    public void Regular_enemy_may_buy_any_piece_or_power()
    {
        var catalog = ContentLibrary.CreateCatalog();
        var pieces = new HashSet<string>();
        var powers = new HashSet<string>();
        for (ulong seed = 0; seed < 60; seed++)
            foreach (var piece in EncounterGenerator.GenerateArmy(Regular().Enemy, catalog, seed))
            {
                pieces.Add(piece.Def.Id);
                foreach (var a in piece.Abilities) powers.Add(a.Id);
            }
        // Every buyable piece shows up, and many different powers.
        foreach (var def in catalog.Pieces.Where(p => !p.IsRoyal && p.Value > 0 && p.Value <= 20)) Assert.Contains(def.Id, pieces);
        Assert.True(powers.Count >= 5, $"only {powers.Count} powers bought");
    }

    [Fact]
    public void Regular_encounter_obeys_the_contract()
    {
        var enter = RunCommand.Create("world.move", new WorldMove(1, 1));
        var resign = RunCommand.Create("battle.resign", new { }, "regular-1");
        var illegal = RunCommand.Create("battle.move", new BattleMove(0, 35), "regular-1");
        var session = EncounterContractHarness.Verify(9, Definition(), new[]
        {
            new Step(enter, Verify: s => Assert.Equal(RunPhase.Encounter, s.Phase)),
            new Step(illegal, Accepted: false),
            new Step(resign, Verify: s => Assert.Equal("enemy", s.Encounters.Single().Outcome)),
            new Step(resign, Accepted: false),
        });
        Assert.Equal(EncounterStatus.Completed, session.State.Encounters.Single().Status);
    }
}
