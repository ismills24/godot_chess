using System;
using System.Collections.Generic;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content;

/// <summary>
/// Stateless description of an ability (Exploding, Marksman, Frozen...). Attach to pieces as an
/// <see cref="AbilityInstance"/>. Per-instance state goes in variables (slots 0..VarCount-1).
/// A piece holds at most one instance of each ability def.
/// </summary>
public abstract class AbilityDef : Behavior
{
    protected AbilityDef(string id, string name, int value = 0, int varCount = 0)
    {
        Id = id;
        Name = name;
        Value = value;
        VarCount = varCount;
        HashId = Zobrist.StableHash("ability:" + id);
    }

    public string Id { get; }
    public string Name { get; }

    /// <summary>Material value this ability adds for the AI (negative for debuffs).</summary>
    public int Value { get; }

    public int VarCount { get; }

    internal ulong HashId { get; }

    /// <summary>Variables a new instance starts with (e.g. Marksman's charges). Default: all zero.</summary>
    public virtual int[] InitialVars() => Array.Empty<int>();

    /// <summary>
    /// Adjust the piece's moves after its def generated them: add, remove or rewrite entries from
    /// <paramref name="firstIndex"/> on. Used by Phantom, Cannibal, Frozen and caster abilities.
    /// </summary>
    public virtual void ModifyMoves(IBoardView board, Piece piece, AbilityInstance self, List<Move> moves, int firstIndex) { }

    /// <summary>
    /// True while this ability stops the piece from moving or attacking at all (Frozen). Checked before any
    /// movement is generated, so no other ability can add moves back, whatever order the abilities are in.
    /// </summary>
    public virtual bool Immobilizes(AbilityInstance self) => false;

    /// <summary>
    /// True for a status a friendly piece can clear by "capturing" its carrier (Trapped). Any ally whose normal
    /// capture reaches the carrier is offered a <see cref="MoveFlags.Free"/> move onto it: the ally stays where
    /// it is and every such status comes off the carrier. It costs the turn.
    /// </summary>
    public virtual bool FreedByAlly => false;

    /// <summary>
    /// Turn an action this ability generated (a <see cref="MoveFlags.Ability"/> move whose <c>Aux</c> is this
    /// ability's index) into the action's wave-0 proposals. The engine stamps this ability as their source.
    /// Proposing nothing rejects the action.
    /// </summary>
    public virtual void ProposeAction(IBoardView board, Piece piece, AbilityInstance self, in Move action, List<Proposal> into) { }

    public override string ToString() => Id;
}

/// <summary>Stateless description of a board-wide effect or relic. Lives in <see cref="GameState.Globals"/>.</summary>
public abstract class GlobalDef : Behavior
{
    protected GlobalDef(string id, string name, int varCount = 0)
    {
        Id = id;
        Name = name;
        VarCount = varCount;
        HashId = Zobrist.StableHash("global:" + id);
    }

    public string Id { get; }
    public string Name { get; }
    public int VarCount { get; }

    internal ulong HashId { get; }

    /// <summary>
    /// Whether, while this global is on the board, <paramref name="side"/> having no royal piece doesn't lose it the
    /// game (it plays without a king, as the town gate's guards do: <see cref="BoardEffects.RoyalGoalEffect"/>).
    /// </summary>
    public virtual bool SparesRoyalLoss(Side side) => false;

    public override string ToString() => Id;
}
