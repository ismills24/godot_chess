using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Serialization;
using RogueChess.Engine.Content;
using RogueChess.Engine.Encounters;

namespace RogueChess.Runs;

/// <summary>One piece in the case: its piece id, the ability ids it carries (with their variables, if any) and its slot.
/// <c>Col</c> is 0-4 left to right; <c>Row</c> 0 is the back rank and 1 the rank in front of it.</summary>
public sealed record InventoryPiece(string Piece, IReadOnlyList<string> Abilities, int Col, int Row)
{
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyDictionary<string, int[]>? Vars { get; init; }

    public bool Equals(InventoryPiece? other) => other != null && Piece == other.Piece && Col == other.Col && Row == other.Row
        && Abilities.SequenceEqual(other.Abilities) && VarsEqual(Vars, other.Vars);
    public override int GetHashCode() => HashCode.Combine(Piece, Col, Row, Abilities.Count);

    private static bool VarsEqual(IReadOnlyDictionary<string, int[]>? a, IReadOnlyDictionary<string, int[]>? b)
    {
        if (a == null || b == null) return a == b;
        return a.Count == b.Count && a.All(kv => b.TryGetValue(kv.Key, out var o) && kv.Value.SequenceEqual(o));
    }
}

/// <summary>A slot in the case, as in <see cref="InventoryPiece"/>.</summary>
public sealed record Slot(int Col, int Row);

/// <summary>The <c>inventory.arrange</c> command: <c>Slots[i]</c> is the new slot of <c>Pieces[i]</c>.</summary>
public sealed record ArrangeInventory(IReadOnlyList<Slot> Slots);

/// <summary>The player's persistent army (a 5x2 case) plus relic and consumable slots, stored in
/// <see cref="RunState.Inventory"/> as a payload of kind "inventory".</summary>
public sealed record RunInventory
{
    public const string Kind = "inventory";
    public const int Columns = 5, Rows = 2, RelicSlots = 3, ConsumableSlots = 2;

    public IReadOnlyList<InventoryPiece> Pieces { get; init; } = Array.Empty<InventoryPiece>();
    public IReadOnlyList<string?> Relics { get; init; } = new string?[RelicSlots];
    public IReadOnlyList<string?> Consumables { get; init; } = new string?[ConsumableSlots];

    /// <summary>Row 1 is pawns; row 0 is rook, knight, king, queen, bishop (king centred).</summary>
    public static RunInventory Default()
    {
        string[] back = { "rook", "knight", "king", "queen", "bishop" };
        var pieces = new List<InventoryPiece>();
        for (int c = 0; c < Columns; c++) pieces.Add(new InventoryPiece(back[c], Array.Empty<string>(), c, 0));
        for (int c = 0; c < Columns; c++) pieces.Add(new InventoryPiece("pawn", Array.Empty<string>(), c, 1));
        return new RunInventory { Pieces = pieces };
    }

    /// <summary>An empty <c>data</c> object means "no inventory written": the default army.</summary>
    public static RunInventory Read(StatePayload payload)
    {
        if (payload.Kind != Kind || payload.Version != 1) throw new FormatException(payload.Kind != Kind
            ? $"The run's inventory must be of kind '{Kind}', not '{payload.Kind}'."
            : $"Unsupported {Kind} state version {payload.Version}.");
        if (payload.Data.ValueKind == JsonValueKind.Object && !payload.Data.EnumerateObject().Any()) return Default();
        return RunJson.Decode<RunInventory>(payload.Data);
    }

    public StatePayload ToPayload() => StatePayload.From(Kind, this);

