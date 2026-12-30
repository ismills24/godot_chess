using System;
using System.IO;
using System.Linq;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Engine.Encounters;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Xunit;
using Xunit.Abstractions;

namespace RogueChess.Engine.Tests;

public class EncounterTests
{
    private readonly ITestOutputHelper _out;
    public EncounterTests(ITestOutputHelper output) => _out = output;

    private static readonly Catalog Catalog = ContentLibrary.CreateCatalog();

    private static EncounterSet Prototype()
    {
        var dir = AppContext.BaseDirectory;
        while (!File.Exists(Path.Combine(dir, "encounters", "prototype.json"))) dir = Path.GetDirectoryName(dir)!;
        return EncounterSet.Parse(File.ReadAllText(Path.Combine(dir, "encounters", "prototype.json")));
    }

    [Theory]
    [InlineData(5)]
    [InlineData(6)]
    [InlineData(8)]
    public void Formation_is_centred(int width)
    {
        var s = new GameState(width, 6, RuleSet.Rogue);
        var king = new ArmyPiece(Catalog.Pieces.First(p => p.IsRoyal), System.Array.Empty<AbilityDef>());
        var pawn = new ArmyPiece(Catalog.Pieces.First(p => p.IsPawn), System.Array.Empty<AbilityDef>());
        EncounterGenerator.PlaceFormation(s, new[] { new SlotPiece(king, 2, 0), new SlotPiece(pawn, 0, 1) });
        int left = (width - 5) / 2;
        Assert.True(s.PieceAt(left + 2, 0)!.Def.IsRoyal);
        Assert.Equal(Side.White, s.PieceAt(left + 2, 0)!.Side);
        Assert.True(s.PieceAt(left, 1)!.Def.IsPawn);
    }

    [Fact]
    public void Formation_keeps_abilities()
    {
        var s = new GameState(6, 6, RuleSet.Rogue);
        var ability = Catalog.FindAbility("exploding")!;
        var pawn = new ArmyPiece(Catalog.Pieces.First(p => p.IsPawn), new[] { ability });
        EncounterGenerator.PlaceFormation(s, new[] { new SlotPiece(pawn, 1, 1) });
        Assert.True(s.PieceAt(1, 1)!.HasAbility(ability));
    }

    [Fact]
    public void Formation_rejects_narrow_board()
    {
        var s = new GameState(4, 6, RuleSet.Rogue);
        var pawn = new ArmyPiece(Catalog.Pieces.First(p => p.IsPawn), System.Array.Empty<AbilityDef>());
        Assert.Throws<InvalidOperationException>(() => EncounterGenerator.PlaceFormation(s, new[] { new SlotPiece(pawn, 0, 1) }));
    }

    [Theory]
    [InlineData(6)]
    [InlineData(7)]
    public void BuildBattle_with_empty_white_never_uses_ranks_0_and_1(int height)
    {
        var enemy = EncounterGenerator.GenerateArmy(new ArmySpec { PieceValue = 20 }, Catalog, 1);
        for (ulong seed = 1; seed <= 20; seed++)
        {
            var s = EncounterGenerator.BuildBattle(System.Array.Empty<ArmyPiece>(), enemy, 6, height, seed);
            for (int x = 0; x < 6; x++)
                for (int y = 0; y < 2; y++) Assert.Null(s.PieceAt(x, y));
        }
    }

    [Fact]
    public void Prototype_set_loads_and_names_only_unported_abilities_as_unknown()
    {
        var set = Prototype();
        Assert.Equal(new[] { "enemy-1", "enemy-2", "boss-1" }, set.Encounters.Select(e => e.Id));
        Assert.All(set.Encounters, e => Assert.Equal((6, 6), (e.Width, e.Height)));
        Assert.Equal(
            System.Array.Empty<string>(),
            set.UnknownAbilities(Catalog));
        Assert.Equal("\"casual\"", set.Encounters[0].Ai);
    }

