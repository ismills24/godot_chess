using System.Collections.Generic;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Abilities;

/// <summary>
/// Armored (prevent layer): variable 0 holds armor points; each point cancels one death of this piece, whatever
/// kills it (a capture, a ranged shot, an explosion, a Bouncer's knock, burning, disease).
///
/// <list type="bullet">
/// <item>A blocked death costs one point. At the last point the armor breaks: the ability is removed (cause
/// <see cref="BrokenCause"/>); before that the points drop by one (cause <see cref="DentedCause"/>).</item>
/// <item>Every destroy of this piece in the same wave is one death: a single point blocks them all.</item>
/// <item>When a capture is blocked the attacker's move is blocked too and it stays where it was (as with a
/// Guardian tile or a Scapegoat).</item>
/// <item>When the death came from one of the piece's own statuses (On Fire burning out, a disease), that status
/// is removed with the block (cause <see cref="ShedCause"/>): otherwise it would kill the piece again next tick.</item>
/// <item>A Scapegoat beside the piece claims the same death; the canonical order decides who saves it.</item>
/// </list>
/// Points come from the ability's variables: <see cref="DefaultPoints"/> unless the setup gives a value
/// (an army's <c>startingAbilityVars</c>, a map's vars).
/// </summary>
public sealed class ArmoredAbility : AbilityDef
{
    public const int PointsVar = 0;
    public const int DefaultPoints = 1;
    public const string DentedCause = "armor-dented";
    public const string BrokenCause = "armor-broken";
    public const string ShedCause = "armor-shed";

    public static readonly ArmoredAbility Instance = new();

    private ArmoredAbility() : base("armored", "Armored", value: 2, varCount: 1) { }

    public override int[] InitialVars() => new[] { DefaultPoints };

    public override ModifierLayer Layer => ModifierLayer.Prevent;

    public override void Modify(ModifierContext ctx)
    {
        var self = ctx.SelfPiece!;
        if (!self.IsOnBoard) return;
        int index = self.AbilityIndex(this);
        if (index < 0) return;
        int points = self.Abilities[index].Vars[PointsVar];
        if (points <= 0) return;

        var claimed = new List<int>();
        var shed = new List<AbilityDef>();
        for (int i = 0; i < ctx.Batch.Count; i++)
        {
            var p = ctx.Batch[i];
            if (p.Kind != ProposalKind.Destroy || p.PieceId != self.Id) continue;
            claimed.Add(i);
            if (p.Source.Piece == self && p.Source.AbilityIndex >= 0 && p.Source.AbilityIndex < self.Abilities.Count)
            {
                var status = self.Abilities[p.Source.AbilityIndex].Def;
                if (status != this && !shed.Contains(status)) shed.Add(status);
            }
        }
        if (claimed.Count == 0) return;

        var replacements = new List<Proposal>
        {
            points <= 1
                ? Proposal.RemoveAbility(self, this, BrokenCause)
                : Proposal.AddVar(VarTarget.OfAbility(self, this), PointsVar, -1, DentedCause),
        };
        foreach (var status in shed) replacements.Add(Proposal.RemoveAbility(self, status, ShedCause));
        ctx.Claim(claimed.ToArray(), replacements.ToArray());
    }
}
