using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.Spells;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;

namespace RogueChess.Engine.Tests;

/// <summary>
/// Spells: a side banks at most one spell (a new one replaces it) and casts it as a free action, without ending its
/// turn. Spell generators are power-ups that bank them; the Net Thrower banks a Throw Net at the end of every 4th
/// turn of its owner. Throw Net traps an enemy piece that isn't a king.
/// </summary>
public class SpellTests
{
    private static GameState Rogue(string fen) => Fen.Parse(fen, RuleSet.Rogue);
    private static int Sq(IBoardView s, string name) => MoveText.ParseSquare(s, name);
    private static Piece Must(GameState s, string name) => s.PieceAt(Sq(s, name)) ?? throw new InvalidOperationException($"no piece on {name}");

    private static List<string> Moves(GameState s)
    {
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(s, moves);
        return moves.Select(m => MoveText.Format(s, m)).ToList();
    }

    private static TurnResult Play(GameState s, string text)
    {
        var m = MoveText.FindLegal(s, text) ?? throw new InvalidOperationException($"{text} is not legal: {string.Join(" ", Moves(s))}");
        var result = Game.PlayTurn(s, m, new ResolveOptions(Trace: true));
        Assert.True(result.Accepted, result.RejectReason);
        Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
        return result;
    }

    // White: king f1, knight b1 with Net Thrower. Black: king a6, pawn c5, knight e5.
    private const string Board = "k5/2p1n1/6/6/6/1N3K w - - 0 1";

    private static GameState WithNetThrower(string fen = Board, string at = "b1")
    {
        var s = Rogue(fen);
        s.GrantAbility(Must(s, at), PeriodicSpellGenerator.NetThrower);
        s.ClearHistory();
        return s;
    }

    /// <summary>Shuffle: White's king steps f1-f2-f1, Black's a6-b6-a6, <paramref name="whiteTurns"/> White turns in all.</summary>
    private static void PassTurns(GameState s, int whiteTurns)
    {
        for (int i = 0; i < whiteTurns; i++)
        {
            Play(s, s.PieceAt(Sq(s, "f1")) is { Def.IsRoyal: true } ? "f1f2" : "f2f1");
            Play(s, s.PieceAt(Sq(s, "a6")) is { Def.IsRoyal: true } ? "a6b6" : "b6a6");
        }
    }

    [Fact]
    public void The_net_thrower_and_throw_net_are_registered()
    {
        var catalog = ContentLibrary.CreateCatalog();
        Assert.Same(PeriodicSpellGenerator.NetThrower, catalog.FindAbility("net-thrower"));
        Assert.Same(ThrowNetSpell.Instance, PeriodicSpellGenerator.NetThrower.Spell);
        Assert.Same(ThrowNetSpell.Instance, Spells.FromId("throw-net"));
        Assert.Same(ThrowNetSpell.Instance, Spells.FromCode(ThrowNetSpell.Instance.Code));
        Assert.Null(Spells.FromCode(0));
        Assert.Equal(Spells.All.Count, Spells.All.Select(x => x.Code).Distinct().Count());
    }

    [Fact]
    public void The_net_thrower_banks_a_throw_net_at_the_end_of_every_fourth_turn()
    {
        var s = WithNetThrower();
        PassTurns(s, 3);
        Assert.Null(s.Spell(Side.White));
        Assert.Equal(3, Must(s, "b1").GetAbility(PeriodicSpellGenerator.NetThrower)!.Var(PeriodicSpellGenerator.CountVar));

        Play(s, "f2f1"); // the 4th turn ends: the net arrives
        Assert.Same(ThrowNetSpell.Instance, s.Spell(Side.White));
        Assert.Null(s.Spell(Side.Black));
        Assert.Equal(0, Must(s, "b1").GetAbility(PeriodicSpellGenerator.NetThrower)!.Var(PeriodicSpellGenerator.CountVar));
    }

    [Fact]
    public void Black_turns_do_not_count()
    {
        var s = WithNetThrower();
        PassTurns(s, 2);
        // 2 White turns and 2 Black turns: still 2.
        Assert.Equal(2, Must(s, "b1").GetAbility(PeriodicSpellGenerator.NetThrower)!.Var(PeriodicSpellGenerator.CountVar));
    }

    [Fact]
    public void Throw_net_targets_enemies_but_not_the_king_or_an_already_trapped_piece()
    {
        var s = WithNetThrower();
        s.GiveSpell(Side.White, ThrowNetSpell.Instance);
        var casts = Moves(s).Where(m => m.StartsWith("spell:")).ToList();
        Assert.Equal(new[] { "spell:throw-net@e5", "spell:throw-net@c5" }.OrderBy(x => x), casts.OrderBy(x => x));

        s.GrantAbility(Must(s, "e5"), TrappedAbility.Instance);
        Assert.Equal(new[] { "spell:throw-net@c5" }, Moves(s).Where(m => m.StartsWith("spell:")));
        // Asked directly for the king, an own piece or an empty square, the spell is rejected and stays banked.
        foreach (var target in new[] { "a6", "b1", "d3", "e5" })
        {
            var r = Game.PlayTurn(s, Move.CastSpell(Sq(s, target)));
            Assert.False(r.Accepted, target);
            Assert.Same(ThrowNetSpell.Instance, s.Spell(Side.White));
        }
    }

