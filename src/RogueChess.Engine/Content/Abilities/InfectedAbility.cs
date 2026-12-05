using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Abilities;

/// <summary>
/// Infected: when this piece is captured, it bursts into a cloud of gas covering every square within
/// <see cref="Radius"/> of where it was taken (3x3 by default). Every piece in the cloud, friend or foe and the
/// capturer included, catches <see cref="Disease"/> (Rot), set to drop a rank every <see cref="DowngradeEvery"/>
/// turns (<see cref="DiseaseAbility.DowngradeEveryVar"/>). Pieces that already carry the disease keep their own
/// infection.
///
/// "Captured" means killed by another piece's attack: a move capture, en passant, a ranged shot or a bounce. Other
/// deaths (an explosion, a disease, fire) release no gas. Like <see cref="ExplodingAbility"/>, the cloud forms in
/// the wave after the death, when the capturer already stands on the square. The infections are ordinary
/// <c>AddAbility</c> proposals with cause <see cref="Cause"/>, so the trace shows the cloud.
/// </summary>
public sealed class InfectedAbility : AbilityDef
{
    public const string Cause = "infected-gas";

    /// <summary>Gives Rot that drops a rank every 4 turns, in a 3x3 cloud.</summary>
    public static readonly InfectedAbility Instance = new(DiseaseAbility.Rot, downgradeEvery: 4);

    public InfectedAbility(DiseaseAbility disease, int downgradeEvery, int radius = 1,
        string id = "infected", string name = "Infected", int value = 2)
        : base(id, name, value)
    {
        if (downgradeEvery < 0) throw new System.ArgumentException("downgradeEvery can't be negative", nameof(downgradeEvery));
        if (radius < 0) throw new System.ArgumentException("radius can't be negative", nameof(radius));
        Disease = disease;
        DowngradeEvery = downgradeEvery;
        Radius = radius;
    }

    public DiseaseAbility Disease { get; }

    /// <summary>Turns between rank drops for the pieces the gas infects (0 = the disease's own rate).</summary>
    public int DowngradeEvery { get; }

    /// <summary>Squares the cloud reaches from where the piece died (1 = 3x3).</summary>
    public int Radius { get; }

    public string Describe()
    {
        int side = 2 * Radius + 1;
        string rate = DowngradeEvery > 0 ? $", dropping a rank every {DowngradeEvery} turns" : "";
        return $"When captured, releases a {side}x{side} gas cloud: every piece in it catches {Disease.Name}{rate}.";
    }

    public override FactKinds Triggers => FactKinds.Died;

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        if (fact.Piece != ctx.SelfPiece || !IsCapture(fact.Cause)) return;

        var board = ctx.Board;
        int cx = board.FileOf(fact.From), cy = board.RankOf(fact.From);
        for (int dy = -Radius; dy <= Radius; dy++)
            for (int dx = -Radius; dx <= Radius; dx++)
                if (board.PieceAt(cx + dx, cy + dy) is { } victim && !victim.HasAbility(Disease))
                    ctx.Propose(Proposal.AddAbility(victim, Disease, Cause, DiseaseAbility.InfectionVars(DowngradeEvery)));
    }

    /// <summary>Deaths that count as being captured by another piece.</summary>
    public static bool IsCapture(string cause)
        => Causes.IsMoveCapture(cause) || cause is Causes.Ranged or BouncerAbility.BounceCause;
}
