using System;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.BoardEffects;

/// <summary>
/// Fog of war: a side sees only the squares within <see cref="VisionRadius"/> of its own pieces (Chebyshev
/// distance: a diagonal step counts as 1, so radius 1 is the 3x3 block round each piece).
///
/// The fog changes nothing in the game. It is on whenever its board effect is on the board (any condition; the
/// map uses <c>GameStart</c>), and what a side sees follows from the position alone (<see cref="Visibility"/>),
/// so it adds no proposals or state and undo, replay and the hash are untouched. The presentation hides what a
/// side can't see (<see cref="FogView"/>); the AI keeps full vision.
/// </summary>
public sealed class FogOfWarEffect : BoardEffect
{
    public FogOfWarEffect(int visionRadius)
    {
        if (visionRadius < 0) throw new ArgumentOutOfRangeException(nameof(visionRadius), "the vision radius can't be negative");
        VisionRadius = visionRadius;
    }

    public int VisionRadius { get; }

    public override string Key => $"FogOfWar({VisionRadius})";
    public override string Describe() => $"Fog of war: you see only squares within {VisionRadius} of your pieces.";

    public override void Apply(TriggerContext ctx, int timesFired) { }
}

/// <summary>What a side can see under <see cref="FogOfWarEffect"/>.</summary>
public static class Visibility
{
    /// <summary>The vision radius of the fog on the board (the smallest, if there are several), or null when there's no fog.</summary>
    public static int? VisionRadius(IBoardView board)
    {
        int? radius = null;
        foreach (var global in board.Globals)
            if (global.Def is BoardEffectDef { Effect: FogOfWarEffect fog })
                radius = radius is { } r ? Math.Min(r, fog.VisionRadius) : fog.VisionRadius;
        return radius;
    }

    /// <summary>
    /// Which squares <paramref name="viewer"/> sees, indexed by square, or null when there's no fog (everything is
    /// seen). Squares within the radius of any of the viewer's pieces are seen.
    /// </summary>
    public static bool[]? VisibleSquares(IBoardView board, Side viewer)
    {
        if (VisionRadius(board) is not { } radius) return null;
        var visible = new bool[board.Area];
        foreach (var piece in board.PiecesOnBoard(viewer))
        {
            int px = board.FileOf(piece.Square), py = board.RankOf(piece.Square);
            for (int y = Math.Max(0, py - radius); y <= Math.Min(board.Height - 1, py + radius); y++)
                for (int x = Math.Max(0, px - radius); x <= Math.Min(board.Width - 1, px + radius); x++)
                    visible[board.Sq(x, y)] = true;
        }
        return visible;
    }
}

/// <summary>How the presentation hides what the player can't see under fog of war.</summary>
public static class FogView
{
    /// <summary>
    /// Whether <paramref name="square"/> is out of sight. <paramref name="visible"/> is
    /// <see cref="Visibility.VisibleSquares"/> for the viewer (null: no fog, nothing is hidden).
    /// </summary>
    public static bool IsHidden(IBoardView board, bool[]? visible, int square)
        => visible != null && square >= 0 && square < board.Area && !visible[square];

    /// <summary>Whether a hidden piece shows as "unknown with a power": it has any ability at all.</summary>
    public static bool IsPowered(Piece piece) => piece.Abilities.Count > 0;
}
