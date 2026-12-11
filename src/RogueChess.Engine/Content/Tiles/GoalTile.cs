using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Tiles;

/// <summary>
/// Goal: a square a king races to (the town gate's archway). A royal that lands on it, by a move or a capture,
/// wins the game for its side at once; unlike the coin it needn't survive a reply. Any other piece may stand on it.
/// The <see cref="BoardEffects.RoyalGoalEffect"/> puts goals down at the start of the game.
/// </summary>
public sealed class GoalTile : TileDef
{
    public const string Cause = "royal-goal";

    public static readonly GoalTile Instance = new();

    private GoalTile() : base("gate", "Gate") { }

    public override bool IsRoyalGoal => true;

    public override FactKinds Triggers => FactKinds.Moved;

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        int sq = ctx.SelfSquare;
        if (fact.To != sq || fact.Piece is not { Def.IsRoyal: true } king || king.Square != sq) return;
        ctx.Propose(Proposal.AddVar(VarTarget.OfSide(king.Side), VarTarget.WonSlot, 1, Cause));
    }
}
