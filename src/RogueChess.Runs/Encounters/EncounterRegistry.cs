using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;

namespace RogueChess.Runs;

public interface IEncounterHandler
{
    string Version { get; }
    EncounterDefinition Resolve(EncounterDefinition definition);
    StatePayload Generate(EncounterDefinition definition, ulong seed);
    void Enter(EncounterContext context);
    void Execute(EncounterContext context, RunCommand command);
    /// <summary>The definition to generate rematch number <paramref name="round"/> (1 = the first replay after a
    /// win) from: a harder version of <paramref name="definition"/>. By default the same encounter again.</summary>
    EncounterDefinition Rematch(EncounterDefinition definition, int round) => definition;
}

public sealed class EncounterRegistry
{
    private readonly Dictionary<string, IEncounterHandler> _handlers = new(StringComparer.Ordinal);
    public EncounterRegistry Register(string kind, IEncounterHandler handler)
    {
        if (!_handlers.TryAdd(kind, handler)) throw new ArgumentException($"Encounter kind '{kind}' is already registered.");
        return this;
    }
    public IEncounterHandler Get(string kind) => _handlers.TryGetValue(kind, out var handler)
        ? handler : throw new FormatException($"Unknown encounter kind '{kind}'.");
    public SortedDictionary<string, string> Manifest(RunDefinition definition) => new(
        definition.Encounters.Select(e => e.Kind).Distinct().ToDictionary(k => k, k => Get(k).Version), StringComparer.Ordinal);
    /// <summary>Walk-in place scenes that play on the inn's 8x8 wooden set, like the bartender.</summary>
    public static readonly string[] PlaceKinds = { "apothecary", "beach", "forge", "mountain", "rooftop", "sewer", "town_gate" };
    public static EncounterRegistry CreateDefault()
    {
        var registry = new EncounterRegistry()
            .Register("battle", new BattleHandler()).Register("bartender", new BattleHandler(requireInnBoard: true))
            // The street urchins' game in the gutter: a battle with a coin tossed onto the board (run/prototype.json).
            .Register("urchins", new BattleHandler(requireInnBoard: true))
            // A regular enemy: a plain battle at the inn's bar, no board effects, any piece or power (Blitz mode).
            .Register("regular", new BattleHandler(requireInnBoard: true))
            .Register("shop", new ShopHandler())
            .Register(ArmyDraftHandler.Kind, new ArmyDraftHandler());
        foreach (string kind in PlaceKinds) registry.Register(kind, new BattleHandler(requireInnBoard: true));
        return registry;
    }
}

/// <summary>Only ever receives the transaction's working copy, not committed session state.</summary>
public sealed class EncounterContext
{
    public RunState State { get; }
    public EncounterState Encounter { get; }
    public ulong Seed { get; }
    public CancellationToken Cancellation { get; }
    public List<RunEffect> Effects { get; } = new();
    public EncounterContext(RunState state, EncounterState encounter, ulong seed, CancellationToken cancellation)
        { State = state; Encounter = encounter; Seed = seed; Cancellation = cancellation; }
    public int Random(string purpose, int maximum) => RunRandom.Next(State, Seed,
        $"encounter/{Encounter.Definition.Id}/{purpose}", maximum);
    /// <summary>Adds <paramref name="deltaMs"/> to the run clock (negative takes time) because of
    /// <paramref name="cause"/>, and tells the UI with a <see cref="TimerChanged"/> effect.</summary>
    public long AdjustTimer(long deltaMs, string cause)
    {
        long applied = State.AdjustTimer(deltaMs);
        if (applied != 0) Effects.Add(new TimerChanged(applied, cause));
        return applied;
    }
    /// <summary>The outcome of walking out of a non-battle encounter (a shop): not a loss.</summary>
    public const string Left = "left";
    public void Complete(string outcome)
    {
        Encounter.Status = EncounterStatus.Completed;
        Encounter.Outcome = outcome;
        State.ActiveEncounterId = null;
        // No gold for a win on the move that ran the clock out: the run ends on time instead.
        if (outcome == "player" && !State.OutOfTime && State.Gold is { } gold && Encounter.Definition.Gold is > 0 and var reward)
        {
            State.Gold = gold + reward;
            Effects.Add(new GoldChanged(reward, Encounter.Definition.Id));
        }
        // A ladder ends on a loss (with EndOnLoss) or once every stop is over; a shop is left, not lost.
        if (State.EndOnLoss && outcome != "player" && outcome != Left) { State.Phase = RunPhase.Ended; return; }
        if (State.Linear) { State.Phase = State.Encounters.All(e => e.Status == EncounterStatus.Completed) ? RunPhase.Ended : RunPhase.Overworld; return; }
        // Won encounters can be replayed, so the night only ends once every encounter is over and none was won.
        State.Phase = State.Encounters.All(e => e.Status == EncounterStatus.Completed && !e.Replayable)
            ? RunPhase.Ended : RunPhase.Overworld;
    }
}
