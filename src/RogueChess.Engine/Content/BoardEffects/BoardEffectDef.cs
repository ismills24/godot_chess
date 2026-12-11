using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.BoardEffects;

/// <summary>
/// When a board effect fires. Conditions are checked at the end of every turn (both sides' turns count), or, for
/// one that is <see cref="AtGameStart"/>, once as the game begins (<see cref="Game.BeginGame"/>). They keep no state of their own: what they need to remember (how often the effect already fired) is the
/// owning global's variable, so it is hashed and undone with the rest of the game.
/// </summary>
public abstract class BoardCondition
{
    /// <summary>Stable text describing the condition and its parameters (part of the effect's id and hash).</summary>
    public abstract string Key { get; }

    /// <param name="turn">The turn that is ending, counted from 1 and going up by one every move (the prototype's turnNumber).</param>
    /// <param name="timesFired">How many times this board effect has fired before.</param>
    public abstract bool IsMet(IBoardView board, int turn, int timesFired);

    /// <summary>
    /// Checked at the game's first turn-start (<see cref="Game.BeginGame"/>, with turn 0) instead of at turn ends:
    /// the effect is part of the opening position, there before the first move.
    /// </summary>
    public virtual bool AtGameStart => false;
}

/// <summary>What a board effect does when its condition is met: proposals for the next wave of the turn-end resolution.</summary>
public abstract class BoardEffect
{
    /// <summary>Stable text describing the effect and its parameters (part of the effect's id and hash).</summary>
    public abstract string Key { get; }

    /// <summary>Plain-language description for the UI.</summary>
    public abstract string Describe();

    /// <summary>
    /// How many times <see cref="Apply"/> runs each time the effect fires, one wave per step, so each step sees the
    /// board as the previous one left it (a tidal wave drags pieces one square per step).
    /// </summary>
    public virtual int Steps => 1;

    /// <param name="timesFired">How many times this board effect has fired before (0 the first time); every step of one firing sees the same value.</param>
    public abstract void Apply(TriggerContext ctx, int timesFired);

    /// <summary>See <see cref="GlobalDef.SparesRoyalLoss"/>: the side plays without a king while the effect is on the board.</summary>
    public virtual bool SparesRoyalLoss(Side side) => false;
}

/// <summary>
/// A board effect in play: a condition plus an effect, as in the prototype's map files
/// (<c>boardEffects: [{ id, name, description, condition: {type, params}, effect: {type, params} }]</c>).
///
/// It is a global trigger on <see cref="FactKinds.TurnEnded"/>. When the condition is met, the effect's proposals
/// and a +1 to <see cref="TimesFiredVar"/> go into the next wave. An effect with several <see cref="BoardEffect.Steps"/>
/// also sets <see cref="StepsLeftVar"/> to the steps still to run, and reacts to that variable's own
/// <see cref="FactKinds.VarChanged"/> by running the next step and counting it down, one wave per step. The def is immutable and built per map entry;
/// two entries with identical parameters share an id.
/// </summary>
public sealed class BoardEffectDef : GlobalDef
{
    /// <summary>Global variable 0: how many times this board effect has fired.</summary>
    public const int TimesFiredVar = 0;

    /// <summary>Global variable 1, only on effects with more than one step: steps still to run in the current firing.</summary>
    public const int StepsLeftVar = 1;

    private const string StepCause = "board-effect-step";

    public BoardEffectDef(BoardCondition condition, BoardEffect effect, string? name = null, string? description = null)
        : base($"board-effect:{effect.Key} when {condition.Key}", name ?? effect.Key, varCount: effect.Steps > 1 ? 2 : 1)
    {
        Condition = condition;
        Effect = effect;
        Description = description ?? effect.Describe();
    }

    public BoardCondition Condition { get; }
    public BoardEffect Effect { get; }

    public override bool SparesRoyalLoss(Side side) => Effect.SparesRoyalLoss(side);
    public string Description { get; }

    public override FactKinds Triggers
        => (Condition.AtGameStart ? FactKinds.TurnStarted : FactKinds.TurnEnded) | (Effect.Steps > 1 ? FactKinds.VarChanged : FactKinds.None);

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        int index = ctx.Self.GlobalIndex;
        var self = VarTarget.OfGlobal(index);
        int timesFired = ctx.Board.Globals[index].Var(TimesFiredVar);

        if (fact.Kind == FactKinds.VarChanged)
        {
            // A later step of the current firing: the fired count was already raised, so pass the value step 1 saw.
            if (fact.Var != self || fact.Slot != StepsLeftVar || fact.NewValue <= 0) return;
            Effect.Apply(ctx, timesFired - 1);
            ctx.Propose(Proposal.AddVar(self, StepsLeftVar, -1, StepCause));
            return;
        }

        // A game-start effect hears every turn start; only the first one, before any move, is the game's start.
        if (Condition.AtGameStart && ctx.Board.Ply != 0) return;
        int turn = Condition.AtGameStart ? 0 : ctx.Board.Ply + 1;
        if (!Condition.IsMet(ctx.Board, turn, timesFired)) return;

        Effect.Apply(ctx, timesFired);
        ctx.Propose(Proposal.AddVar(self, TimesFiredVar, 1, "board-effect-fired"));
        if (Effect.Steps > 1) ctx.Propose(Proposal.SetVar(self, StepsLeftVar, Effect.Steps - 1, StepCause));
    }
}
