using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Engine.Rules;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

public class ChimneyCornerContractTests
{
    private static BattleState Battle(RunState state) => state.Encounters.Single().Data.As<BattleState>("battle");
    private static RunCommand Command(string type) => RunCommand.Create(type, new { }, "chimney-corner");
    private static RunCommand LegalMove(RunState state)
    {
        var board = GameState.Restore(Battle(state).Position, ContentLibrary.CreateCatalog());
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(board, moves);
        var move = moves[0];
        return RunCommand.Create("battle.move", new BattleMove(move.From, move.To, move.Promotion), "chimney-corner");
    }

    /// <summary>The map's rooftop (run/prototype.json, kind "rooftop"), alone on a 3x3 map one step away.</summary>
    private static RunDefinition Rooftop()
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        var map = RunJson.Read<RunDefinition>(File.ReadAllText(Path.Combine(dir, "run", "prototype.json")));
        var rooftop = map.Encounters.Single(e => e.Kind == "rooftop");
        Assert.Equal("chimney-corner", rooftop.Id);
        return new RunDefinition { Width = 3, Height = 3, StartX = 0, Encounters = new() { rooftop with { X = 1, Y = 1 } } };
    }

    [Theory]
    [InlineData(1UL)]
    [InlineData(42UL)]
    public void Rooftop_is_an_ordinary_battle_with_save_replay_undo_and_leave(ulong seed)
    {
        var definition = Rooftop();
        var parameters = RunJson.Decode<BattleParameters>(definition.Encounters.Single().Parameters);
        Assert.Null(parameters.BoardEffects);
        Assert.Equal(0, parameters.Ai.TimeBudgetMs);
        Assert.Null(parameters.Enemy.StartingAbilities);
        EncounterContractHarness.Verify(seed, definition, new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(1, 1))),
            new Step(Command("battle.undo"), Accepted: false),
            new Step(RunCommand.Create("battle.move", new BattleMove(-1, -1), "chimney-corner"), Accepted: false),
            new Step(LegalMove, Verify: state =>
            {
                Assert.Equal(Side.White, Battle(state).Position.SideToMove);
                Assert.Equal(2, Battle(state).Position.History.Length);
            }),
            new Step(Command("battle.undo"), Verify: state =>
            {
                Assert.Empty(Battle(state).Position.History);
                Assert.Equal(1, state.UndosUsed);
            }),
            new Step(LegalMove),
            new Step(LegalMove),
            new Step(Command("battle.resign"), Verify: state =>
            {
                Assert.Equal("enemy", state.Encounters.Single().Outcome);
                Assert.Equal(RunPhase.Ended, state.Phase);
            }),
            new Step(Command("battle.undo"), Accepted: false),
        });
    }
}