    [Fact]
    public void Army_pieces_list_limits_what_the_budget_buys()
    {
        var spec = new ArmySpec { PieceValue = 20, HasKing = false, MinimumPawns = 0, Pieces = new[] { "Knight", "pawn" } };
        for (ulong seed = 1; seed <= 20; seed++)
        {
            var army = EncounterGenerator.GenerateArmy(spec, Catalog, seed);
            Assert.NotEmpty(army);
            Assert.All(army, p => Assert.True(p.Def == StandardPieces.Knight || p.Def == StandardPieces.Pawn, p.ToString()));
            Assert.True(army.Sum(p => p.Def.Value) <= 20);
        }
    }

    [Fact]
    public void Army_pieces_list_without_a_pawn_forces_no_pawns()
    {
        var spec = new ArmySpec { PieceValue = 9, MinimumPawns = 2, HasKing = false, Pieces = new[] { "Knight" } };
        var army = EncounterGenerator.GenerateArmy(spec, Catalog, 3);
        Assert.NotEmpty(army);
        Assert.All(army, p => Assert.Equal(StandardPieces.Knight, p.Def));
    }

    [Fact]
    public void Unknown_piece_ids_in_an_encounter_set_are_listed()
    {
        var set = EncounterSet.Parse("""{ "player": { "pieces": ["Knight", "Dragon"] }, "encounters": [] }""");
        Assert.Equal(new[] { "Dragon" }, set.UnknownPieces(Catalog));
    }

    [Theory]
    [InlineData(8, 0)]
    [InlineData(10, 1)]
    [InlineData(16, 4)]
    public void Armies_respect_their_budgets(int pieceValue, int abilityValue)
    {
        for (ulong seed = 1; seed <= 200; seed++)
        {
            var army = EncounterGenerator.GenerateArmy(new ArmySpec { PieceValue = pieceValue, AbilityValue = abilityValue }, Catalog, seed);
            Assert.Single(army, p => p.Def.IsRoyal);
            Assert.True(army.Count(p => p.Def.IsPawn) >= 2);
            Assert.Equal(pieceValue, army.Sum(p => p.Def.Value)); // pawns make every budget exactly spendable
            int abilities = army.Sum(p => p.Abilities.Sum(a => a.Value));
            Assert.InRange(abilities, 0, abilityValue);
            Assert.All(army, p => Assert.Equal(p.Abilities.Count, p.Abilities.Distinct().Count()));
        }
    }

    [Fact]
    public void The_player_gets_one_starting_ability_on_its_most_valuable_piece()
    {
        var spec = Prototype().Player;
        for (ulong seed = 1; seed <= 100; seed++)
        {
            var army = EncounterGenerator.GenerateArmy(spec, Catalog, seed);
            var gifted = Assert.Single(army, p => p.Abilities.Count > 0);
            Assert.Equal(army.Where(p => !p.Def.IsRoyal).Max(p => p.Def.Value), gifted.Def.Value);
            Assert.Contains(gifted.Abilities[0].Id, new[] { "exploding", "phantom", "predator", "fire-mage", "freeze-mage", "wall-placement", "marksman", "revenant", "chrono-capture" });
        }
    }

    [Fact]
    public void A_random_starting_carrier_can_be_any_non_royal_piece_pawns_included()
    {
        // The sewer's rat-catcher: one random piece starts Infected, no ability budget.
        var spec = new ArmySpec { PieceValue = 8, MinimumPawns = 2, StartingAbilities = new[] { "infected" }, RandomStartingAbilityCarrier = true };
        bool pawn = false, other = false;
        for (ulong seed = 1; seed <= 100; seed++)
        {
            var army = EncounterGenerator.GenerateArmy(spec, Catalog, seed);
            var carrier = Assert.Single(army, p => p.Abilities.Count > 0);
            Assert.False(carrier.Def.IsRoyal);
            Assert.Equal("infected", Assert.Single(carrier.Abilities).Id);
            if (carrier.Def.IsPawn) pawn = true; else other = true;
        }
        Assert.True(pawn && other, "over 100 seeds the carrier should be a pawn sometimes and another piece sometimes");
    }

