using System;
using System.Collections.Generic;

namespace RogueChess.Engine.Content.Spells;

/// <summary>Every spell, looked up by the code a side's spell slot stores or by id. Add new spells to <see cref="All"/>.</summary>
public static class Spells
{
    public static readonly IReadOnlyList<SpellDef> All = new SpellDef[]
    {
        ThrowNetSpell.Instance,
        TileSpell.RaiseWall,
        TileSpell.Ignite,
        TileSpell.Freeze,
    };

    /// <summary>The spell with this <see cref="SpellDef.Code"/>, or null (0 = no spell).</summary>
    public static SpellDef? FromCode(int code)
    {
        if (code == 0) return null;
        foreach (var spell in All)
            if (spell.Code == code) return spell;
        return null;
    }

    /// <summary>The spell with this id (case ignored), or null.</summary>
    public static SpellDef? FromId(string id)
    {
        foreach (var spell in All)
            if (string.Equals(spell.Id, id, StringComparison.OrdinalIgnoreCase)) return spell;
        return null;
    }
}
