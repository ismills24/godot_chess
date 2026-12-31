using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Abilities;

/// <summary>
/// Uncorked (status): a piece just let out of a bottle (<see cref="Consumables.PawnInABottle"/>) can't move or capture
/// for the rest of its owner's turn. Variable 0 is turns left, 1 when given; it drops at the end of the owner's turn
/// and the status is removed at zero, as with <see cref="FrozenAbility"/>.
/// </summary>
public sealed class UncorkedAbility : AbilityDef
{
    public const int TurnsLeftVar = 0;

    public static readonly UncorkedAbility Instance = new();

    private UncorkedAbility() : base("uncorked", "Uncorked", value: 0, varCount: 1) { }

    public override int[] InitialVars() => new[] { 1 };

    public override bool Immobilizes(AbilityInstance self) => self.Var(TurnsLeftVar) > 0;

    public override FactKinds Triggers => FactKinds.TurnEnded | FactKinds.VarChanged;

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        var self = ctx.SelfPiece!;
        if (!self.IsOnBoard) return;
        var turnsLeft = VarTarget.OfAbility(self, this);

        if (fact.Kind == FactKinds.TurnEnded && fact.Side == self.Side)
            ctx.Propose(Proposal.AddVar(turnsLeft, TurnsLeftVar, -1, "uncorked-tick"));
        else if (fact.Kind == FactKinds.VarChanged && fact.Var == turnsLeft && fact.NewValue <= 0)
            ctx.Propose(Proposal.RemoveAbility(self, this, "uncorked-wear-off"));
    }
}
