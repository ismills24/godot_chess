using RogueChess.Engine.Core;

namespace RogueChess.Engine.Content.Abilities;

/// <summary>
/// Trapped: the piece can't be used at all (no moves, no captures, no threats) until a friendly piece frees it.
/// It never wears off by itself. Any ally whose normal capture reaches the trapped piece can free it with a
/// <see cref="Core.MoveFlags.Free"/> move ("a3c3@free"): the ally stays where it is and the status comes off.
/// Enemies can still capture a trapped piece.
/// </summary>
public sealed class TrappedAbility : AbilityDef
{
    public static readonly TrappedAbility Instance = new();

    private TrappedAbility() : base("trapped", "Trapped", value: -3) { }

    public override bool Immobilizes(AbilityInstance self) => true;

    public override bool FreedByAlly => true;
}
