using System.Collections.Generic;

namespace RogueChess.Runs;

/// <summary>Blitz mode's configuration (run/blitz.json): the ladder, who can be a miniboss or the boss, the gold
/// each kind of stop pays, the regular fight, and the ranks.</summary>
public sealed record BlitzConfig
{
    /// <summary>The stops in order: "regular", "shop", "miniboss" or "boss".</summary>
    public List<string> Ladder { get; init; } = new();
    /// <summary>Encounter ids in run/prototype.json that a miniboss is drawn from (no repeats in a run).</summary>
    public List<string> MinibossPool { get; init; } = new();
    /// <summary>The boss's encounter id in run/prototype.json.</summary>
    public string Boss { get; init; } = "";
    public BlitzGold Gold { get; init; } = new();
    /// <summary>A regular fight. Its enemy's budgets and the AI depth are the rank's.</summary>
    public BattleParameters Regular { get; init; } = new();
    public List<BlitzRank> Ranks { get; init; } = new();
}
public sealed record BlitzGold
{
    public int Regular { get; init; }
    public int Miniboss { get; init; }
}
/// <summary>One rank. <see cref="PieceValue"/>/<see cref="AbilityValue"/> are a regular enemy's budgets;
/// <see cref="PieceBonus"/>/<see cref="AbilityBonus"/> are added to a miniboss's or the boss's own budgets.</summary>
public sealed record BlitzRank
{
    public string Id { get; init; } = "";
    public string Name { get; init; } = "";
    public long TimerMs { get; init; }
    public int AiDepth { get; init; }
    public int PieceValue { get; init; }
    public int AbilityValue { get; init; }
    public int PieceBonus { get; init; }
    public int AbilityBonus { get; init; }
}
