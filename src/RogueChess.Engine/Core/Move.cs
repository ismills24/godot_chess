using System;

namespace RogueChess.Engine.Core;

[Flags]
public enum MoveFlags : ushort
{
    None = 0,
    Capture = 1,
    DoublePush = 2,
    EnPassant = 4,
    Castle = 8,
    Promotion = 16,

    /// <summary>
    /// An action supplied by one of the moving piece's abilities instead of (or besides) a plain move, e.g. a
    /// Marksman's ranged shot. <see cref="Move.Aux"/> is that ability's index on the piece, and the ability's
    /// <see cref="Content.AbilityDef.ProposeAction"/> turns the action into wave-0 proposals. Combine with
    /// <see cref="Capture"/> when the action takes the piece on <see cref="Move.To"/>, so ordering and
    /// quiescence treat it as a capture.
    /// </summary>
    Ability = 32,

    /// <summary>
    /// Marks an <see cref="Ability"/> action as a cast (FireMage, FreezeMage, WallPlacement): the piece stays on
    /// <c>From</c> and the ability acts on <c>To</c>. Always combined with <see cref="Ability"/>; the AI orders
    /// casts after every other move and does not count them as mobility.
    /// </summary>
    Cast = 64,

    /// <summary>
    /// Use a consumable instead of moving a piece (see <see cref="Move.UseConsumable"/>). A free action: the
    /// same side moves again afterwards.
    /// </summary>
    UseConsumable = 128,

    /// <summary>
    /// A jump: a leap of more than one square (a knight's L), passing over whatever is between. Single steps
    /// (king, pawn) and slides are not jumps. Slippery tiles only react to moves that aren't jumps.
    /// </summary>
    Jump = 256,

    /// <summary>
    /// Free an ally: <c>From</c> is a piece whose normal capture reaches the ally on <c>To</c>, which carries a
    /// status a friend can clear (<see cref="Content.AbilityDef.FreedByAlly"/>, e.g. Trapped). Nothing moves; the
    /// statuses come off the ally. Written "a3c3@free".
    /// </summary>
    Free = 512,

    /// <summary>
    /// Cast the side's banked spell (see <see cref="Move.CastSpell"/>, <see cref="GameState.Spell"/>). Like a
    /// consumable it is a free action: no piece moves, the turn doesn't end, and the same side acts again.
    /// <c>From</c> is -1; <c>To</c> is the target square, or -1 for an untargeted spell.
    /// </summary>
    CastSpell = 1024,
}

/// <summary>
/// A candidate action for the side to move. Small value type so move lists don't allocate per move.
/// </summary>
/// <param name="From">Square of the moving piece (-1 for a consumable use or a spell).</param>
/// <param name="To">Destination square (for castling: the royal piece's destination; for a consumable: its target square, or -1).</param>
/// <param name="Flags">What kind of move this is.</param>
/// <param name="Aux">En passant: the captured pawn's square. Castling: the partner rook's square.
/// Ability action: the index of the ability on the moving piece. Consumable: index of its global in
/// <see cref="GameState.Globals"/>. Otherwise -1.</param>
/// <param name="Promotion">Index into <see cref="Rules.RuleSet.PromotionOptions"/>, or -1.</param>
public readonly record struct Move(int From, int To, MoveFlags Flags = MoveFlags.None, int Aux = -1, sbyte Promotion = -1)
{
    public bool IsCapture => (Flags & (MoveFlags.Capture | MoveFlags.EnPassant)) != 0;
    public bool Is(MoveFlags flag) => (Flags & flag) != 0;

    /// <summary>True for a consumable use (no piece moves; <see cref="From"/> is -1).</summary>
    public bool IsConsumable => (Flags & MoveFlags.UseConsumable) != 0;

    /// <summary>True for casting the side's banked spell (no piece moves; <see cref="From"/> is -1).</summary>
    [System.Text.Json.Serialization.JsonIgnore] // not saved: run hashes and old saves stay as they were
    public bool IsSpell => (Flags & MoveFlags.CastSpell) != 0;

    /// <summary>A free action (a consumable or a spell): the turn doesn't end and the same side acts again.</summary>
    [System.Text.Json.Serialization.JsonIgnore] // not saved: run hashes and old saves stay as they were
    public bool IsFreeAction => (Flags & (MoveFlags.UseConsumable | MoveFlags.CastSpell)) != 0;

    /// <summary>Cast the side to move's banked spell at <paramref name="target"/> (-1 if untargeted).</summary>
    public static Move CastSpell(int target = -1) => new(-1, target, MoveFlags.CastSpell);

    /// <summary>Use the consumable held in global <paramref name="globalIndex"/>, aimed at <paramref name="target"/> (-1 if untargeted).</summary>
    public static Move UseConsumable(int globalIndex, int target = -1)
        => new(-1, target, MoveFlags.UseConsumable, Aux: globalIndex);
}

/// <summary>One entry of <see cref="GameState.History"/>: who played what, at which ply.</summary>
public readonly record struct PlayedAction(Side Side, int Ply, Move Move);
