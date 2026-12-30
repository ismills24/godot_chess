using System;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Engine.Encounters;
using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

/// <summary>Which board piece came out of which slot of the case (CaseSlots.Map).</summary>
public class CaseSlotsTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static GameState Formation(RunInventory inventory, int width)
    {
        var black = new[] { new ArmyPiece(Catalog.FindPiece("king")!, Array.Empty<AbilityDef>()) };
        var board = EncounterGenerator.BuildBattle(Array.Empty<ArmyPiece>(), black, width, 6, 7);
        EncounterGenerator.PlaceFormation(board, inventory.ToArmy(Catalog));
        return board;
    }

    [Theory]
    [InlineData(5)]
    [InlineData(6)]
    [InlineData(8)]
    public void First_game_slots_map_to_their_formation_squares_and_pieces(int width)
    {
        var inventory = RunInventory.Default();
        var board = Formation(inventory, width);
        var slots = CaseSlots.Map(inventory, board.Capture());
        Assert.Equal(10, slots.Count);
        int left = (width - 5) / 2;
        foreach (var slot in slots)
        {
            Assert.Equal(slot.Piece.Row * width + left + slot.Piece.Col, slot.Square);
            var piece = board.GetPiece(slot.PieceId)!;
            Assert.Equal(Side.White, piece.Side);
            Assert.Equal(slot.Square, piece.Square);
            Assert.Equal(slot.Piece.Piece, piece.Def.Id);
        }
        Assert.Equal(10, slots.Select(s => s.PieceId).Distinct().Count());
    }

    [Fact]
    public void Later_game_matches_by_kind_then_gives_leftover_slots_the_leftover_pieces()
    {
        var inventory = RunInventory.Default();
        // A later game: the survivors only, one pawn promoted to a queen on the way.
        var survivors = new[] { "king", "rook", "pawn", "pawn", "queen", "queen" }
            .Select(id => new ArmyPiece(Catalog.FindPiece(id)!, Array.Empty<AbilityDef>())).ToList();
        var board = EncounterGenerator.BuildBattle(survivors, Array.Empty<ArmyPiece>(), 6, 6, 3);
        var slots = CaseSlots.Map(inventory, null, board.Capture());
        var white = board.PiecesOnBoard(Side.White).Select(p => p.Id).OrderBy(i => i).ToList();
        // Every white piece has exactly one slot; the four slots left without one (knight, bishop, two pawns) get -1.
        Assert.Equal(white, slots.Where(s => s.PieceId >= 0).Select(s => s.PieceId).OrderBy(i => i).ToList());
        Assert.Equal(4, slots.Count(s => s.PieceId < 0));
        Assert.All(slots, s => Assert.Equal(-1, s.Square));
        foreach (var kind in new[] { "king", "rook", "queen" })
            Assert.Equal(kind, board.GetPiece(slots.Single(s => s.Piece.Piece == kind).PieceId)!.Def.Id);
        Assert.Equal(2, slots.Count(s => s.Piece.Piece == "pawn" && s.PieceId >= 0 && board.GetPiece(s.PieceId)!.Def.Id == "pawn"));
    }

    [Fact]
    public void Without_a_position_no_slot_has_a_piece()
    {
        Assert.All(CaseSlots.Map(RunInventory.Default(), null), s => Assert.Equal((-1, -1), (s.Square, s.PieceId)));
    }
}
