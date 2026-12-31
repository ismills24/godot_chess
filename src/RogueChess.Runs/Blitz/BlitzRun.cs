using System;
using System.Collections.Generic;
using System.Linq;

namespace RogueChess.Runs;

/// <summary>
/// Builds a Blitz run: a fully resolved, linear <see cref="RunDefinition"/> (one row of stops, start on the left),
/// so the run session, saves and replays need nothing Blitz-specific. Pure and seeded: the same seed, rank and
/// configuration always give the same ladder.
/// </summary>
public static class BlitzRun
{
    public const string Mode = "blitz";

    /// <summary>The ladder for <paramref name="rankId"/>. With <paramref name="cls"/> the run starts with that class's
    /// inventory, and a class that drafts its army gets an <c>army-draft</c> stop first; without one, the places'
    /// inventory.</summary>
    public static RunDefinition Build(ulong seed, string rankId, BlitzConfig config, RunDefinition places, BlitzClass? cls = null)
    {
        cls?.Validate(RogueChess.Engine.Content.ContentLibrary.CreateCatalog());
        var rank = config.Ranks.FirstOrDefault(r => r.Id == rankId) ?? throw new FormatException($"Unknown Blitz rank '{rankId}'.");
        EncounterDefinition Place(string id) => places.Encounters.FirstOrDefault(e => e.Id == id)
            ?? throw new FormatException($"Blitz names an encounter '{id}' that run/prototype.json doesn't have.");
        var minibosses = Draw(seed, config.MinibossPool.Select(Place).ToList(), config.Ladder.Count(s => s == "miniboss"));

        var stops = new List<EncounterDefinition>();
        if (cls?.Draft is { } draft)
            stops.Add(new EncounterDefinition { Id = ArmyDraftHandler.Kind, Name = "Choose your army", Kind = ArmyDraftHandler.Kind,
                X = 1, Parameters = RunJson.Data(draft) });
        var counts = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (string kind in config.Ladder)
        {
            int n = counts[kind] = counts.GetValueOrDefault(kind) + 1;
            int x = stops.Count + 1;
            stops.Add(kind switch
            {
                "regular" => new EncounterDefinition { Id = $"regular-{n}", Name = "Regular enemy", Kind = "regular", X = x,
                    Gold = config.Gold.Regular, Parameters = RunJson.Data(Regular(config.Regular, rank)) },
                "shop" => new EncounterDefinition { Id = $"shop-{n}", Name = "The shop", Kind = "shop", X = x },
                "miniboss" => Themed(minibosses[n - 1], $"miniboss-{n}", x, config.Gold.Miniboss, rank),
                "boss" => Themed(Place(config.Boss), n == 1 ? "boss" : $"boss-{n}", x, null, rank),
                _ => throw new FormatException($"Unknown Blitz stop '{kind}'."),
            });
        }
        return new RunDefinition
        {
            Id = $"blitz-{rank.Id}", Width = stops.Count + 1, Height = 1, StartX = 0, StartY = 0,
            Inventory = cls != null ? cls.Inventory().ToPayload() : RunJson.Copy(places.Inventory), Encounters = stops,
            Class = cls?.Id,
            TimerMs = rank.TimerMs, Mode = Mode, Rank = rank.Id, Linear = true, EndOnLoss = true, Gold = 0,
        };
    }

    /// <summary><paramref name="count"/> different encounters from <paramref name="pool"/>, in a seeded order.</summary>
    private static List<EncounterDefinition> Draw(ulong seed, List<EncounterDefinition> pool, int count)
    {
        if (count > pool.Count) throw new FormatException($"Blitz needs {count} minibosses but its pool has {pool.Count}.");
        for (int i = pool.Count - 1; i > 0; i--)
        {
            int j = (int)(RunRandom.Derive(seed, $"blitz/minibosses/{i}") % (ulong)(i + 1));
            (pool[i], pool[j]) = (pool[j], pool[i]);
        }
        return pool.Take(count).ToList();
    }

    private static BattleParameters Regular(BattleParameters regular, BlitzRank rank) => regular with
    {
        Enemy = regular.Enemy with { PieceValue = Clamp(rank.PieceValue), AbilityValue = Clamp(rank.AbilityValue) },
        Ai = regular.Ai with { MaxDepth = rank.AiDepth },
        BoardEffects = null,
    };

    private static EncounterDefinition Themed(EncounterDefinition place, string id, int x, int? gold, BlitzRank rank) => place with
    {
        Id = id, X = x, Y = 0, Gold = gold,
        Parameters = RunJson.Data(Harder(RunJson.Decode<BattleParameters>(place.Parameters), rank)),
    };
    /// <summary>Every game of the battle: the rank's bonus on the enemy's own budgets, and the rank's AI depth.</summary>
    private static BattleParameters Harder(BattleParameters p, BlitzRank rank) => p with
    {
        Enemy = p.Enemy with { PieceValue = Clamp(p.Enemy.PieceValue + rank.PieceBonus), AbilityValue = Clamp(p.Enemy.AbilityValue + rank.AbilityBonus) },
        Ai = p.Ai with { MaxDepth = rank.AiDepth },
        Next = p.Next is { } next ? Harder(next, rank) : null,
    };
    private static int Clamp(int value) => Math.Clamp(value, 0, 100);
}
