using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Abilities;

/// <summary>
/// Bouncer (redirect layer + trigger): when this piece captures as its move, the target is knocked one square
/// further along the attack direction and the bouncer moves onto the target's old square. Any piece standing on
/// the square the target is knocked into is destroyed ("bounced into"), whichever side it is on, the bouncer's
/// own allies included. In the next wave the knocked target is destroyed where it landed. Both kills are
/// credited to the bouncer.
///
/// The target always moves exactly <b>one</b> square, along the last leg of the attack
/// (<see cref="CaptureRewrite.KnockSquare"/>): straight back for sliders and steppers, and along the short leg
/// of a knight's L (up two then right knocks it right). The prototype knocked the target as far again as the
/// attacker had travelled (a rook capturing from 5 away sent it 5 further): bug B5, fixed here.
///
/// The capture happens normally instead when the square behind is off the board or can't be landed on.
/// <list type="bullet">
/// <item>"Bounced into" and the knocked target's death are not move captures: a Guardian tile doesn't stop them,
/// and fog doesn't hide from them. Both are deaths, so Exploding pieces explode and Scapegoats can step in.</item>
/// <item>If the piece bounced into survives (a Scapegoat dies in its place), the target collides with it and
/// stays on its square, so the bouncer is blocked too; the target is still destroyed next wave.</item>
/// <item>Only normal captures made as the player's action bounce (not en passant). With Piercing too, Piercing applies.</item>
/// </list>
/// </summary>
public sealed class BouncerAbility : AbilityDef
{
    public const string BounceCause = "bounce";
    public const string BouncedIntoCause = "bounced-into";

    public static readonly BouncerAbility Instance = new();

    private BouncerAbility() : base("bouncer", "Bouncer", value: 1) { }

    public override ModifierLayer Layer => ModifierLayer.Redirect;

    public override FactKinds Triggers => FactKinds.Moved | FactKinds.Collided;

    public override void Modify(ModifierContext ctx)
    {
        var self = ctx.SelfPiece!;
        // Both abilities would claim the same capture; decide by rule, not by the order of the abilities.
        if (self.HasAbility(PiercingAbility.Instance)) return;
        if (!CaptureRewrite.FindOwnCapture(ctx, out int destroy, out int move, out var target)) return;

        var board = ctx.Board;
        int bounce = CaptureRewrite.KnockSquare(board, self.Square, target.Square);
        if (bounce < 0 || board.TileAt(bounce).Def.BlocksLanding) return;
        var occupant = board.PieceAt(bounce);

        var knock = Proposal.Move(target, bounce, BounceCause);
        var advance = Proposal.Move(self, target.Square, Causes.Action);
        if (occupant == null) ctx.Claim(new[] { destroy, move }, knock, advance);
        else ctx.Claim(new[] { destroy, move }, Proposal.Destroy(occupant, BouncedIntoCause), knock, advance);
    }

    /// <summary>The knocked target dies where it ended up: after landing, or in place if it was blocked.</summary>
    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        if (fact.Cause != BounceCause || fact.Source.Piece != ctx.SelfPiece) return;
        if (fact.Piece is { IsOnBoard: true } target) ctx.Propose(Proposal.Destroy(target, BounceCause));
    }
}
