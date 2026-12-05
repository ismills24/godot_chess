using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Tiles;

/// <summary>
/// Coin: a stake tossed onto the board. A king (any royal) that starts its side's turn standing on it wins the game
/// outright, and picks the coin up (the square turns back into floor). So landing on the coin isn't enough: the king
/// has to survive the opponent's reply there, and guarding the coin is a defence, since a king that steps onto an
/// attacked coin is taken before it can claim it. Any other piece may stand on the coin; a king that captures it
/// stands on the coin too. Only the start of the holder's own turn counts, so an extra turn (no reply in between)
/// claims it at once. Toss one in with the RandomTiles board effect (<c>"tile": "coin"</c>).
/// </summary>
public sealed class CoinTile : TileDef
{
    public static readonly CoinTile Instance = new();

    private CoinTile() : base("coin", "Coin") { }

    public override bool IsRoyalGoal => true;

    public override FactKinds Triggers => FactKinds.TurnStarted;

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        if (ctx.Board.PieceAt(ctx.SelfSquare) is not { Def.IsRoyal: true } king || king.Side != fact.Side) return;
        ctx.Propose(Proposal.AddVar(VarTarget.OfSide(king.Side), VarTarget.WonSlot, 1, Causes.Coin));
        ctx.Propose(Proposal.ChangeTile(ctx.SelfSquare, Standard, Causes.Coin));
    }
}
