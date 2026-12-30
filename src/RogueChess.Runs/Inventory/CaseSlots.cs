using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Core;

namespace RogueChess.Runs;

/// <summary>A slot of the case and the board piece that stands for it in a battle: <c>Square</c> is where the formation
/// put it (-1 if the board didn't come from the formation) and <c>PieceId</c> that piece's id (-1 for none).</summary>
public sealed record CaseSlot(InventoryPiece Piece, int Square, int PieceId);

/// <summary>Which board piece came out of which slot of the case (presentation: the case beside the board).</summary>
public static class CaseSlots
{
    /// <summary>The inventory's occupied slots, by row then column, each with its board piece.
    /// With <paramref name="start"/> (the battle's position as the formation placed it, file (Width-5)/2 + col, rank
    /// row) a slot's piece is the white piece on its square there. Otherwise, with <paramref name="current"/> (a later
    /// game of the battle, played by the survivors carried over), each slot takes a white piece of the same kind, and
    /// the slots left over take the white pieces left over (a pawn that promoted on the way), so every white piece
    /// has a slot. White pieces are taken in id order, ones still on the board first.</summary>
    public static IReadOnlyList<CaseSlot> Map(RunInventory inventory, GameStateSnapshot? start, GameStateSnapshot? current = null)
    {
        var pieces = inventory.Pieces.OrderBy(p => p.Row).ThenBy(p => p.Col).ToList();
        if (start != null)
        {
            int left = (start.Width - RunInventory.Columns) / 2;
            return pieces.Select(p =>
            {
                int square = start.Width < RunInventory.Columns ? -1 : p.Row * start.Width + left + p.Col;
                int id = start.Pieces.FirstOrDefault(s => s.Side == Side.White && s.Square == square && square >= 0)?.Id ?? -1;
                return new CaseSlot(p, square, id);
            }).ToList();
        }
        if (current == null) return pieces.Select(p => new CaseSlot(p, -1, -1)).ToList();
        var white = current.Pieces.Where(s => s.Side == Side.White).OrderBy(s => s.Square < 0).ThenBy(s => s.Id).ToList();
        var ids = new int[pieces.Count];
        for (int i = 0; i < pieces.Count; i++)
        {
            var same = white.FirstOrDefault(s => s.Definition == pieces[i].Piece);
            ids[i] = same?.Id ?? -1;
            if (same != null) white.Remove(same);
        }
        for (int i = 0; i < pieces.Count && white.Count > 0; i++)
        {
            if (ids[i] >= 0) continue;
            ids[i] = white[0].Id;
            white.RemoveAt(0);
        }
        return pieces.Select((p, i) => new CaseSlot(p, -1, ids[i])).ToList();
    }
}
