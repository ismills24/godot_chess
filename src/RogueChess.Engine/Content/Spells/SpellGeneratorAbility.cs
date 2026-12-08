using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Spells;

/// <summary>
/// A spell generator: a power-up that banks a spell for its piece's side (<see cref="GameState.Spell"/>). Each
/// generator says which spell it makes (<see cref="Spell"/>) and when (its trigger, using <see cref="Generate"/>).
/// A side banks one spell at most, so a new one replaces whatever the side held. The banked spell belongs to the
/// side: it stays when the generator dies, but a dead generator makes no more.
/// </summary>
public abstract class SpellGeneratorAbility : AbilityDef
{
    protected SpellGeneratorAbility(string id, string name, SpellDef spell, int value, int varCount = 0)
        : base(id, name, value, varCount)
    {
        Spell = spell;
    }

    /// <summary>The spell this generator makes.</summary>
    public SpellDef Spell { get; }

    /// <summary>The proposal that banks <see cref="Spell"/> for <paramref name="side"/>, replacing its current spell.</summary>
    protected Proposal Generate(Side side)
        => Proposal.SetVar(VarTarget.OfSide(side), VarTarget.SpellSlot, Spell.Code, SpellDef.GeneratedCause);
}

/// <summary>
/// A generator that banks its spell at the end of every <see cref="Interval"/>-th turn of its owner. Variable 0
/// counts the owner's turns since the last spell; it only counts while the piece is on the board.
/// </summary>
public sealed class PeriodicSpellGenerator : SpellGeneratorAbility
{
    public const int CountVar = 0;
    public const string TickCause = "spell-charge";

    /// <summary>Net Thrower: a Throw Net at the end of every 4th turn of its owner.</summary>
    public static readonly PeriodicSpellGenerator NetThrower = new("net-thrower", "Net Thrower", ThrowNetSpell.Instance, interval: 4);

    /// <summary>Mason: a Raise Wall at the end of every 4th turn of its owner.</summary>
    public static readonly PeriodicSpellGenerator Mason = new("mason", "Mason", TileSpell.RaiseWall, interval: 4);

    /// <summary>Pyromancer: an Ignite (fire on any empty square) at the end of every 4th turn of its owner.</summary>
    public static readonly PeriodicSpellGenerator Pyromancer = new("pyromancer", "Pyromancer", TileSpell.Ignite, interval: 4);

    /// <summary>Cryomancer: a Freeze (ice on any empty square) at the end of every 4th turn of its owner.</summary>
    public static readonly PeriodicSpellGenerator Cryomancer = new("cryomancer", "Cryomancer", TileSpell.Freeze, interval: 4);

    public PeriodicSpellGenerator(string id, string name, SpellDef spell, int interval)
        : base(id, name, spell, value: 2, varCount: 1)
    {
        if (interval < 1) throw new System.ArgumentOutOfRangeException(nameof(interval));
        Interval = interval;
    }

    /// <summary>Owner turns between spells.</summary>
    public int Interval { get; }

    public override FactKinds Triggers => FactKinds.TurnEnded;

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        var self = ctx.SelfPiece!;
        if (!self.IsOnBoard || fact.Side != self.Side || ctx.SelfAbility is not { } inst) return;
        var counter = VarTarget.OfAbility(self, this);
        if (inst.Var(CountVar) + 1 >= Interval)
        {
            ctx.Propose(Proposal.SetVar(counter, CountVar, 0, TickCause));
            ctx.Propose(Generate(self.Side));
        }
        else ctx.Propose(Proposal.AddVar(counter, CountVar, 1, TickCause));
    }
}
