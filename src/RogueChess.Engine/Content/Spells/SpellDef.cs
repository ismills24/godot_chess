using System.Collections.Generic;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Spells;

/// <summary>
/// A spell: one ability a side casts during its own turn without ending it (<see cref="Move.CastSpell"/>, a free
/// action like a consumable). Spells come from <see cref="SpellGeneratorAbility"/> pieces and are banked per side
/// (<see cref="GameState.Spell"/>). A side holds at most one: a new spell replaces the one it had. Casting empties the bank.
///
/// The def is stateless. <see cref="Code"/> is what the side's spell slot stores, so it must never change once
/// shipped (saved runs name spells by <see cref="Id"/>, the search hash by code). Register every spell in <see cref="Spells.All"/>.
/// </summary>
public abstract class SpellDef : Behavior
{
    /// <summary>Cause of the proposal that empties the bank when the spell is cast.</summary>
    public const string CastCause = "spell-cast";

    /// <summary>Cause of the proposal that banks a new spell.</summary>
    public const string GeneratedCause = "spell-generated";

    protected SpellDef(int code, string id, string name, string description, int value)
    {
        Code = code;
        Id = id;
        Name = name;
        Description = description;
        Value = value;
    }

    /// <summary>Stable non-zero number stored in the side's spell slot (<see cref="VarTarget.SpellSlot"/>).</summary>
    public int Code { get; }
    public string Id { get; }
    public string Name { get; }
    public string Description { get; }

    /// <summary>Material value of the banked spell for the AI (pawn = 1), so it isn't cast for nothing.</summary>
    public int Value { get; }

    /// <summary>Squares <paramref name="caster"/> may aim the spell at (-1 for an untargeted spell). <see cref="Cast"/> accepts exactly these.</summary>
    public abstract void GenerateTargets(IBoardView board, Side caster, List<int> targets);

    /// <summary>
    /// Propose the spell's effect into <paramref name="into"/> (the engine empties the bank). Return false if the
    /// target isn't valid: nothing happens and the spell stays banked.
    /// </summary>
    public abstract bool Cast(IBoardView board, Side caster, int target, List<Proposal> into);

    public override string ToString() => Id;
}
