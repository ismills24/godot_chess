using System;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Engine.Encounters;
using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

/// <summary>The enemy army's case is cut to fit it (EnemyCase).</summary>
public class EnemyCaseTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static GameStateSnapshot Battle(params string[] black)
    {
        var white = new[] { new ArmyPiece(Catalog.FindPiece("king")!, Array.Empty<AbilityDef>()) };
        var army = black.Select(id => new ArmyPiece(Catalog.FindPiece(id)!, Array.Empty<AbilityDef>())).ToList();
        return EncounterGenerator.BuildBattle(white, army, 8, 8, 5).Capture();
    }

    [Theory]
    [InlineData(0, 2)]
    [InlineData(1, 2)]
    [InlineData(4, 2)]
    [InlineData(5, 3)]
    [InlineData(8, 4)]
    [InlineData(9, 5)]
    [InlineData(10, 5)]
    [InlineData(16, 8)]
    [InlineData(20, 10)]
    [InlineData(25, 10)]
    public void The_case_is_the_narrowest_with_a_slot_for_every_piece(int pieces, int columns)
    {
        Assert.Equal(columns, EnemyCase.Columns(pieces));
        if (pieces <= EnemyCase.MaxColumns * EnemyCase.Rows)
            Assert.True(EnemyCase.Columns(pieces) * EnemyCase.Rows >= pieces);
    }

    [Fact]
    public void Eight_pieces_fill_a_case_of_eight_slots_back_rank_in_front()
    {
        var position = Battle("king", "queen", "rook", "knight", "pawn", "pawn", "pawn", "pawn");
        var slots = EnemyCase.Map(position);
        var black = position.Pieces.Where(p => p.Side == Side.Black).ToList();
        Assert.Equal(8, slots.Count);
        Assert.Equal(black.Select(p => p.Id).OrderBy(i => i), slots.Select(s => s.PieceId).OrderBy(i => i));
        // A 2x4 case, every slot used once.
        Assert.Equal(8, slots.Select(s => (s.Col, s.Row)).Distinct().Count());
        Assert.All(slots, s => Assert.InRange(s.Col, 0, 3));
        Assert.All(slots, s => Assert.InRange(s.Row, 0, 1));
        foreach (var slot in slots)
        {
            var piece = black.Single(p => p.Id == slot.PieceId);
            Assert.Equal(piece.Definition, slot.Piece);
            Assert.Equal(piece.Square, slot.Square);
        }
        // The front row holds the pieces furthest back on black's side.
        int Rank(EnemyCaseSlot s) => s.Square / position.Width;
        Assert.True(slots.Where(s => s.Row == 0).Min(Rank) >= slots.Where(s => s.Row == 1).Max(Rank));
    }

    [Fact]
    public void No_black_pieces_no_case()
    {
        var white = new[] { new ArmyPiece(Catalog.FindPiece("king")!, Array.Empty<AbilityDef>()) };
        var position = EncounterGenerator.BuildBattle(white, Array.Empty<ArmyPiece>(), 6, 6, 1).Capture();
        Assert.Empty(EnemyCase.Map(position));
    }
}
