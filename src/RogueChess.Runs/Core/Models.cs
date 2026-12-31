using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace RogueChess.Runs;

public enum RunPhase { Overworld, Encounter, Ended }
public enum EncounterStatus { Available, Active, Completed }

public sealed record RunDefinition
{
    public string Id { get; init; } = "prototype";
    public int Width { get; init; } = 5;
    public int Height { get; init; } = 5;
    public int StartX { get; init; } = 2;
    public int StartY { get; init; }
    public StatePayload Inventory { get; init; } = new();
    public List<EncounterDefinition> Encounters { get; init; } = new();
    /// <summary>The run's clock at the start, in ms (see <see cref="RunState.TimerMs"/>). Null = no run clock. Left out
    /// of JSON when null, so definitions (and saves) from before the run clock keep their hashes.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public long? TimerMs { get; init; }
    /// <summary>The run's mode: "blitz", or null for a Board run (the district map). Presentation and
    /// bookkeeping only; the rules read <see cref="Linear"/>, <see cref="EndOnLoss"/> and <see cref="Gold"/>.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Mode { get; init; }
    /// <summary>The Blitz rank id the run was built for (run/blitz.json), or null.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Rank { get; init; }
    /// <summary>The Blitz class id the run started as (run/classes.json), or null. Bookkeeping only.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Class { get; init; }
    /// <summary>A ladder: you can only step onto the next encounter not yet played, in definition order, and won
    /// encounters are never replayed. The run ends once every encounter is over.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool Linear { get; init; }
    /// <summary>Any encounter not won (lost, drawn, timed out) ends the run.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool EndOnLoss { get; init; }
    /// <summary>Gold at the start of the run; null = this run has no gold.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? Gold { get; init; }
}
public sealed record EncounterDefinition
{
    public string Id { get; init; } = "";
    public string Name { get; init; } = "";
    public string Kind { get; init; } = "battle";
    public int X { get; init; }
    public int Y { get; init; }
    public JsonElement Parameters { get; init; } = RunJson.Data(new { });
    /// <summary>Gold for winning it, in a run with gold (<see cref="RunDefinition.Gold"/>). Left out of JSON when null.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? Gold { get; init; }
}
public sealed class EncounterState
{
    public EncounterDefinition Definition { get; set; } = new();
    public EncounterStatus Status { get; set; }
    public StatePayload Data { get; set; } = new();
    public string? Outcome { get; set; }
    /// <summary>How many times it has been replayed after a win (each rematch is harder). Left out of JSON at 0,
    /// so run states saved before rematches existed keep their hashes.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public int Rematches { get; set; }
    /// <summary>Won encounters can be played again, harder each time.</summary>
    [JsonIgnore] public bool Replayable => Status == EncounterStatus.Completed && Outcome == "player";
}
public sealed class RunState
{
    public RunPhase Phase { get; set; } = RunPhase.Overworld;
    public int Width { get; set; }
    public int Height { get; set; }
    public int X { get; set; }
    public int Y { get; set; }
    public StatePayload Inventory { get; set; } = new();
    public string? ActiveEncounterId { get; set; }
    public List<EncounterState> Encounters { get; set; } = new();
    public SortedDictionary<string, ulong> RandomStreams { get; set; } = new(StringComparer.Ordinal);
    public long NextEntityId { get; set; } = 1;
    public int UndosUsed { get; set; }
    /// <summary>
    /// The run's clock: time left, in ms, carried over from game to game. It only runs while you can make a move
    /// (each command you send in a battle is charged the time you took to decide it), and when it runs out the run
    /// is over. Null = this run has no clock. Change it with <see cref="AdjustTimer"/> (or
    /// <see cref="EncounterContext.AdjustTimer"/> inside an encounter, which also tells the UI).
    /// </summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public long? TimerMs { get; set; }
    /// <summary>Adds <paramref name="deltaMs"/> (negative takes time) to the run clock, never below 0. Returns the
    /// change actually made (0 when the run has no clock).</summary>
    public long AdjustTimer(long deltaMs)
    {
        if (TimerMs is not { } left) return 0;
        TimerMs = Math.Max(0, left + deltaMs);
        return TimerMs.Value - left;
    }
    [JsonIgnore] public bool OutOfTime => TimerMs is <= 0;
    /// <summary>Copied from <see cref="RunDefinition.Linear"/>.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool Linear { get; set; }
    /// <summary>Copied from <see cref="RunDefinition.EndOnLoss"/>.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool EndOnLoss { get; set; }
    /// <summary>Gold carried through the run (won in encounters, spent in shops); null = this run has no gold.</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? Gold { get; set; }
    /// <summary>In a linear run, the next encounter to play: the first one, in definition order, not yet over.</summary>
    [JsonIgnore] public EncounterState? NextStop => Encounters.FirstOrDefault(e => e.Status != EncounterStatus.Completed);
}
public sealed record RunCommand
{
    public string Type { get; init; } = "";
    public int Version { get; init; } = 1;
    public string? EncounterId { get; init; }
    public JsonElement Parameters { get; init; } = RunJson.Data(new { });
    public static RunCommand Create<T>(string type, T parameters, string? encounterId = null)
        => new() { Type = type, Parameters = RunJson.Data(parameters), EncounterId = encounterId };
}
public sealed record WorldMove(int X, int Y);
/// <summary>A player's battle move. <paramref name="Free"/>: free the trapped ally on <paramref name="To"/>
/// instead of moving or capturing (only a Cannibal could also capture it). <paramref name="Spell"/>: cast the
/// banked spell at <paramref name="To"/> (<paramref name="From"/> is -1); a free action, so it stays your turn.
/// Both are left out of the JSON when false, so existing traces read and hash as before.</summary>
public sealed record BattleMove(int From, int To, int Promotion = -1,
    [property: System.Text.Json.Serialization.JsonIgnore(Condition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingDefault)] bool Free = false,
    [property: System.Text.Json.Serialization.JsonIgnore(Condition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingDefault)] bool Spell = false,
    /// <summary>Use this consumable (its id) at <c>To</c> (-1 untargeted) instead of moving a piece; <c>From</c> is -1.</summary>
    [property: System.Text.Json.Serialization.JsonIgnore(Condition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull)] string? Consumable = null);
public sealed record CommandResult(bool Accepted, string? Reason, long Sequence, IReadOnlyList<RunEffect> Effects);
public abstract record RunEffect;
/// <summary>The run clock changed by <paramref name="DeltaMs"/> (not counting time spent deciding), because of
/// <paramref name="Cause"/> (an ability, relic, item...).</summary>
public sealed record TimerChanged(long DeltaMs, string Cause) : RunEffect;
/// <summary>One played action, for presentation. A spell names its target as both <paramref name="From"/> and
/// <paramref name="To"/> (nothing moved; a hand reaching for "from" reaches for the target).</summary>
/// <summary>One position of a battle to show. <paramref name="NewGame"/>: not a move but the next game of a
/// multi-game battle (<see cref="BattleParameters.Next"/>) starting on a fresh board (From and To are -1).</summary>
/// <summary>The run's gold changed by <paramref name="Delta"/>, because of <paramref name="Cause"/> (an encounter id...).</summary>
public sealed record GoldChanged(int Delta, string Cause) : RunEffect;
public sealed record BattleStep(RogueChess.Engine.Core.GameStateSnapshot State, int From, int To, bool ByEnemy, bool NewGame = false) : RunEffect;
public sealed class CommandRejectedException : Exception
{
    public CommandRejectedException(string message) : base(message) { }
}
