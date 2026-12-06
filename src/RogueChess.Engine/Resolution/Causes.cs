namespace RogueChess.Engine.Resolution;

/// <summary>
/// Well-known <see cref="Proposal.Cause"/> strings. Content can use any string; these are the ones the
/// engine produces and that content commonly checks (e.g. Guardian only stops <see cref="Capture"/>).
/// </summary>
public static class Causes
{
    /// <summary>The moving piece's own move (wave 0 of an action).</summary>
    public const string Action = "action";

    /// <summary>The target of a normal capture.</summary>
    public const string Capture = "capture";

    /// <summary>The pawn taken en passant.</summary>
    public const string EnPassant = "en-passant";

    /// <summary>The rook's half of castling.</summary>
    public const string Castle = "castle";

    /// <summary>The target of a ranged attack (Marksman). Not a move capture.</summary>
    public const string Ranged = "ranged";

    public const string Promotion = "promotion";
    public const string Explosion = "explosion";
    public const string Scapegoat = "scapegoat";

    /// <summary>A king picking up the coin (<see cref="Content.Tiles.CoinTile"/>): its side wins, and the coin leaves the board.</summary>
    public const string Coin = "coin";

    /// <summary>A caster ability's tile placement (FireMage, FreezeMage, WallPlacement).</summary>
    public const string Cast = "cast";

    /// <summary>An ally freed a piece from a status (Trapped) by "capturing" it (<see cref="Core.MoveFlags.Free"/>).</summary>
    public const string Freed = "freed";

    /// <summary>A timed tile (<see cref="Core.Tile.IsTimed"/>) running out and turning back into floor.</summary>
    public const string TileExpired = "tile-expired";

    /// <summary>A timed tile's lifetime counting down by one at a turn end.</summary>
    public const string TileLifetimeTick = "tile-lifetime-tick";

    /// <summary>A piece destroyed by its OnFire status running out.</summary>
    public const string Burned = "burned";

    /// <summary>A piece killed by a disease (<see cref="Content.Abilities.DiseaseAbility"/>), or a pawn that a downgrade would have dropped below.</summary>
    public const string Disease = "disease";

    /// <summary>A disease passing to a nearby piece.</summary>
    public const string DiseaseSpread = "disease-spread";

    /// <summary>A disease dropping its carrier one rank.</summary>
    public const string DiseaseDowngrade = "disease-downgrade";

    /// <summary>A piece recovering from a disease.</summary>
    public const string DiseaseCured = "disease-cured";

    /// <summary>Destroys caused by a move capturing a piece (normal or en passant).</summary>
    public static bool IsMoveCapture(string cause) => cause is Capture or EnPassant;
}
