using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Encounters;
using RogueChess.Runs;
using Xunit;
using Step = RogueChess.Runs.Tests.EncounterContractHarness.Step;

namespace RogueChess.Runs.Tests;

/// <summary>The army draft stop: three generated sets on offer, picking one becomes the run's army.</summary>
public class ArmyDraftTests
{
    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();
    private static readonly ArmyDraftParameters Protagonist = new(3, 12, 3);
    private static readonly Dictionary<string, int> Values = new() { ["pawn"] = 1, ["knight"] = 3, ["bishop"] = 3, ["rook"] = 5, ["queen"] = 9, ["king"] = 0 };

    private static EncounterDefinition Draft => new()
        { Id = "army-draft", Name = "Choose your army", Kind = "army-draft", X = 1, Y = 0, Parameters = RunJson.Data(Protagonist) };

    private static IReadOnlyList<IReadOnlyList<string>> Offers(ulong seed)
        => new ArmyDraftHandler().Generate(Draft, seed).As<ArmyDraftState>("army-draft").Offers;

    private static RunInventory Undrafted => new()
    {
        Pieces = Array.Empty<InventoryPiece>(), Relics = new string?[3], Consumables = new string?[] { "pawn-in-a-bottle", null },
    };

    private static RunDefinition Definition() => new()
    {
        Width = 3, Height = 1, StartX = 0, Linear = true, EndOnLoss = true, Inventory = Undrafted.ToPayload(),
        Encounters = new()
        {
            Draft,
            new() { Id = "battle", Kind = "battle", X = 2, Y = 0, Parameters = RunJson.Data(new BattleParameters
            {
                Width = 6, Height = 6, Enemy = new ArmySpec { PieceValue = 8, MinimumPawns = 3 },
                Ai = AgentProfile.Casual with { MaxDepth = 1, NodeBudget = 1500, QuiescenceDepth = 1 },
            }) },
        },
    };

    private static RunCommand Pick(int index) => RunCommand.Create(ArmyDraftHandler.PickCommand, new DraftPick(index), "army-draft");

    [Fact]
    public void Offers_three_different_sets_of_twelve_with_three_pawns_and_a_king()
    {
        for (ulong seed = 1; seed <= 200; seed++)
        {
            var offers = Offers(seed);
            Assert.Equal(3, offers.Count);
            Assert.Equal(3, offers.Select(o => string.Join(",", o.OrderBy(x => x))).Distinct().Count());
            foreach (var set in offers)
            {
                Assert.Single(set, p => p == "king");
                Assert.True(set.Count(p => p == "pawn") >= 3, string.Join(",", set));
                Assert.True(set.Count(p => p != "king") <= 9, string.Join(",", set));
                Assert.Equal(12, set.Sum(p => Values[p]));
            }
        }
    }

    [Fact]
    public void Same_seed_same_offers()
    {
        Assert.Equal(RunJson.Hash(Offers(7)), RunJson.Hash(Offers(7)));
        Assert.NotEqual(RunJson.Hash(Offers(7)), RunJson.Hash(Offers(8)));
    }

    [Fact]
    public void Offers_list_the_king_first_then_by_value()
    {
        foreach (var set in Offers(11))
        {
            Assert.Equal("king", set[0]);
            var rest = set.Skip(1).ToList();
            Assert.Equal(rest.OrderByDescending(p => Values[p]).ThenBy(p => p, StringComparer.Ordinal), rest);
        }
    }

    [Fact]
    public void Pick_writes_the_arranged_set_and_completes_without_a_loss()
    {
        IReadOnlyList<string>? chosen = null;
        EncounterContractHarness.Verify(9, Definition(), new[]
        {
            new Step(RunCommand.Create("world.move", new WorldMove(1, 0)), Verify: s =>
            {
                Assert.Equal("army-draft", s.ActiveEncounterId);
                chosen = s.Encounters[0].Data.As<ArmyDraftState>("army-draft").Offers[1];
            }),
            new Step(Pick(3), Accepted: false),
            new Step(Pick(1), Verify: s =>
            {
                var inventory = RunInventory.Read(s.Inventory);
                Assert.Equal(Undrafted.Arranged(chosen!).Pieces, inventory.Pieces);
                Assert.Equal(new string?[] { "pawn-in-a-bottle", null }, inventory.Consumables);
                Assert.Equal("left", s.Encounters[0].Outcome);
                Assert.Equal(RunPhase.Overworld, s.Phase);
            }),
            new Step(Pick(0), Accepted: false),
            new Step(RunCommand.Create("world.move", new WorldMove(2, 0)), Verify: s => Assert.Equal("battle", s.ActiveEncounterId)),
        });
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(3)]
    public void Bad_index_is_rejected(int index)
    {
        var session = RunSession.Start(4, Definition());
        Assert.True(session.Execute(RunCommand.Create("world.move", new WorldMove(1, 0))).Accepted);
        Assert.False(session.Execute(Pick(index)).Accepted);
        Assert.False(session.Execute(RunCommand.Create("shop.leave", new { }, "army-draft")).Accepted);
        Assert.False(session.Execute(RunCommand.Create("battle.resign", new { }, "army-draft")).Accepted);
        Assert.Equal("army-draft", session.State.ActiveEncounterId);
    }

    [Fact]
    public void Arranged_places_king_centre_back_and_pawns_front_from_the_centre()
    {
        var inventory = Undrafted.Arranged(new[] { "king", "pawn", "pawn", "pawn", "queen" });
        var at = inventory.Pieces.ToDictionary(p => (p.Col, p.Row), p => p.Piece);
        Assert.Equal(5, at.Count);
        Assert.Equal("king", at[(2, 0)]);
        Assert.Equal("pawn", at[(2, 1)]);
        Assert.Equal("pawn", at[(1, 1)]);
        Assert.Equal("pawn", at[(3, 1)]);
        Assert.Equal("queen", at[(1, 0)]);
        inventory.Validate(Catalog);
    }

    [Fact]
    public void Arranged_spills_extra_pawns_to_the_back_row_and_fills_all_ten_slots()
    {
        var ids = new[] { "king" }.Concat(Enumerable.Repeat("pawn", 7)).Concat(new[] { "knight", "bishop" }).ToList();
        var inventory = Undrafted.Arranged(ids);
        Assert.Equal(10, inventory.Pieces.Select(p => (p.Col, p.Row)).Distinct().Count());
        Assert.All(inventory.Pieces.Where(p => p.Row == 1), p => Assert.Equal("pawn", p.Piece));
        inventory.Validate(Catalog);
    }

    [Fact]
    public void An_undrafted_inventory_is_valid_but_cannot_fight()
    {
        Undrafted.Validate(Catalog);
        Assert.Throws<FormatException>(() => Undrafted.ToArmy(Catalog));
    }
}