    [Fact]
    public void Casting_traps_the_target_empties_the_bank_and_keeps_the_turn()
    {
        var s = WithNetThrower();
        s.GiveSpell(Side.White, ThrowNetSpell.Instance);
        int ply = s.Ply;
        Play(s, "spell:throw-net@e5");

        Assert.True(Must(s, "e5").HasAbility(TrappedAbility.Instance));
        Assert.Null(s.Spell(Side.White));
        Assert.Equal(Side.White, s.SideToMove); // a free action: still White's turn
        Assert.Equal(ply, s.Ply);
        Assert.DoesNotContain(Moves(s), m => m.StartsWith("spell:"));
        // The free action doesn't count as a turn for the generator either.
        Assert.Equal(0, Must(s, "b1").GetAbility(PeriodicSpellGenerator.NetThrower)!.Var(PeriodicSpellGenerator.CountVar));

        Play(s, "b1c3"); // then White moves normally
        Assert.Equal(Side.Black, s.SideToMove);
        // The netted knight can't move.
        var black = new List<Move>();
        MoveGenerator.GenerateLegal(s, black);
        Assert.DoesNotContain(black, m => m.From == Sq(s, "e5"));
    }

    [Fact]
    public void Casting_with_no_spell_is_rejected()
    {
        var s = WithNetThrower();
        Assert.DoesNotContain(Moves(s), m => m.StartsWith("spell:"));
        Assert.False(Game.PlayTurn(s, Move.CastSpell(Sq(s, "e5"))).Accepted);
    }

    [Fact]
    public void A_new_spell_replaces_the_banked_one_and_a_bank_holds_one()
    {
        var s = WithNetThrower();
        s.GiveSpell(Side.White, ThrowNetSpell.Instance);
        PassTurns(s, 4); // a second net is generated while one is banked
        Assert.Same(ThrowNetSpell.Instance, s.Spell(Side.White));
        Play(s, "spell:throw-net@c5");
        Assert.Null(s.Spell(Side.White)); // one cast and the bank is empty: the old net was replaced, not stacked
    }

    [Fact]
    public void Two_generators_on_one_side_share_the_single_bank()
    {
        var s = WithNetThrower();
        s.GrantAbility(Must(s, "f1"), PeriodicSpellGenerator.NetThrower);
        PassTurns(s, 4);
        Assert.Same(ThrowNetSpell.Instance, s.Spell(Side.White));
        Play(s, "spell:throw-net@c5");
        Assert.Null(s.Spell(Side.White));
    }

    [Fact]
    public void The_banked_spell_survives_its_generator_dying()
    {
        // Black's rook on b5 takes the net thrower on b1 after the spell is banked.
        var s = WithNetThrower("k5/1rp1n1/6/6/6/1N3K w - - 0 1");
        s.GiveSpell(Side.White, ThrowNetSpell.Instance);
        Play(s, "f1f2");
        Play(s, "b5b1");
        Assert.Equal(Side.Black, Must(s, "b1").Side);
        Assert.Same(ThrowNetSpell.Instance, s.Spell(Side.White));
    }

    [Fact]
    public void Undo_restores_the_bank_and_the_hash()
    {
        var s = WithNetThrower();
        s.GiveSpell(Side.White, ThrowNetSpell.Instance);
        ulong hash = s.Hash;
        int mark = s.UndoDepth;
        Play(s, "spell:throw-net@e5");
        Assert.NotEqual(hash, s.Hash);
        s.UndoTo(mark);
        Assert.Equal(hash, s.Hash);
        Assert.Same(ThrowNetSpell.Instance, s.Spell(Side.White));
        Assert.False(Must(s, "e5").HasAbility(TrappedAbility.Instance));
    }

    [Fact]
    public void The_bank_survives_a_snapshot_round_trip_and_an_empty_bank_writes_nothing()
    {
        var catalog = ContentLibrary.CreateCatalog();
        var s = WithNetThrower();
        Assert.Null(s.Capture().Spells);
        s.GiveSpell(Side.Black, ThrowNetSpell.Instance);
        var snapshot = s.Capture();
        Assert.Equal(new[] { "", "throw-net" }, snapshot.Spells);
        var restored = GameState.Restore(snapshot, catalog);
        Assert.Same(ThrowNetSpell.Instance, restored.Spell(Side.Black));
        Assert.Null(restored.Spell(Side.White));
        Assert.Equal(s.Hash, restored.Hash);
        Assert.Throws<FormatException>(() => GameState.Restore(snapshot with { Spells = new[] { "nope", "" } }, catalog));
    }

    [Fact]
    public void The_ai_nets_a_piece_that_would_take_its_queen()
    {
        // Black's knight on b3 attacks White's queen on a1, which is trapped and can't run: White's best answer
        // is to net the knight.
        var s = Rogue("k5/6/6/1n4/6/Q4K w - - 0 1");
        s.GrantAbility(Must(s, "a1"), TrappedAbility.Instance);
        s.GiveSpell(Side.White, ThrowNetSpell.Instance);
        s.ClearHistory();
        var agent = new AgentFactory().Create(AgentProfile.Casual with { TimeBudgetMs = 0, NodeBudget = 20000, BlunderChance = 0, RootNoise = 0, ChoiceMargin = 0 });
        var move = agent.Decide(s.Clone()).Move;
        Assert.NotNull(move);
        Assert.Equal("spell:throw-net@b3", MoveText.Format(s, move!.Value));
    }
}
