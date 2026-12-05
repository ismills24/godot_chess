using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>The coin (the street urchins' stake): a king that starts its side's turn on it wins outright.</summary>
public class CoinTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();
    private static GameState Rogue(string fen) => Fen.Parse(fen, RuleSet.Rogue);
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece? At(GameState s, string name) => s.PieceAt(Sq(s, name));

    private static GameState WithCoin(string fen, string square)
    {
        var s = Rogue(fen);
        s.SetTile(Sq(s, square), CoinTile.Instance);
        s.ClearHistory();
        return s;
    }

    private static TurnResult Play(GameState s, string move)
    {
        var m = MoveText.FindLegal(s, move) ?? throw new InvalidOperationException($"{move} is not legal");
        var result = Game.PlayTurn(s, m, new ResolveOptions(Trace: true));
        Assert.True(result.Accepted, result.RejectReason);
        Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
        return result;
    }

    [Fact]
    public void A_king_that_starts_its_turn_on_the_coin_wins_it()
    {
        var s = WithCoin("6k1/8/8/8/8/8/1K6/8 w - - 0 1", "c3");
        Play(s, "b2c3");
        // Landing isn't enough: Black gets a reply first.
        Assert.Equal(GameOutcome.Ongoing, s.Rules.Evaluate(s));
        Assert.Equal(CoinTile.Instance, s.TileAt(Sq(s, "c3")).Def);

        Play(s, "g8h8");
        Assert.True(s.HasWon(Side.White));
        Assert.False(s.HasWon(Side.Black));
        Assert.Equal(GameOutcome.WhiteWins, s.Rules.Evaluate(s));
        Assert.True(s.TileAt(Sq(s, "c3")).Def.IsDefault); // the king pocketed it
        Assert.Equal("king", At(s, "c3")!.Def.Id);
    }

    [Fact]
    public void A_king_on_a_guarded_coin_is_taken_before_it_can_claim_it()
    {
        // Black's rook on c8 guards the coin on c3: a king that steps there is captured in the reply.
        var s = WithCoin("2r3k1/8/8/8/8/8/1K6/8 w - - 0 1", "c3");
        Play(s, "b2c3");
        Play(s, "c8c3");
        Assert.False(s.HasWon(Side.White));
        Assert.Equal(GameOutcome.BlackWins, s.Rules.Evaluate(s));
    }

    [Fact]
    public void Undo_takes_the_win_and_the_coin_back()
    {
        var s = WithCoin("6k1/8/8/8/8/8/1K6/8 w - - 0 1", "c3");
        string before = s.Dump();
        ulong hash = s.Hash;
        int mark = s.UndoDepth;
        Play(s, "b2c3");
        Play(s, "g8h8");
        Assert.True(s.HasWon(Side.White));
        s.UndoTo(mark);

        Assert.Equal(before, s.Dump());
        Assert.Equal(hash, s.Hash);
        Assert.False(s.HasWon(Side.White));
        Assert.Equal(CoinTile.Instance, s.TileAt(Sq(s, "c3")).Def);
    }

    [Fact]
    public void Other_pieces_can_stand_on_the_coin_and_a_king_capturing_one_wins()
    {
        // A knight on the coin does nothing, even when its side's turn starts there: the coin stays under it.
        var t = WithCoin("6k1/8/8/8/2n5/8/1K6/8 b - - 0 1", "e3");
        Play(t, "c4e3");
        Play(t, "b2b3");
        Assert.Equal(GameOutcome.Ongoing, t.Rules.Evaluate(t));
        Assert.Equal(CoinTile.Instance, t.TileAt(Sq(t, "e3")).Def);
        Assert.False(t.HasWon(Side.White) || t.HasWon(Side.Black));

        // Black's knight stands on the coin on c3; White's king takes it there and, after Black's reply, wins.
        var u = WithCoin("6k1/8/8/8/8/2n5/1K6/8 w - - 0 1", "c3");
        Play(u, "b2c3");
        Play(u, "g8h8");
        Assert.Equal(GameOutcome.WhiteWins, u.Rules.Evaluate(u));
    }

    [Fact]
    public void A_win_on_the_coin_survives_a_snapshot_and_a_board_without_one_writes_no_win_state()
    {
        var s = WithCoin("6k1/8/8/8/8/8/1K6/8 w - - 0 1", "c3");
        var quiet = JsonSerializer.Serialize(s.Capture());
        Assert.DoesNotContain("\"Won\"", quiet);
        Play(s, "b2c3");
        Play(s, "g8h8");

        var restored = GameState.Restore(s.Capture(), Catalog);
        Assert.True(restored.HasWon(Side.White));
        Assert.Equal(s.Hash, restored.Hash);
        Assert.Equal(GameOutcome.WhiteWins, restored.Rules.Evaluate(restored));
    }

    private static readonly AgentProfile Careful = AgentProfile.Casual with { BlunderChance = 0, RootNoise = 0, ChoiceMargin = 0, TimeBudgetMs = 0 };

    private static Move Decide(GameState s) => new AgentFactory().Create(Careful).Decide(s.Clone()).Move!.Value;

    [Fact]
    public void The_ai_steps_onto_a_safe_coin_but_not_a_guarded_one()
    {
        var safe = WithCoin("8/6k1/8/8/8/8/8/K7 b - - 0 1", "g6");
        Assert.Equal("g7g6", MoveText.Format(safe, Decide(safe)));

        // White's rook on g1 guards g6: stepping there would only get the king taken.
        var guarded = WithCoin("8/6k1/8/8/8/8/8/K5R1 b - - 0 1", "g6");
        Assert.NotEqual("g7g6", MoveText.Format(guarded, Decide(guarded)));
    }

    [Fact]
    public void The_ai_guards_the_coin_when_the_enemy_king_is_a_step_away()
    {
        // White's king on c3 is one step from the coin on d4. Black's rook must cover d4 now, or Kd4 wins.
        var s = WithCoin("r6k/8/8/8/8/2K5/8/8 b - - 0 1", "d4");
        Play(s, MoveText.Format(s, Decide(s)));
        Play(s, "c3d4");
        var replies = new List<Move>();
        MoveGenerator.GenerateLegal(s, replies);
        Assert.Contains(replies, m => m.To == Sq(s, "d4") && m.IsCapture);
    }

    [Fact]
    public void The_ai_walks_its_king_toward_a_far_coin()
    {
        var far = WithCoin("7k/8/8/8/8/8/8/K7 b - - 0 1", "d4");
        Assert.Equal(Sq(far, "g7"), Decide(far).To);
    }

    [Fact]
    public void A_passerby_tosses_the_coin_onto_an_empty_middle_square_once()
    {
        using var doc = JsonDocument.Parse("""
        { "name": "Coin toss", "condition": { "type": "TurnDelay", "params": { "turnNumber": 2 } },
          "effect": { "type": "RandomTiles", "params": { "count": 1, "tile": "coin", "cause": "coin-toss",
            "squares": ["a3", "b3", "c3", "d3", "e3", "f3", "a4", "b4", "c4", "d4", "e4", "f4"] } } }
        """);
        var (def, vars) = Catalog.FindBoardEffect("RandomTiles")!(doc.RootElement);
        for (ulong seed = 1; seed <= 20; seed++)
        {
            var s = Rogue("2k3/pp4/6/6/PP4/2K3 w - - 0 1");
            s.AddGlobal(def, vars);
            s.SeedRandom(seed);
            s.ClearHistory();
            Play(s, "a2a3");
            Assert.DoesNotContain(Enumerable.Range(0, s.Area), sq => s.TileAt(sq).Def == CoinTile.Instance);
            var result = Play(s, "a5a4");
            var coins = Enumerable.Range(0, s.Area).Where(sq => s.TileAt(sq).Def == CoinTile.Instance).ToList();
            var placed = Assert.Single(coins);
            Assert.InRange(s.RankOf(placed), 2, 3);
            Assert.Null(s.PieceAt(placed));
            Assert.Single(RandomTilesEffect.Placements(result.Trace!, "coin-toss"));
            // Only once.
            Play(s, "b2b3");
            Play(s, "b5b4");
            Assert.Single(Enumerable.Range(0, s.Area), sq => s.TileAt(sq).Def == CoinTile.Instance);
        }
    }

    [Fact]
    public void A_game_start_toss_puts_the_coin_down_before_the_first_move_and_only_then()
    {
        using var doc = JsonDocument.Parse("""
        { "name": "Coin toss", "condition": { "type": "GameStart" },
          "effect": { "type": "RandomTiles", "params": { "count": 1, "tile": "coin", "cause": "coin-toss",
            "squares": ["a4", "b4", "c4", "d4", "e4", "f4"] } } }
        """);
        var (def, vars) = Catalog.FindBoardEffect("RandomTiles")!(doc.RootElement);
        for (ulong seed = 1; seed <= 20; seed++)
        {
            var s = Rogue("2k3/pp4/6/6/6/PP4/2K3 w - - 0 1");
            s.AddGlobal(def, vars);
            s.SeedRandom(seed);
            Assert.DoesNotContain(Enumerable.Range(0, s.Area), sq => s.TileAt(sq).Def == CoinTile.Instance);
            var trace = Game.BeginGame(s, new ResolveOptions(Trace: true));
            s.ClearHistory();
            int coin = Assert.Single(Enumerable.Range(0, s.Area), sq => s.TileAt(sq).Def == CoinTile.Instance);
            Assert.Equal(3, s.RankOf(coin));
            Assert.Single(RandomTilesEffect.Placements(trace!, "coin-toss"));
            // Later turn starts and ends don't toss again.
            foreach (var move in new[] { "a2a3", "a6a5", "b2b3", "b6b5" }) Play(s, move);
            Assert.Single(Enumerable.Range(0, s.Area), sq => s.TileAt(sq).Def == CoinTile.Instance);
        }
    }

    [Fact]
    public void Random_games_with_coins_keep_the_hash_and_unwind_exactly()
    {
        var rng = new Random(77);
        for (int game = 0; game < 40; game++)
        {
            var s = Rogue("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w - - 0 1");
            foreach (var sq in new[] { "c2", "f7" }) s.GrantAbility(At(s, sq)!, ExplodingAbility.Instance);
            foreach (var sq in new[] { "b1", "g8" }) s.GrantAbility(At(s, sq)!, BouncerAbility.Instance);
            foreach (var sq in new[] { "d4", "e5", "c4", "f5" }) s.SetTile(Sq(s, sq), CoinTile.Instance);
            s.SetTile(Sq(s, "e4"), SlipperyTile.Instance);
            s.ClearHistory();

            string start = s.Dump();
            ulong hash = s.Hash;
            int mark = s.UndoDepth;
            var moves = new List<Move>();
            for (int ply = 0; ply < 120 && s.Rules.Evaluate(s) == GameOutcome.Ongoing; ply++)
            {
                moves.Clear();
                MoveGenerator.GenerateLegal(s, moves);
                // Prefer king moves so kings actually reach the coins.
                var kings = moves.Where(m => s.PieceAt(m.From)!.Def.IsRoyal).ToList();
                var pool = kings.Count > 0 && rng.Next(2) == 0 ? kings : moves;
                Assert.True(Game.PlayTurn(s, pool[rng.Next(pool.Count)]).Accepted);
                Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
            }
            s.UndoTo(mark);
            Assert.Equal(start, s.Dump());
            Assert.Equal(hash, s.Hash);
        }
    }
}
