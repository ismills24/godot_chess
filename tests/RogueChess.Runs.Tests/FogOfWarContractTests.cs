using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Core;
using RogueChess.Engine.Rules;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>A battle under fog of war: the fog is presentation only, so the battle plays, saves, undoes and replays as usual.</summary>
public class FogOfWarContractTests
{
    private const string Id = "fog-battle";

    private static BattleState Battle(RunState state) => state.Encounters.Single().Data.As<BattleState>("battle");
    private static GameState Board(RunState state)
    {
        var catalog = ContentLibrary.CreateCatalog();
        BattleHandler.CreateBoardEffects(catalog, RunJson.Decode<BattleParameters>(state.Encounters.Single().Definition.Parameters));
        return GameState.Restore(Battle(state).Position, catalog);
    }

    private static RunCommand LegalMove(RunState state)
    {
        var board = Board(state);
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(board, moves);
        var move = moves.First();
        return RunCommand.Create("battle.move", new BattleMove(move.From, move.To, move.Promotion), Id);
    }

    /// <summary>The map's gutter battle (run/prototype.json, kind "urchins") with fog of war instead of its coin.</summary>
    private static RunDefinition FogBattle(int radius)
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        var map = RunJson.Read<RunDefinition>(File.ReadAllText(Path.Combine(dir, "run", "prototype.json")));
        var gutter = map.Encounters.Single(e => e.Kind == "urchins");
        var parameters = RunJson.Decode<BattleParameters>(gutter.Parameters) with
        {
            BoardEffects = new() { JsonDocument.Parse($$"""
                { "id": "fog", "name": "Fog of war", "condition": { "type": "GameStart" },
                  "effect": { "type": "FogOfWar", "params": { "visionRadius": {{radius}} } } }
                """).RootElement.Clone() },
        };
        return new RunDefinition { Width = 3, Height = 3, StartX = 0,
            Encounters = new() { gutter with { Id = Id, Kind = "battle", X = 1, Y = 1, Parameters = RunJson.Data(parameters) } } };
    }

    [Theory]
    [InlineData(1UL)]
    [InlineData(42UL)]
    public void Fog_battle_plays_saves_undoes_and_replays_like_any_battle(ulong seed)
    {
        static void Fogged(RunState state)
        {
            var board = Board(state);
            Assert.Equal(1, Visibility.VisionRadius(board));
            var visible = Visibility.VisibleSquares(board, Side.White)!;
            // Every white piece's square is seen; at least one black piece starts out of sight (the armies start apart).
            Assert.All(board.PiecesOnBoard(Side.White), p => Assert.True(visible[p.Square]));
            Assert.Contains(board.PiecesOnBoard(Side.Black), p => FogView.IsHidden(board, visible, p.Square));
            // The fog adds nothing to the board.
            Assert.All(Enumerable.Range(0, board.Area), sq => Assert.True(board.TileAt(sq).Def.IsDefault));
        }
        EncounterContractHarness.Verify(seed, FogBattle(1), new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(1, 1)), Verify: Fogged),
            new Step(RunCommand.Create("battle.move", new BattleMove(-1, -1), Id), Accepted: false),
            new Step(LegalMove, Verify: state => Assert.Equal(2, Battle(state).Position.History.Length)),
            new Step(RunCommand.Create("battle.undo", new { }, Id), Verify: state =>
            {
                Assert.Empty(Battle(state).Position.History);
                Fogged(state);
            }),
            new Step(LegalMove),
            new Step(LegalMove),
            new Step(RunCommand.Create("battle.resign", new { }, Id), Verify: state =>
                Assert.Equal("enemy", state.Encounters.Single().Outcome)),
        });
    }

    [Fact]
    public void The_sewer_is_under_fog_of_war_with_vision_radius_1()
    {
        string dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "run", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        var map = RunJson.Read<RunDefinition>(File.ReadAllText(Path.Combine(dir, "run", "prototype.json")));
        var parameters = RunJson.Decode<BattleParameters>(map.Encounters.Single(e => e.Kind == "sewer").Parameters);
        var (def, _) = Assert.Single(BattleHandler.CreateBoardEffects(ContentLibrary.CreateCatalog(), parameters));
        var fog = Assert.IsType<FogOfWarEffect>(((BoardEffectDef)def).Effect);
        Assert.Equal(1, fog.VisionRadius);
    }
}