    public void Validate(Catalog catalog)
    {
        if (Pieces == null || Relics == null || Consumables == null) throw new FormatException("The inventory is missing pieces, relics or consumables.");
        if (Pieces.Count > Columns * Rows) throw new FormatException($"The inventory holds {Pieces.Count} pieces; the case has {Columns * Rows} slots.");
        if (Relics.Count != RelicSlots) throw new FormatException($"The inventory needs exactly {RelicSlots} relic slots, not {Relics.Count}.");
        if (Consumables.Count != ConsumableSlots) throw new FormatException($"The inventory needs exactly {ConsumableSlots} consumable slots, not {Consumables.Count}.");
        var slots = new HashSet<(int, int)>();
        int kings = 0;
        foreach (var p in Pieces)
        {
            if (p == null || p.Abilities == null) throw new FormatException("An inventory piece is missing its fields.");
            if (p.Col < 0 || p.Col >= Columns || p.Row < 0 || p.Row >= Rows)
                throw new FormatException($"Inventory slot ({p.Col},{p.Row}) is outside the {Columns}x{Rows} case.");
            if (!slots.Add((p.Col, p.Row))) throw new FormatException($"Two inventory pieces share slot ({p.Col},{p.Row}).");
            if (string.IsNullOrEmpty(p.Piece)) throw new FormatException("An inventory piece has no piece id.");
            var def = catalog.FindPiece(p.Piece) ?? throw new FormatException($"Unknown inventory piece '{p.Piece}'.");
            if (def.IsRoyal) kings++;
            foreach (var a in p.Abilities)
                if (a == null || catalog.FindAbility(a) == null) throw new FormatException($"Unknown inventory ability '{a}' on {p.Piece}.");
            if (p.Vars != null)
                foreach (var (key, value) in p.Vars)
                    if (value == null) throw new FormatException($"Inventory ability '{key}' on {p.Piece} has null variables.");
                    else if (!p.Abilities.Contains(key)) throw new FormatException($"Inventory ability variables for '{key}', which {p.Piece} doesn't carry.");
        }
        // No pieces at all: the army isn't chosen yet (an army draft fills it); it can't fight until then (ToArmy).
        if (Pieces.Count > 0 && kings != 1) throw new FormatException($"The inventory needs exactly one king, not {kings}.");
        foreach (var r in Relics)
            if (r != null && catalog.FindRelic(r) == null) throw new FormatException($"Unknown inventory relic '{r}'.");
        foreach (var c in Consumables)
            if (c != null && catalog.FindConsumable(c) == null) throw new FormatException($"Unknown inventory consumable '{c}'.");
    }

    /// <summary>The same inventory with <c>Pieces[i]</c> moved to <c>slots[i]</c>. Throws <see cref="FormatException"/>
    /// on a wrong count, a slot outside the case or two pieces in one slot.</summary>
    public RunInventory Arrange(IReadOnlyList<Slot> slots)
    {
        if (slots == null || slots.Count != Pieces.Count)
            throw new FormatException($"Arranging needs a slot for each of the {Pieces.Count} pieces, not {slots?.Count ?? 0}.");
        var taken = new HashSet<(int, int)>();
        foreach (var s in slots)
        {
            if (s == null || s.Col < 0 || s.Col >= Columns || s.Row < 0 || s.Row >= Rows)
                throw new FormatException($"Slot ({s?.Col},{s?.Row}) is outside the {Columns}x{Rows} case.");
            if (!taken.Add((s.Col, s.Row))) throw new FormatException($"Two pieces can't share slot ({s.Col},{s.Row}).");
        }
        return this with { Pieces = Pieces.Select((p, i) => p with { Col = slots[i].Col, Row = slots[i].Row }).ToList() };
    }

    /// <summary>The pieces as engine army pieces, each with its slot. Validates first; ordered by row, then column.</summary>
    public IReadOnlyList<SlotPiece> ToArmy(Catalog catalog)
    {
        Validate(catalog);
        if (Pieces.Count == 0) throw new FormatException("Choose your army first.");
        return Pieces.OrderBy(p => p.Row).ThenBy(p => p.Col).Select(p =>
        {
            var abilities = p.Abilities.Select(a => catalog.FindAbility(a)!).ToList();
            Dictionary<AbilityDef, int[]>? vars = p.Vars?.ToDictionary(kv => catalog.FindAbility(kv.Key)!, kv => kv.Value.ToArray());
            return new SlotPiece(new ArmyPiece(catalog.FindPiece(p.Piece)!, abilities, vars), p.Col, p.Row);
        }).ToList();
    }

