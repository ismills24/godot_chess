using System.Collections.Generic;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Spells;

/// <summary>
/// Raise Wall: any empty square of plain floor anywhere on the board becomes a <see cref="WallTile">Wall</see>,
/// right next to any piece, friend or foe. A square that has a piece or another tile (fire, ice, guardian, tomb...)
/// can't be walled, the same rule as a caster's tile (<see cref="CasterAbility.CanTarget"/>). The wall is an
/// ordinary wall: permanent until a piece moves onto it and breaks it.
/// </summary>
public sealed class RaiseWallSpell : SpellDef
{
    public const string Cause = "raise-wall";

    public static readonly RaiseWallSpell Instance = new();

    private RaiseWallSpell() : base(2, "raise-wall", "Raise Wall",
        "Raise a wall on any empty square.", value: 1) { }

    public override void GenerateTargets(IBoardView board, Side caster, List<int> targets)
    {
        for (int sq = 0; sq < board.Area; sq++)
            if (CasterAbility.CanTarget(board, sq)) targets.Add(sq);
    }

    public override bool Cast(IBoardView board, Side caster, int target, List<Proposal> into)
    {
        if ((uint)target >= (uint)board.Area || !CasterAbility.CanTarget(board, target)) return false;
        into.Add(Proposal.ChangeTile(target, WallTile.Instance, Cause));
        return true;
    }
}
