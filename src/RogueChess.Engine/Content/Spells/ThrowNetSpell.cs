using System.Collections.Generic;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Spells;

/// <summary>
/// Throw Net: an enemy piece anywhere on the board becomes <see cref="TrappedAbility">Trapped</see>. It can't move,
/// capture or threaten until one of its allies frees it. Kings can't be netted, and neither can a piece that is
/// already trapped.
/// </summary>
public sealed class ThrowNetSpell : SpellDef
{
    public const string Cause = "net";

    public static readonly ThrowNetSpell Instance = new();

    private ThrowNetSpell() : base(1, "throw-net", "Throw Net",
        "Trap an enemy piece (not the king) until one of its allies frees it.", value: 2) { }

    public override void GenerateTargets(IBoardView board, Side caster, List<int> targets)
    {
        foreach (var piece in board.PiecesOnBoard(caster.Opponent()))
            if (CanNet(piece, caster)) targets.Add(piece.Square);
        targets.Sort();
    }

    public override bool Cast(IBoardView board, Side caster, int target, List<Proposal> into)
    {
        if ((uint)target >= (uint)board.Area || board.PieceAt(target) is not { } piece || !CanNet(piece, caster)) return false;
        into.Add(Proposal.AddAbility(piece, TrappedAbility.Instance, Cause));
        return true;
    }

    private static bool CanNet(Piece piece, Side caster)
        => piece.Side != caster && !piece.Def.IsRoyal && !piece.HasAbility(TrappedAbility.Instance);
}