    private static readonly Lazy<Catalog> Standard = new(ContentLibrary.CreateCatalog);
    private static readonly Slot[] PawnSlots =
        { new(2, 1), new(1, 1), new(3, 1), new(0, 1), new(4, 1), new(1, 0), new(3, 0), new(0, 0), new(4, 0) };
    private static readonly Slot[] OtherSlots =
        { new(1, 0), new(3, 0), new(0, 0), new(4, 0), new(2, 1), new(1, 1), new(3, 1), new(0, 1), new(4, 1) };

    /// <summary>This inventory's relics and consumables with <paramref name="pieceIds"/> (no abilities) as its army,
    /// arranged in the case: the king centred on the back row; pawns on the front row from the centre out, then the
    /// back row; other pieces, most valuable first, on the back row from the centre out, then any slot left.
    /// Throws <see cref="FormatException"/> for an unknown piece or more pieces than slots.</summary>
    public RunInventory Arranged(IEnumerable<string> pieceIds)
    {
        var catalog = Standard.Value;
        var defs = pieceIds.Select(id => catalog.FindPiece(id) ?? throw new FormatException($"Unknown piece '{id}'.")).ToList();
        if (defs.Count > Columns * Rows) throw new FormatException($"{defs.Count} pieces don't fit the {Columns * Rows}-slot case.");
        var taken = new HashSet<Slot>();
        var pieces = new List<InventoryPiece>();
        void Place(string id, IEnumerable<Slot> order)
        {
            var slot = order.First(s => !taken.Contains(s));
            taken.Add(slot);
            pieces.Add(new InventoryPiece(id, Array.Empty<string>(), slot.Col, slot.Row));
        }
        foreach (var d in defs.Where(d => d.IsRoyal)) Place(d.Id, new[] { new Slot(2, 0) }.Concat(OtherSlots).Concat(PawnSlots));
        foreach (var d in defs.Where(d => d.IsPawn)) Place(d.Id, PawnSlots.Concat(OtherSlots));
        foreach (var d in defs.Where(d => !d.IsRoyal && !d.IsPawn).OrderByDescending(d => d.Value).ThenBy(d => d.Id, StringComparer.Ordinal))
            Place(d.Id, OtherSlots.Concat(PawnSlots));
        return this with { Pieces = pieces };
    }

    /// <summary>The consumables held, one entry per kind in slot order, with how many slots hold it. Validates first.</summary>
    public IReadOnlyList<(ConsumableDef Def, int Charges)> ConsumableCharges(Catalog catalog)
    {
        Validate(catalog);
        return Consumables.Where(c => c != null).GroupBy(c => c!, StringComparer.Ordinal)
            .Select(g => (catalog.FindConsumable(g.Key)!, g.Count())).ToList();
    }

    /// <summary>The same inventory with the first slot holding <paramref name="consumableId"/> emptied. Throws
    /// <see cref="FormatException"/> if no slot holds it.</summary>
    public RunInventory Spend(string consumableId)
    {
        var slots = Consumables.ToList();
        int i = slots.FindIndex(c => c == consumableId);
        if (i < 0) throw new FormatException($"The inventory holds no '{consumableId}'.");
        slots[i] = null;
        return this with { Consumables = slots };
    }

    public bool Equals(RunInventory? other) => other != null && Pieces.SequenceEqual(other.Pieces)
        && Relics.SequenceEqual(other.Relics) && Consumables.SequenceEqual(other.Consumables);
    public override int GetHashCode() => HashCode.Combine(Pieces.Count, Relics.Count, Consumables.Count);
}
