using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Core;

namespace RogueChess.Runs;

/// <summary>A slot of the enemy's case and the black piece that comes out of it: <c>Square</c> is where it stands in the
/// position the case was filled from (-1 if already taken there).</summary>
public sealed record EnemyCaseSlot(int PieceId, string Piece, int Square, int Col, int Row);

/// <summary>The enemy army's case beside the board (presentation): two rows of slots, as many columns as it takes to hold
/// every black piece, between <see cref="MinColumns"/> and <see cref="MaxColumns"/> (a case model is cut for each width:
/// assets/props/piece_case/piece_case_&lt;columns&gt;.glb, the player's 2x5 case for five).</summary>
public static class EnemyCase
{
    public const int Rows = 2;
    public const int MinColumns = 2;
    public const int MaxColumns = 10;

    /// <summary>The narrowest case with at least <paramref name="pieces"/> slots (the widest if none is that big).</summary>
    public static int Columns(int pieces) => Math.Clamp((pieces + Rows - 1) / Rows, MinColumns, MaxColumns);

    /// <summary>The black pieces of <paramref name="position"/> in their slots: those on the board first, from black's back
    /// rank forward and file by file (so the front row holds the back rank), then any already taken, by id. Fills row 0
    /// column by column, then row 1. Pieces past the widest case's slots have none. Empty when black has no pieces.</summary>
    public static IReadOnlyList<EnemyCaseSlot> Map(GameStateSnapshot position)
    {
        int width = Math.Max(position.Width, 1);
        var black = position.Pieces.Where(p => p.Side == Side.Black)
            .OrderBy(p => p.Square < 0)
            .ThenByDescending(p => p.Square < 0 ? 0 : p.Square / width)
            .ThenBy(p => p.Square < 0 ? 0 : p.Square % width)
            .ThenBy(p => p.Id)
            .ToList();
        if (black.Count == 0) return Array.Empty<EnemyCaseSlot>();
        int columns = Columns(black.Count);
        return black.Take(columns * Rows)
            .Select((p, i) => new EnemyCaseSlot(p.Id, p.Definition, p.Square, i % columns, i / columns))
            .ToList();
    }
}
