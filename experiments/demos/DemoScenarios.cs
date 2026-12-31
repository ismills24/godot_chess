using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Content.Consumables;
using RogueChess.Engine.Content.Relics;
using RogueChess.Engine.Content.Spells;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Rules;

namespace GodotChess.Experiments.Demos;

/// <summary>
/// One scripted step of a demo. <see cref="Move"/> is engine move text ("a1a5", "a1a5@marksman",
/// "use:fortify-potion@a3"), or "show:&lt;square&gt;" to highlight that piece's legal moves without playing one.
/// </summary>
public sealed record DemoStep(string Move, string Caption = "", double Hold = 0.8);

/// <summary>
/// A feature demo: a small position, its setup (abilities, tiles, globals) and a script of moves. The real
/// engine plays every step, so the demo shows exactly what the rules do. <see cref="Folder"/> and
/// <see cref="Id"/> name the output file (&lt;demosDir&gt;/&lt;Folder&gt;/&lt;Id&gt;.gif).
/// </summary>
public sealed record DemoScenario(
    string Id, string Folder, string Title, string Blurb, string Fen,
    Action<GameState> Setup, DemoStep[] Steps, bool ShowClocks = false)
{
    public GameState Build()
    {
        var s = RogueChess.Engine.Notation.Fen.Parse(Fen, RuleSet.Rogue);
        s.SeedRandom(7);
        Setup(s);
        s.ClearHistory();
        return s;
    }
}

public static class DemoScenarios
{
    private static int Sq(GameState s, string name) => MoveText.ParseSquare(s, name);

    private static Piece At(GameState s, string name)
        => s.PieceAt(Sq(s, name)) ?? throw new InvalidOperationException($"no piece on {name}");

    private static Action<GameState> Grant(params (string Square, AbilityDef Ability)[] grants) => s =>
    {
        foreach (var (sq, ability) in grants) s.GrantAbility(At(s, sq), ability);
    };

    private static (int X, int Y)[] Rows(int width, params int[] ranks)
        => ranks.SelectMany(y => Enumerable.Range(0, width).Select(x => (x, y))).ToArray();

