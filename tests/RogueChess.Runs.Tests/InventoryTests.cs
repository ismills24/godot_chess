using System;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Runs;
using Xunit;

namespace RogueChess.Runs.Tests;

public class InventoryTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static InventoryPiece P(string piece, int col, int row, params string[] abilities) => new(piece, abilities, col, row);

    [Fact]
    public void Default_has_ten_pieces_one_king_pawns_in_front()
    {
        var inv = RunInventory.Default();
        Assert.Equal(10, inv.Pieces.Count);
        var king = Assert.Single(inv.Pieces, p => p.Piece == "king");
        Assert.Equal((2, 0), (king.Col, king.Row));
        Assert.All(inv.Pieces.Where(p => p.Row == 1), p => Assert.Equal("pawn", p.Piece));
        Assert.Equal(5, inv.Pieces.Count(p => p.Row == 1));
        Assert.Equal(3, inv.Relics.Count);
        Assert.Equal(2, inv.Consumables.Count);
        Assert.All(inv.Relics, Assert.Null);
        Assert.All(inv.Consumables, Assert.Null);
        inv.Validate(Catalog);
    }

    [Fact]
    public void Empty_payload_reads_as_default() => Assert.Equal(RunInventory.Default(), RunInventory.Read(new StatePayload()));

    [Fact]
    public void Round_trips_through_payload()
    {
        var ability = Catalog.Abilities.First().Id;
        var x = RunInventory.Default() with
        {
            Pieces = RunInventory.Default().Pieces.Select(p => p.Piece == "queen"
                ? p with { Abilities = new[] { ability }, Vars = new System.Collections.Generic.Dictionary<string, int[]> { [ability] = new[] { 2, 3 } } } : p).ToList(),
        };
        x.Validate(Catalog);
        var back = RunInventory.Read(x.ToPayload());
        Assert.Equal(x, back);
        Assert.Equal("inventory", x.ToPayload().Kind);
        Assert.Equal(1, x.ToPayload().Version);
        Assert.NotEqual(RunInventory.Default(), x);
    }

    public static TheoryData<string> Bad => new() { "two kings", "no king", "duplicate slot", "col 5", "row 2", "11 pieces",
        "unknown piece", "unknown ability", "4 relics", "3 consumables", "vars for uncarried ability", "null vars",
        "unknown relic", "unknown consumable", "null piece id" };

    private static RunInventory Broken(string kind)
    {
        var d = RunInventory.Default();
        var pieces = d.Pieces.ToList();
        switch (kind)
        {
            case "two kings": pieces[0] = P("king", 0, 0); break;
            case "no king": pieces.RemoveAll(p => p.Piece == "king"); break;
            case "duplicate slot": pieces[1] = P("knight", 0, 0); break;
            case "col 5": pieces[0] = P("rook", 5, 0); break;
            case "row 2": pieces[0] = P("rook", 0, 2); break;
            case "11 pieces": pieces.Add(P("pawn", 0, 0)); break;
            case "unknown piece": pieces[0] = P("dragon", 0, 0); break;
            case "unknown ability": pieces[0] = P("rook", 0, 0, "no-such-ability"); break;
            case "vars for uncarried ability": pieces[0] = pieces[0] with { Vars = new System.Collections.Generic.Dictionary<string, int[]> { ["x"] = new[] { 1 } } }; break;
            case "null vars":
                var carried = Catalog.Abilities.First().Id;
                pieces[0] = pieces[0] with { Abilities = new[] { carried }, Vars = new System.Collections.Generic.Dictionary<string, int[]> { [carried] = null! } }; break;
            case "unknown relic": return d with { Relics = new string?[] { "no-such-relic", null, null } };
            case "unknown consumable": return d with { Consumables = new string?[] { null, "no-such-consumable" } };
            case "null piece id": pieces[0] = pieces[0] with { Piece = null! }; break;
            case "4 relics": return d with { Relics = new string?[4] };
            case "3 consumables": return d with { Consumables = new string?[3] };
        }
        return d with { Pieces = pieces };
    }

    [Theory, MemberData(nameof(Bad))]
    public void Validate_rejects(string kind) => Assert.Throws<FormatException>(() => Broken(kind).Validate(Catalog));

    [Fact]
    public void ToArmy_pairs_pieces_with_slots()
    {
        var army = RunInventory.Default().ToArmy(Catalog);
        Assert.Equal(10, army.Count);
        var king = Assert.Single(army, a => a.Piece.Def.IsRoyal);
        Assert.Equal((2, 0), (king.Col, king.Row));
    }

    private static RunDefinition Prototype()
    {
        string dir = AppContext.BaseDirectory;
        while (!System.IO.File.Exists(System.IO.Path.Combine(dir, "run", "prototype.json"))) dir = System.IO.Path.GetDirectoryName(dir)!;
        return RunJson.Read<RunDefinition>(System.IO.File.ReadAllText(System.IO.Path.Combine(dir, "run", "prototype.json")));
    }

    [Fact]
    public void Start_fills_default_and_rejects_bad_inventory()
    {
        var definition = Prototype();
        var session = RunSession.Start(7, definition);
        Assert.Equal(10, RunInventory.Read(session.State.Inventory).Pieces.Count);

        var empty = definition with { Inventory = new StatePayload() };
        Assert.Equal(RunInventory.Default(), RunInventory.Read(RunSession.Start(7, empty).State.Inventory));

        var twoKings = definition with { Inventory = (RunInventory.Default() with { Pieces = Broken("two kings").Pieces }).ToPayload() };
        Assert.Throws<FormatException>(() => RunSession.Start(7, twoKings));

        var wrongKind = definition with { Inventory = StatePayload.From("tokens", new { count = 5 }) };
        var e = Assert.Throws<FormatException>(() => RunSession.Start(7, wrongKind));
        Assert.Contains("tokens", e.Message);
    }

    private static RunCommand Arrange(params (int, int)[] slots) =>
        RunCommand.Create("inventory.arrange", new ArrangeInventory(slots.Select(s => new Slot(s.Item1, s.Item2)).ToList()));

    /// <summary>The default army's slots with the king (index 2) and queen (index 3) swapped.</summary>
    private static (int, int)[] SwapKingAndQueen() =>
        RunInventory.Default().Pieces.Select((p, i) => i == 2 ? (3, 0) : i == 3 ? (2, 0) : (p.Col, p.Row)).ToArray();

    [Fact]
    public void Arrange_swaps_pieces()
    {
        var session = RunSession.Start(7, Prototype());
        Assert.True(session.Execute(Arrange(SwapKingAndQueen())).Accepted);
        var inv = RunInventory.Read(session.State.Inventory);
        inv.Validate(Catalog);
        Assert.Equal(10, inv.Pieces.Count);
        Assert.Equal(("king", 3), (inv.Pieces[2].Piece, inv.Pieces[2].Col));
        Assert.Equal(("queen", 2), (inv.Pieces[3].Piece, inv.Pieces[3].Col));
        Assert.Equal(RunInventory.Default().Pieces[0], inv.Pieces[0]);
    }

    [Fact]
    public void Arrange_may_move_a_piece_into_an_empty_slot()
    {
        var definition = Prototype() with { Inventory = (RunInventory.Default() with { Pieces = RunInventory.Default().Pieces.Take(9).ToList() }).ToPayload() };
        var session = RunSession.Start(7, definition);
        var slots = RunInventory.Read(session.State.Inventory).Pieces.Select(p => (p.Col, p.Row)).ToArray();
        slots[0] = (4, 1);
        Assert.True(session.Execute(Arrange(slots)).Accepted);
        Assert.Equal((4, 1), (RunInventory.Read(session.State.Inventory).Pieces[0].Col, RunInventory.Read(session.State.Inventory).Pieces[0].Row));
    }

    [Fact]
    public void Arrange_rejected_during_encounter()
    {
        var session = RunSession.Start(7, Prototype());
        Assert.True(session.Execute(RunCommand.Create("world.move", new WorldMove(2, 1))).Accepted);
        string before = RunJson.Hash(session.State);
        foreach (var command in new[] { Arrange(SwapKingAndQueen()),
            RunCommand.Create("inventory.arrange", new ArrangeInventory(SwapKingAndQueen().Select(s => new Slot(s.Item1, s.Item2)).ToList()), "hanging-pawn") })
        {
            var result = session.Execute(command);
            Assert.False(result.Accepted);
            Assert.Equal("You can only rearrange between games.", result.Reason);
        }
        Assert.Equal(before, RunJson.Hash(session.State));
    }

    [Fact]
    public void Arrange_rejects_wrong_count_duplicate_or_out_of_range()
    {
        var session = RunSession.Start(7, Prototype());
        string before = RunJson.Hash(session.State);
        var good = SwapKingAndQueen();
        var bad = new[]
        {
            good.Take(9).ToArray(),
            good.Append((0, 0)).ToArray(),
            good.Select((s, i) => i == 1 ? good[0] : s).ToArray(),
            good.Select((s, i) => i == 0 ? (5, 0) : s).ToArray(),
            good.Select((s, i) => i == 0 ? (0, 2) : s).ToArray(),
            good.Select((s, i) => i == 0 ? (-1, 0) : s).ToArray(),
        };
        foreach (var slots in bad) Assert.False(session.Execute(Arrange(slots)).Accepted);
        Assert.False(session.Execute(RunCommand.Create("inventory.arrange", new { })).Accepted);
        Assert.Equal(before, RunJson.Hash(session.State));
        Assert.Throws<FormatException>(() => RunInventory.Default().Arrange(new[] { new Slot(0, 0) }));
    }

    [Fact]
    public void Arrange_replays_from_trace()
    {
        var session = RunSession.Start(7, Prototype());
        Assert.True(session.Execute(Arrange(SwapKingAndQueen())).Accepted);
        var replay = RunSession.Replay(RunJson.Read<RunTrace>(RunJson.Write(session.Trace)));
        Assert.Equal(RunJson.Hash(session.State), RunJson.Hash(replay.State));
        Assert.Equal(session.State.Inventory.Data.ToString(), replay.State.Inventory.Data.ToString());
    }
}
