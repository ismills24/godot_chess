using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;

namespace RogueChess.Runs;

/// <summary>run/classes.json: the classes a Blitz run can start as.</summary>
public sealed record BlitzClasses
{
    public List<BlitzClass> Classes { get; init; } = new();
}

/// <summary>
/// A Blitz class: what the run starts with. Its army is either a fixed set (<see cref="Pieces"/>, slots in the case)
/// or drafted (<see cref="Draft"/>: the run's first stop offers generated sets). Relics fill up to 3 slots and
/// consumables up to 2, in order; slots not listed start empty.
/// </summary>
public sealed record BlitzClass
{
    public string Id { get; init; } = "";
    public string Name { get; init; } = "";
    public string Description { get; init; } = "";
    public List<string?> Relics { get; init; } = new();
    public List<string?> Consumables { get; init; } = new();
    public List<InventoryPiece>? Pieces { get; init; }
    public ArmyDraftParameters? Draft { get; init; }

    /// <summary>The run's starting inventory: the fixed set (or no pieces, for a draft) and the padded item slots.</summary>
    public RunInventory Inventory() => new()
    {
        Pieces = Pieces?.ToList() ?? new List<InventoryPiece>(),
        Relics = Pad(Relics, RunInventory.RelicSlots),
        Consumables = Pad(Consumables, RunInventory.ConsumableSlots),
    };

    public void Validate(Catalog catalog)
    {
        if (string.IsNullOrWhiteSpace(Id) || string.IsNullOrWhiteSpace(Name)) throw new FormatException("A class needs an id and a name.");
        if ((Pieces == null) == (Draft == null)) throw new FormatException($"Class '{Id}' needs either a fixed set of pieces or a draft, not both or neither.");
        if (Pieces is { Count: 0 }) throw new FormatException($"Class '{Id}' has an empty set of pieces.");
        if (Relics == null || Relics.Count > RunInventory.RelicSlots) throw new FormatException($"Class '{Id}' has more than {RunInventory.RelicSlots} relics.");
        if (Consumables == null || Consumables.Count > RunInventory.ConsumableSlots) throw new FormatException($"Class '{Id}' has more than {RunInventory.ConsumableSlots} consumables.");
        Inventory().Validate(catalog);
    }

    private static List<string?> Pad(List<string?>? items, int slots)
    {
        var list = (items ?? new()).Take(slots).ToList();
        while (list.Count < slots) list.Add(null);
        return list;
    }
}