    public static readonly DemoScenario[] All =
    {
        // ------------------------------------------------------------------ abilities
        new("marksman", "abilities", "Marksman", "Once per game, shoots an enemy it could capture and stays where it is.",
            "5k/n5/6/6/6/R4K w - - 0 1", Grant(("a1", MarksmanAbility.Instance)),
            new DemoStep[] { new("a1a5@marksman", "The rook shoots the knight from range and doesn't move."), new("f6e6") }),

        new("piercing", "abilities", "Piercing", "Jumps over the piece it captures and takes the enemy behind it instead.",
            "5k/n5/p5/6/6/R4K w - - 0 1", Grant(("a1", PiercingAbility.Instance)),
            new DemoStep[] { new("a1a4", "The rook attacks the pawn, leaps it and takes the knight behind."), new("f6e6") }),

        new("bouncer", "abilities", "Bouncer", "Knocks its target one square along its last step, then destroys it, and whatever it hits.",
            "5k/6/6/2pb2/6/1N3K w - - 0 1", Grant(("b1", BouncerAbility.Instance)),
            new DemoStep[] { new("b1c3", "Up two, then right: the pawn is knocked right into the bishop. Both die.", 1.4), new("f6e6") }),

        new("armored", "abilities", "Armored", "Each armor point cancels one death, a capture or anything else. At 0 the armor breaks.",
            "5k/6/p5/6/6/R4K w - - 0 1", Grant(("a4", ArmoredAbility.Instance)),
            new DemoStep[]
            {
                new("a1a4", "The rook takes the armored pawn... the armor holds. The rook is thrown back.", 1.4),
                new("f6e6"),
                new("a1a4", "The armor broke on that hit: this time the pawn falls.", 1.2),
            }),

        new("phantom", "abilities", "Phantom", "Its sliding moves pass straight through friendly pieces.",
            "5k/n5/6/6/P5/R4K w - - 0 1", Grant(("a1", PhantomAbility.Instance)),
            new DemoStep[] { new("show:a1", "Its own pawn doesn't block it..."), new("a1a5", "...so the rook slides through and takes the knight.") }),

        new("exploding", "abilities", "Exploding", "When it dies, every piece next to it dies too, friend or foe.",
            "5k/3p2/1Pn3/6/B5/5K w - - 0 1", Grant(("c4", ExplodingAbility.Instance)),
            new DemoStep[] { new("a2c4", "The bishop takes the exploding knight... and the blast takes everyone around it."), new("f6e6") }),

        new("infected", "abilities", "Infected", "When captured, it releases a 3x3 gas cloud: every piece in it catches Rot and drops a rank every 4 turns.",
            "5k/6/1p1p2/2n1B1/3P2/2Q2K w - - 0 1", Grant(("c3", InfectedAbility.Instance)),
            new DemoStep[] { new("c1c3", "The queen takes the Infected knight... and its gas rots everyone around it.", 1.4),
                new("f6e6", "", 0.3), new("f1e1", "Two turns: plain Rot would have struck by now. This rot is slower.", 1.0),
                new("e6f6", "", 0.3), new("e1f1", "Three turns: the pawn's rot spreads to the bishop, just as slow.", 1.0),
                new("f6e6", "", 0.3),
                new("f1e1", "Four turns: the queen rots into a rook, the pawn rots away.", 1.6) }),

        new("revenant", "abilities", "Revenant", "When it dies it leaves a tomb; an ally stepping on the tomb brings it back.",
            "r4k/6/6/NR4/6/5K b - - 0 1", s => { s.GrantAbility(At(s, "a3"), RevenantAbility.Instance); s.GrantAbility(At(s, "a6"), MarksmanAbility.Instance); },
            new DemoStep[] { new("a6a3@marksman", "The Revenant knight is shot and leaves a tomb."), new("b3a3", "An ally steps on the tomb: the knight rises again.", 1.2) }),

        new("scapegoat", "abilities", "Scapegoat", "Dies in place of an adjacent ally.",
            "5k/4b1/6/2N3/2P3/5K b - - 0 1", Grant(("c2", ScapegoatAbility.Instance)),
            new DemoStep[] { new("e5c3", "The bishop goes for the knight; the Scapegoat pawn dies instead.", 1.2) }),

        new("predator", "abilities", "Predator", "Each kill evolves it: Pawn → Knight → Bishop → Rook → Queen.",
            "k5/4p1/6/2p1p1/6/1N3K w - - 0 1", Grant(("b1", PredatorAbility.Instance)),
            new DemoStep[] { new("b1c3", "First kill: the knight becomes a bishop."), new("a6b6"),
                new("c3e5", "Second kill: a rook."), new("b6a6"), new("e5e3", "Third kill: a queen.", 1.2) }),

        new("chrono-capture", "abilities", "ChronoCapture", "Every enemy this piece kills adds 5 seconds to its owner's clock.",
            "5k/n5/6/6/6/R4K w - - 0 1", Grant(("a1", ChronoCaptureAbility.Instance)),
            new DemoStep[] { new("a1a5", "A kill: White's clock gains 5 seconds.", 1.2) }, ShowClocks: true),

        new("cannibal", "abilities", "Cannibal", "Can only capture pieces of its own side.",
            "5k/n5/6/P5/6/R4K w - - 0 1", Grant(("a1", CannibalAbility.Instance)),
            new DemoStep[] { new("show:a1", "It can't attack the knight, only its own pawn."), new("a1a3", "The rook eats its own pawn.", 1.2) }),

        new("fire-mage", "abilities", "Fire Mage (and On Fire)", "Instead of moving, sets a square within 2 on fire. A piece that enters burns to death after 3 of its turns.",
            "k5/4n1/6/6/2B3/5K w - - 0 1", Grant(("c2", CasterAbility.FireMage)),
            new DemoStep[] { new("c2c4@fire-mage", "The bishop casts fire on c4."), new("e5c4", "The knight walks into the fire and catches alight."),
                new("f1e1"), new("c4b6", "It still moves, but it's burning..."), new("e1f1"), new("a6a5", "...and it burns to death.", 1.4) }),

        new("freeze-mage", "abilities", "Freeze Mage (and Frozen)", "Instead of moving, freezes a square within 2. A piece that enters can't move or capture for 3 of its turns.",
            "k5/4n1/6/6/2B3/5K w - - 0 1", Grant(("c2", CasterAbility.FreezeMage)),
            new DemoStep[] { new("c2c4@freeze-mage", "The bishop freezes c4."), new("e5c4", "The knight walks onto the ice and freezes."),
                new("show:c4", "Frozen: it has no moves for 3 turns.", 1.2) }),

        new("trapped", "abilities", "Trapped", "A trapped piece can't move or capture until a friendly piece frees it: the friend \"captures\" it, stays where it is, and the trap breaks. Freeing costs the turn.",
            "5k/p5/6/6/2N3/R4K w - - 0 1", Grant(("a1", TrappedAbility.Instance)),
            new DemoStep[] { new("show:a1", "Trapped: the rook has no moves.", 1.0),
                new("c2a1@free", "The knight \"captures\" its own rook to free it, and stays put."),
                new("f6e6", ""),
                new("a1a5", "Free again: the rook takes the pawn.", 1.2) }),

        new("wall-placement", "abilities", "Wall Placement", "Instead of moving, raises a wall on a square within 2.",
            "5k/6/r5/6/6/1R3K w - - 0 1", Grant(("b1", CasterAbility.WallPlacement)),
            new DemoStep[] { new("b1a2@wall-placement", "The rook raises a wall on a2."), new("show:a4", "The black rook's slide now stops at the wall.", 1.2) }),

        // ------------------------------------------------------------------ spell generators (power-ups that bank spells)
        new("net-thrower", "abilities", "Net Thrower", "Spell generator: at the end of every 4th turn of its owner, banks a Throw Net. Throw Net traps an enemy that isn't a king. Casting a spell doesn't end the turn; you bank one spell at most.",
            "5k/6/3r2/6/6/1N3K w - - 0 1", s => s.GrantAbility(At(s, "b1"), PeriodicSpellGenerator.NetThrower, 2),
            new DemoStep[] { new("f1e1", "The knight counts White's turns: 3 of 4.", 0.6), new("f6e6", "", 0.3),
                new("e1f1", "The 4th turn ends: White banks a Throw Net.", 1.0), new("e6f6", "", 0.3),
                new("spell:throw-net@d4", "White nets the rook. Casting doesn't end the turn...", 1.0),
                new("b1c3", "...so White still moves.", 0.6),
                new("f6e6", "The netted rook can't move until an ally frees it.", 1.4) }),

        new("mason", "abilities", "Mason", "Spell generator: at the end of every 4th turn of its owner, banks a Raise Wall. Raise Wall puts a wall on any empty square, even next to a king. Casting a spell doesn't end the turn; you bank one spell at most.",
            "5k/6/3r2/6/6/1N3K w - - 0 1", s => s.GrantAbility(At(s, "b1"), PeriodicSpellGenerator.Mason, 2),
            new DemoStep[] { new("f1e1", "The knight counts White's turns: 3 of 4.", 0.6), new("f6e6", "", 0.3),
                new("e1f1", "The 4th turn ends: White banks a Raise Wall.", 1.0),
                new("d4d1", "Black's rook checks along the first rank.", 0.8),
                new("spell:raise-wall@e1", "White raises a wall right next to its king. Casting doesn't end the turn...", 1.2),
                new("b1c3", "...so White still moves.", 0.6),
                new("e6f6", "The wall cuts the rook's line until a piece breaks it.", 1.4) }),
        new("pyromancer", "abilities", "Pyromancer", "Spell generator: at the end of every 4th turn of its owner, banks an Ignite. Ignite sets any empty square on fire; a piece that enters burns to death after 3 of its turns. Casting a spell doesn't end the turn; you bank one spell at most.",
            "5k/6/3r2/6/6/1N3K w - - 0 1", s => s.GrantAbility(At(s, "b1"), PeriodicSpellGenerator.Pyromancer, 2),
            new DemoStep[] { new("f1e1", "The knight counts White's turns: 3 of 4.", 0.6), new("f6e6", "", 0.3),
                new("e1f1", "The 4th turn ends: White banks an Ignite.", 1.0), new("e6f6", "", 0.3),
                new("spell:ignite@d3", "White sets fire to d3, anywhere it likes. Casting doesn't end the turn...", 1.2),
                new("b1c3", "...so White still moves.", 0.6),
                new("d4d1", "The rook slides through the fire to give check and catches alight.", 1.0),
                new("f1e2", "It will burn to death after 3 of its turns.", 1.4) }),

        new("cryomancer", "abilities", "Cryomancer", "Spell generator: at the end of every 4th turn of its owner, banks a Freeze. Freeze ices any empty square; a piece that enters can't move or capture for 3 of its turns. Casting a spell doesn't end the turn; you bank one spell at most.",
            "5k/6/3r2/6/6/1N3K w - - 0 1", s => s.GrantAbility(At(s, "b1"), PeriodicSpellGenerator.Cryomancer, 2),
            new DemoStep[] { new("f1e1", "The knight counts White's turns: 3 of 4.", 0.6), new("f6e6", "", 0.3),
                new("e1f1", "The 4th turn ends: White banks a Freeze.", 1.0), new("e6f6", "", 0.3),
                new("spell:freeze@d3", "White freezes d3, anywhere it likes. Casting doesn't end the turn...", 1.2),
                new("b1c3", "...so White still moves.", 0.6),
                new("d4d1", "The rook slides across the ice to give check and freezes.", 1.0),
                new("f1e2", "Frozen, the rook can't move or capture for 3 of its turns.", 1.4) }),

        // ------------------------------------------------------------------ diseases (contagious statuses)
        new("plague", "abilities", "Plague (disease)", "Every 2 of its turns, spreads to one random piece next to it, friend or foe. Kills its carrier after 4 turns.",
            "k5/6/1pn3/1Q4/PP4/5K w - - 0 1", Grant(("b3", DiseaseAbility.Plague)),
            new DemoStep[] { new("f1e1", "The queen has caught the plague.", 0.5), new("a6a5", "", 0.3),
                new("e1f1", "Two turns in: it spreads to a random neighbour.", 1.0), new("a5a6", "", 0.3),
                new("f1e1", "", 0.4), new("a6a5", "", 0.3),
                new("e1f1", "Four turns: it spreads once more, then the queen dies.", 1.6) }),

        new("rot", "abilities", "Rot (disease)", "Drops its carrier a rank every 2 turns (a pawn dies). Every 3 turns, spreads to every piece next to it.",
            "k5/6/2p3/2Q3/1N4/5K w - - 0 1", Grant(("c3", DiseaseAbility.Rot)),
            new DemoStep[] { new("f1e1", "The queen is rotting.", 0.4), new("a6b6", "", 0.3),
                new("e1f1", "Two turns: queen becomes a rook.", 1.0), new("b6a6", "", 0.3),
                new("f1e1", "Three turns: the rot spreads to all its neighbours.", 1.0), new("a6b6", "", 0.3),
                new("e1f1", "Four turns: rook becomes a bishop.", 1.4) }),

        new("miasma", "abilities", "Miasma (disease)", "Paralyzes its carrier. Every 2 turns, spreads to every piece within 2 squares. Wears off after 3 turns.",
            "5k/6/3p2/2R3/1P4/5K w - - 0 1", Grant(("c3", DiseaseAbility.Miasma)),
            new DemoStep[] { new("show:c3", "The rook breathed the miasma: it can't move.", 0.6), new("f1e1", "", 0.4), new("f6e6", "", 0.3),
                new("e1f1", "Two turns: it spreads to everyone within 2 squares.", 1.0), new("e6f6", "", 0.3),
                new("f1e1", "Three turns: the rook recovers...", 0.6),
                new("show:c3", "...and can move again. The others are still sick.", 0.8) }),

        // ------------------------------------------------------------------ relics
        new("time-bank", "relics", "Hourglass Cache", "Relic: gain 3 seconds on your clock after each of your moves.",
            "5k/6/6/6/6/R4K w - - 0 1", s => s.AddGlobal(TimeBankRelic.White),
            new DemoStep[] { new("a1a3", "+3 s for White."), new("f6e6"), new("a3c3", "+3 s again.", 1.2) }, ShowClocks: true),

        new("royal-promotion", "relics", "Crown of Ascension", "Relic: any friendly piece that reaches the last rank becomes a Queen.",
            "k5/6/1N4/6/6/5K w - - 0 1", s => s.AddGlobal(RoyalPromotionRelic.White),
            new DemoStep[] { new("b4c6", "The knight reaches the last rank and is crowned a Queen.", 1.4) }),

        // ------------------------------------------------------------------ consumables
        new("extra-turn-potion", "consumables", "Haste Draught", "Consumable: take an extra turn without passing play to the opponent.",
            "5k/6/6/6/P5/R4K w - - 0 1", s => ExtraTurnPotion.Instance.Give(s, 1, 0),
            new DemoStep[] { new("use:extra-turn-potion", "White drinks the Haste Draught..."), new("a2a3", "...moves once..."), new("a1b1", "...and moves again.", 1.2) }),

        new("fortify-potion", "consumables", "Fortify Potion", "Consumable: every empty square in the chosen row becomes a wall.",
            "5k/2p3/6/6/6/R4K w - - 0 1", s => FortifyPotion.Instance.Give(s, 1, 0),
            new DemoStep[] { new("use:fortify-potion@a3", "White fortifies row 3: every empty square becomes a wall.", 1.4) }),

        new("pawn-in-a-bottle", "consumables", "Pawn in a Bottle", "Consumable: place a pawn anywhere but the enemy's back rank. It can't move the turn it arrives.",
            "5k/6/6/6/6/R4K w - - 0 1", s => PawnInABottle.Instance.Give(s, 1, 0),
            new DemoStep[]
            {
                new("use:pawn-in-a-bottle@c4", "White uncorks a pawn on c4: it can't move this turn.", 1.4),
                new("a1a2", "White still moves, with another piece."),
                new("f6e6", "Black moves."),
                new("c4c5", "Next turn the pawn is free to move.", 1.2),
            }),

        // ------------------------------------------------------------------ tiles
        new("wall", "tiles", "Wall", "Sliding pieces stop at a wall. A piece that lands on it breaks it.",
            "5k/6/6/6/6/R4K w - - 0 1", s => s.SetTile(Sq(s, "a4"), WallTile.Instance),
            new DemoStep[] { new("show:a1", "The rook can't slide past the wall..."), new("a1a4", "...but it can land on it and smash it.", 1.2) }),

        new("guardian", "tiles", "Guardian", "The first capture of the piece standing here is cancelled and the guardian is used up.",
            "5k/n5/6/6/6/R4K w - - 0 1", s => s.SetTile(Sq(s, "a5"), GuardianTile.Instance),
            new DemoStep[] { new("a1a5", "The guardian blocks the capture; the rook stays put."), new("f6e6"), new("a1a5", "Now the guardian is gone.", 1.2) }),

        new("fog", "tiles", "Fog", "A piece standing in fog can't be captured by a move.",
            "5k/6/6/p5/6/R2n1K w - - 0 1", s => s.SetTile(Sq(s, "d1"), FogTile.Instance),
            new DemoStep[] { new("show:a1", "The pawn on a3 is a target; the knight in the fog isn't.", 1.0), new("a1a3", "", 1.0) }),

        new("slippery", "tiles", "Slippery (beer)", "A piece that moves onto it slides one more square the same way. Knights just land.",
            "5k/6/6/6/6/R4K w - - 0 1", s => s.SetTile(Sq(s, "a3"), SlipperyTile.Instance),
            new DemoStep[] { new("a1a3", "The rook stops on the beer and skids one square further.", 1.2) }),

        new("coin", "tiles", "Coin", "A king that starts its turn on the coin wins the game outright. Guard it, and a king that steps on is taken.",
            "4k1/p5/6/6/6/2K2P/6 w - - 0 1", s => s.SetTile(Sq(s, "d4"), CoinTile.Instance),
            new DemoStep[]
            {
                new("c2c3", "A passerby's coin lies on the centre rank. A king that starts its turn on it wins.", 1.4),
                new("e7e6", "Black's king races for it too..."),
                new("c3d4", "White's king gets there first. Can Black take it before White's next turn?", 1.4),
                new("e6f6", "Nothing can reach it: White's turn starts on the coin, and White wins.", 1.8),
            }),

        // ------------------------------------------------------------------ board effects
        new("random-tiles", "board-effects", "Random Tiles (beer spill)", "Every turn, spills beer on random empty squares, which stay slippery for a while.",
            "5k/6/6/6/6/R4K w - - 0 1",
            s => s.AddGlobal(new BoardEffectDef(new TurnIntervalCondition(1),
                new RandomTilesEffect(3, new[] { new TileChoice(SlipperyTile.Instance, Duration: 6) }))),
            new DemoStep[] { new("a1b1", "Beer spills on 3 random squares."), new("f6e6", "And again."), new("b1c1", "", 1.2) }),

        new("wind-gust", "board-effects", "Wind Gust", "In each file, the side's furthest-forward piece is blown one square toward rank 1. Pieces that collide both freeze.",
            "5k/pp1p2/2pP2/6/6/K5 w - - 0 1",
            s => s.AddGlobal(new BoardEffectDef(new TurnIntervalCondition(2), new WindGustEffect(Side.Black, 2))),
            new DemoStep[] { new("a1b1"), new("f6e6", "The wind blows the black pieces down; d5 is blocked and both freeze.", 1.4) }),

        new("checkerboard-wipe", "board-effects", "Checkerboard Wipe", "Freezes every piece, on both sides, standing on one colour of square.",
            "5k/1p1p2/2p1p1/1P1P2/2P3/K5 w - - 0 1",
            s => s.AddGlobal(new BoardEffectDef(new TurnIntervalCondition(2), new CheckerboardWipeEffect(SquareColor.Black, 2))),
            new DemoStep[] { new("a1b1"), new("f6e6", "Every piece on a dark square freezes.", 1.4) }),

        new("walls-placement", "board-effects", "Walls Placement", "Raises walls on random empty squares.",
            "5k/6/6/6/6/R4K w - - 0 1",
            s => s.AddGlobal(new BoardEffectDef(new TurnIntervalCondition(1), new WallsPlacementEffect(3))),
            new DemoStep[] { new("a1b1", "Three walls rise."), new("f6e6", "Three more.", 1.2) }),

        // The forge's red-hot anvil, before every turn of White's here (every 3rd turn in the forge).
        new("forge-hammer", "board-effects", "Red-Hot Anvil (forge hammer)",
            "Before your turn the square under one of your pieces (never the king) glows red hot. When your turn ends, the smith's hammer smashes whatever stands on it.",
            "5k/6/6/6/2R3/K5 w - - 0 1",
            s => s.AddGlobal(new BoardEffectDef(new TurnIntervalCondition(1), new ForgeHammerEffect(interval: 1))),
            new DemoStep[]
            {
                new("a1b1"),
                new("f6e6", "The smith heats the square under your rook red hot.", 1.4),
                new("c2c5", "Move off it: the hammer smashes an empty square.", 1.2),
                new("e6f6", "Again: the rook's new square glows.", 1.4),
                new("b1a1", "Leave it there, and the hammer crushes the rook.", 1.4),
                new("f6e6", "Only the king is left, and the king is never marked.", 1.4),
            }),
    };

    public static DemoScenario? Find(string id) => All.FirstOrDefault(d => d.Id == id);

    public static IEnumerable<string> Ids => All.Select(d => d.Id);
}
