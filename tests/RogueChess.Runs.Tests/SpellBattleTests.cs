using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.Spells;
using RogueChess.Engine.Core;
using RogueChess.Engine.Encounters;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using RogueChess.Runs;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>Spells in a run battle: the player's Net Thrower banks a Throw Net every 4th turn, casting it is a
/// <c>battle.move</c> with <see cref="BattleMove.Spell"/> that keeps the player's turn, and an enemy that casts
/// one keeps playing until its turn passes.</summary>
public class SpellBattleTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();
    private static RunCommand Enter => RunCommand.Create("world.move", new WorldMove(1, 1));

    private static RunDefinition Definition(RunInventory player, ArmySpec enemy) => new()
    {
        StartX = 0,
        Inventory = player.ToPayload(),
        Encounters = new() { new() { Id = "battle", Kind = "battle", X = 1, Y = 1,
            Parameters = RunJson.Data(new BattleParameters
            {
                Width = 6, Height = 6, Enemy = enemy,
                Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 1500, QuiescenceDepth = 1 },
            }) } },
    };

    /// <summary>The default case with a Net Thrower knight.</summary>
    private static readonly RunInventory NetThrowerArmy = RunInventory.Default() with
    {
        Pieces = RunInventory.Default().Pieces.Select(p => p.Piece == "knight" ? p with { Abilities = new[] { "net-thrower" } } : p).ToList(),
    };
    private static readonly ArmySpec PlainEnemy = new() { PieceValue = 8, MinimumPawns = 3, Pieces = new[] { "pawn", "knight", "bishop" } };

    private static GameState Board(RunState state)
        => GameState.Restore(state.Encounters.Single().Data.As<BattleState>("battle").Position, Catalog);

    private static RunCommand Move(Move m) => RunCommand.Create("battle.move",
        new BattleMove(m.From, m.To, m.Promotion, m.Is(MoveFlags.Free), m.IsSpell), "battle");

    /// <summary>The player's first legal quiet move (no captures, no spells) by a piece without abilities, so the game
    /// goes on and the spell carrier stays home.</summary>
    private static RunCommand QuietMove(RunState state)
    {
        var board = Board(state);
        var legal = new List<Move>();
        MoveGenerator.GenerateLegal(board, legal);
        return Move(legal.First(m => !m.IsFreeAction && !m.IsCapture && !m.Is(MoveFlags.Ability)
            && board.PieceAt(m.From) is { Abilities.Count: 0, Def.IsRoyal: false } && !Hangs(board, m)));
    }

    /// <summary>Whether the enemy could take the piece on its new square right after <paramref name="move"/>.</summary>
    private static bool Hangs(GameState board, Move move)
    {
        var after = board.Clone();
        if (!Game.PlayTurn(after, move).Accepted) return true;
        var replies = new List<Move>();
        MoveGenerator.GenerateLegal(after, replies);
        return replies.Any(r => r.IsCapture && r.To == move.To);
    }

    private static RunCommand FirstCast(RunState state)
    {
        var board = Board(state);
        var legal = new List<Move>();
        MoveGenerator.GenerateLegal(board, legal);
        return Move(legal.First(m => m.IsSpell));
    }

    private static RunCommand CastAt(int target) => RunCommand.Create("battle.move", new BattleMove(-1, target, Spell: true), "battle");

    private static void YourMove(RunState state)
    {
        var e = state.Encounters.Single();
        Assert.True(e.Status == EncounterStatus.Completed || Board(state).SideToMove == Side.White);
    }

    [Fact]
    public void A_cast_spell_keeps_the_turn_and_replays_exactly()
    {
        int target = -1;
        EncounterContractHarness.Verify(7, Definition(NetThrowerArmy, PlainEnemy), new[]
        {
            new Step(Enter, Verify: state => Assert.Contains(Board(state).PiecesOnBoard(Side.White),
                p => p.HasAbility(PeriodicSpellGenerator.NetThrower))),
            new Step(CastAt(0), Accepted: false), // no spell yet
            new Step(QuietMove), new Step(QuietMove), new Step(QuietMove, Verify: s => Assert.Null(Board(s).Spell(Side.White))),
            new Step(QuietMove, Verify: s => Assert.Same(ThrowNetSpell.Instance, Board(s).Spell(Side.White))),
            new Step(s =>
            {
                var cast = FirstCast(s);
                target = RunJson.Decode<BattleMove>(cast.Parameters).To;
                return cast;
            }, Verify: s =>
            {
                var board = Board(s);
                Assert.Equal(Side.White, board.SideToMove); // still your move
                Assert.Null(board.Spell(Side.White));
                Assert.True(board.PieceAt(target)!.HasAbility(TrappedAbility.Instance));
            }),
            new Step(s => CastAt(target), Accepted: false), // the bank is empty
            new Step(RunCommand.Create("battle.undo", new { }, "battle"), Verify: s =>
            {
                var board = Board(s);
                Assert.Same(ThrowNetSpell.Instance, board.Spell(Side.White));
                Assert.False(board.PieceAt(target)!.HasAbility(TrappedAbility.Instance));
            }),
            new Step(FirstCast, Verify: YourMove),
            new Step(QuietMove, Verify: YourMove),
            new Step(RunCommand.Create("battle.resign", new { }, "battle"),
                Verify: s => Assert.Equal("enemy", s.Encounters.Single().Outcome)),
        });
    }

    [Fact]
    public void An_enemy_that_casts_a_spell_still_hands_the_turn_back()
    {
        var enemy = PlainEnemy with { StartingAbilities = new[] { "net-thrower" }, StartingAbilityPieces = new[] { "knight", "bishop" } };
        var player = RunInventory.Default();
        var session = RunSession.Start(2, Definition(player, enemy));
        session.Execute(Enter);
        bool netted = false;
        for (int turn = 0; turn < 30 && session.State.Encounters.Single().Status != EncounterStatus.Completed; turn++)
        {
            var you = new AgentFactory().Create(AgentProfile.Casual with { TimeBudgetMs = 0, NodeBudget = 4000, Seed = (ulong)turn + 1 });
            var result = session.Execute(Move(you.Decide(Board(session.State)).Move!.Value));
            Assert.True(result.Accepted, result.Reason);
            YourMove(session.State);
            netted |= Board(session.State).PiecesOnBoard(Side.White).Any(p => p.HasAbility(TrappedAbility.Instance));
        }
        Assert.True(netted, "the enemy never cast its net");
    }
}