    [Fact]
    public void Battles_put_each_army_in_its_own_half_with_kings_in_the_back_middle()
    {
        var set = Prototype();
        for (ulong seed = 1; seed <= 100; seed++)
        {
            foreach (var enc in set.Encounters)
            {
                var g = EncounterGenerator.Generate(set, enc, Catalog, seed);
                var s = g.State;
                Assert.Equal(Side.White, s.SideToMove);
                Assert.Equal(g.Player.Count, s.PiecesOnBoard(Side.White).Count());
                Assert.Equal(g.Enemy.Count, s.PiecesOnBoard(Side.Black).Count());
                Assert.All(s.PiecesOnBoard(Side.White), p => Assert.InRange(s.RankOf(p.Square), 0, 2));
                Assert.All(s.PiecesOnBoard(Side.Black), p => Assert.InRange(s.RankOf(p.Square), 3, 5));

                var wk = s.PiecesOnBoard(Side.White).Single(p => p.Def.IsRoyal);
                var bk = s.PiecesOnBoard(Side.Black).Single(p => p.Def.IsRoyal);
                Assert.Equal(0, s.RankOf(wk.Square));
                Assert.Equal(5, s.RankOf(bk.Square));
                Assert.InRange(s.FileOf(wk.Square), 2, 3);
                Assert.InRange(s.FileOf(bk.Square), 2, 3);

                Assert.Equal(s.ComputeHashFromScratch(), s.Hash);
            }
        }
    }

    [Fact]
    public void The_same_seed_gives_the_same_battle()
    {
        var set = Prototype();
        var a = EncounterGenerator.Generate(set, set.Encounters[2], Catalog, 42);
        var b = EncounterGenerator.Generate(set, set.Encounters[2], Catalog, 42);
        var c = EncounterGenerator.Generate(set, set.Encounters[2], Catalog, 43);
        Assert.Equal(a.State.Dump(), b.State.Dump());
        Assert.NotEqual(a.State.Dump(), c.State.Dump());
    }

    /// <summary>
    /// Informational: how long AI-vs-AI encounter battles run. The battle loop is meant to be quick (a handful of
    /// good moves), so these numbers matter for design; the assertion only checks that games play out.
    /// </summary>
    [Fact]
    public void Encounter_battles_play_out_with_the_ai()
    {
        var set = Prototype();
        var factory = new AgentFactory();
        int decided = 0, games = 0;
        long totalPlies = 0;
        var started = System.Diagnostics.Stopwatch.StartNew();
        foreach (var enc in set.Encounters)
        {
            for (ulong seed = 1; seed <= 4; seed++)
            {
                var g = EncounterGenerator.Generate(set, enc, Catalog, seed);
                var s = g.State;
                var white = factory.Create(AgentProfile.Club with { Seed = seed });
                var black = factory.CreateFromJson(enc.Ai!);
                var outcome = GameOutcome.Ongoing;
                int ply = 0;
                for (; ply < 120 && (outcome = s.Rules.Evaluate(s)) == GameOutcome.Ongoing; ply++)
                {
                    var move = (s.SideToMove == Side.White ? white : black).Decide(s).Move;
                    if (move == null) break;
                    Game.PlayTurn(s, move.Value);
                }
                games++;
                totalPlies += ply;
                if (outcome is GameOutcome.WhiteWins or GameOutcome.BlackWins) decided++;
                _out.WriteLine($"{enc.Id} seed {seed}: {outcome} after {ply} plies. Player: {string.Join(", ", g.Player)} | Enemy: {string.Join(", ", g.Enemy)}");
            }
        }
        _out.WriteLine($"{decided}/{games} decided, average {totalPlies / (double)games:0.0} plies, {started.ElapsedMilliseconds} ms total");
        Assert.True(decided >= games / 2, $"only {decided}/{games} battles reached a result");
    }
}
