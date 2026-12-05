using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Rules;
using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

/// <summary>The street urchins' game (run/prototype.json, "gutter-game"): on a 6x7 board, a passerby tosses a coin onto
/// the centre rank before the first move, and a king that starts its turn on it wins.</summary>
public class GutterGameTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static RunDefinition Prototype()
    {
        string dir = System.AppContext.BaseDirectory;
        while (!System.IO.File.Exists(System.IO.Path.Combine(dir, "run", "prototype.json"))) dir = System.IO.Path.GetDirectoryName(dir)!;
        return RunJson.Read<RunDefinition>(System.IO.File.ReadAllText(System.IO.Path.Combine(dir, "run", "prototype.json")));
    }

    private static EncounterState Gutter(RunSession s) => s.State.Encounters.Single(e => e.Definition.Id == "gutter-game");

    private static GameState Board(RunSession s)
    {
        var encounter = Gutter(s);
        BattleHandler.CreateBoardEffects(Catalog, RunJson.Decode<BattleParameters>(encounter.Definition.Parameters));
        return GameState.Restore(encounter.Data.As<BattleState>("battle").Position, Catalog);
    }

    private static int Coin(GameState s) => Enumerable.Range(0, s.Area).SingleOrDefault(sq => s.TileAt(sq).Def == CoinTile.Instance, -1);

    [Theory]
    [InlineData(1UL)]
    [InlineData(2UL)]
    [InlineData(3UL)]
    public void The_coin_is_on_the_centre_rank_before_the_first_move_and_the_game_replays_identically(ulong seed)
    {
        var definition = Prototype();
        var gutter = definition.Encounters.Single(e => e.Id == "gutter-game");
        var session = RunSession.Start(seed, definition);
        Assert.True(session.Execute(RunCommand.Create("world.move", new WorldMove(gutter.X, gutter.Y))).Accepted);

        // You play a plain, greedy game: a strong king-runner would always win, so this checks the rules, not the balance.
        var you = new AgentFactory().Create(AgentProfile.Casual with { BlunderChance = 0, RootNoise = 0, MaxDepth = 2, NodeBudget = 20000 });
        var opening = Board(session);
        Assert.Equal((6, 7), (opening.Width, opening.Height));
        // The coin is down before anyone moves, on an empty square of the centre rank (rank 4).
        int coinAt = Coin(opening);
        Assert.NotEqual(-1, coinAt);
        Assert.Equal(3, opening.RankOf(coinAt));
        // The centre rank is no-man's land: both armies start three ranks deep.
        Assert.All(Enumerable.Range(0, opening.Width), x => Assert.Null(opening.PieceAt(opening.Sq(x, 3))));
        for (int turn = 0; turn < 60 && Gutter(session).Status != EncounterStatus.Completed; turn++)
        {
            var board = Board(session);
            // It stays put until a king picks it up: no second toss.
            Assert.Contains(Coin(board), new[] { coinAt, -1 });
            var move = you.Decide(board.Clone()).Move!.Value;
            Assert.True(session.Execute(RunCommand.Create("battle.move", new BattleMove(move.From, move.To, move.Promotion), "gutter-game")).Accepted);
        }
        var replay = RunSession.Replay(RunJson.Read<RunTrace>(RunJson.Write(session.Trace)));
        Assert.Equal(RunJson.Hash(session.State), RunJson.Hash(replay.State));
    }

    [Fact]
    public void Your_king_on_the_coin_wins_the_encounter()
    {
        var definition = new RunDefinition
        {
            Width = 3, Height = 3, StartX = 0,
            Encounters = new()
            {
                new() { Id = "gutter-game", Name = "The Gutter Game", Kind = "urchins", X = 1, Y = 1,
                    Parameters = RunJson.Data(new BattleParameters
                    {
                        Fen = "4k1/6/6/6/1K4/6 w - - 0 1",
                        Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 1000, QuiescenceDepth = 1 },
                        BoardEffects = new()
                        {
                            System.Text.Json.JsonDocument.Parse("""
                                { "condition": { "type": "GameStart" },
                                  "effect": { "type": "RandomTiles", "params": { "count": 1, "tile": "coin", "cause": "coin-toss", "squares": ["c3"] } } }
                                """).RootElement.Clone(),
                        },
                    }) },
            },
        };
        var session = RunSession.Start(5, definition);
        session.Execute(RunCommand.Create("world.move", new WorldMove(1, 1)));
        var board = Board(session);
        int b2 = board.Sq(1, 1), c3 = board.Sq(2, 2);
        Assert.Equal(c3, Coin(board));
        // The enemy replies at once (nothing it has can reach c3), and your next turn starts on the coin.
        Assert.True(session.Execute(RunCommand.Create("battle.move", new BattleMove(b2, c3), "gutter-game")).Accepted);
        Assert.Equal(EncounterStatus.Completed, Gutter(session).Status);
        Assert.Equal("player", Gutter(session).Outcome);
        Assert.True(Board(session).HasWon(Side.White));
    }
}
