using System.Collections.Generic;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Spells;

/// <summary>
/// A spell that places a tile on any empty square of plain floor anywhere on the board, right next to any piece,
/// friend or foe. A square that has a piece or another tile can't be targeted, the same rule as a caster's tile
/// (<see cref="CasterAbility.CanTarget"/>). The spell versions of the casters:
/// <list type="bullet">
/// <item><see cref="RaiseWall"/>: an ordinary <see cref="WallTile">Wall</see>, permanent until a piece moves onto it and breaks it;</item>
/// <item><see cref="Ignite"/>: <see cref="FireTile">Fire</see>, with the Fire Mage's timers (4 turn ends, 3-turn status);</item>
/// <item><see cref="Freeze"/>: <see cref="FreezeTile">Ice</see>, with the Freeze Mage's timers.</item>
/// </list>
/// </summary>
public sealed class TileSpell : SpellDef
{
    public static readonly TileSpell RaiseWall = new(2, "raise-wall", "Raise Wall",
        "Raise a wall on any empty square.", value: 1, WallTile.Instance);

    public static readonly TileSpell Ignite = new(3, "ignite", "Ignite",
        "Set any empty square on fire. A piece that enters burns to death after 3 of its turns.", value: 2,
        FireTile.Instance, 4, 3);

    public static readonly TileSpell Freeze = new(4, "freeze", "Freeze",
        "Freeze any empty square. A piece that enters can't move or capture for 3 of its turns.", value: 2,
        FreezeTile.Instance, 4, 3);

    private readonly int[] _tileVars;

    private TileSpell(int code, string id, string name, string description, int value, TileDef tile, params int[] tileVars)
        : base(code, id, name, description, value)
    {
        Tile = tile;
        _tileVars = tileVars;
    }

    /// <summary>The tile this spell places.</summary>
    public TileDef Tile { get; }

    /// <summary>Cause of the tile change: the spell's id.</summary>
    public string Cause => Id;

    public override void GenerateTargets(IBoardView board, Side caster, List<int> targets)
    {
        for (int sq = 0; sq < board.Area; sq++)
            if (CasterAbility.CanTarget(board, sq)) targets.Add(sq);
    }

    public override bool Cast(IBoardView board, Side caster, int target, List<Proposal> into)
    {
        if ((uint)target >= (uint)board.Area || !CasterAbility.CanTarget(board, target)) return false;
        into.Add(Proposal.ChangeTile(target, Tile, Cause, _tileVars));
        return true;
    }
}
