using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.Abilities;

/// <summary>Which pieces a disease can jump to.</summary>
public enum DiseaseTargets
{
    /// <summary>Friend or foe.</summary>
    Any,
    /// <summary>Only pieces of the carrier's own side.</summary>
    Allies,
    /// <summary>Only the other side's pieces.</summary>
    Enemies,
}

/// <summary>
/// How a disease spreads. Every <see cref="Interval"/> of the carrier's own turns (at the turn's end), it passes
/// to pieces within <see cref="Range"/> squares (king-move distance, so 1 = the 8 adjacent squares).
///
/// <list type="bullet">
/// <item><see cref="Count"/> 0 infects every eligible piece in range; N infects N of them picked at random.</item>
/// <item><see cref="ChancePercent"/> is rolled for each picked piece (100 = always).</item>
/// <item>Pieces that already carry this disease aren't picked; <see cref="SparesKings"/> keeps kings out.</item>
/// </list>
///
/// The draws use the game's seeded generator (<see cref="TriggerContext.Random"/>): first the shuffle (only when
/// <see cref="Count"/> is less than the number of candidates), then one chance roll per picked piece (only below 100%).
/// </summary>
public sealed record DiseaseSpread(
    int Interval, int Range = 1, int Count = 1, int ChancePercent = 100,
    DiseaseTargets Targets = DiseaseTargets.Any, bool SparesKings = false)
{
    /// <summary>Never spreads.</summary>
    public static readonly DiseaseSpread None = new(0, 0, 0);

    /// <summary>One random adjacent piece every <paramref name="turns"/> turns.</summary>
    public static DiseaseSpread RandomAdjacent(int turns, int count = 1) => new(turns, 1, count);

    /// <summary>Every adjacent piece every <paramref name="turns"/> turns.</summary>
    public static DiseaseSpread AllAdjacent(int turns) => new(turns, 1, 0);

    /// <summary>Every piece within <paramref name="range"/> squares every <paramref name="turns"/> turns.</summary>
    public static DiseaseSpread AllWithin(int range, int turns) => new(turns, range, 0);

    public bool Spreads => Interval > 0 && Range > 0 && ChancePercent > 0;

    internal void Validate()
    {
        if (Interval < 0) throw new ArgumentException("a disease's spread interval can't be negative");
        if (Range < 0) throw new ArgumentException("a disease's spread range can't be negative");
        if (Count < 0) throw new ArgumentException("a disease's spread count can't be negative");
        if (ChancePercent is < 0 or > 100) throw new ArgumentException("a disease's spread chance must be 0..100");
    }

    public string Describe()
    {
        if (!Spreads) return "Doesn't spread.";
        string who = Targets switch { DiseaseTargets.Allies => " allied", DiseaseTargets.Enemies => " enemy", _ => "" };
        string pieces = Count switch
        {
            0 => $"every{who} piece",
            1 => $"one random{who} piece",
            _ => $"{Count} random{who} pieces",
        };
        string where = Range == 1 ? "next to it" : $"within {Range} squares";
        string when = Interval == 1 ? "every turn" : $"every {Interval} turns";
        string chance = ChancePercent < 100 ? $" ({ChancePercent}% chance each)" : "";
        return $"Spreads to {pieces} {where} {when}{chance}.";
    }
}

/// <summary>
/// What a disease does to its carrier. Effects are stateless, and read the carrier's infection age: how many of
/// its owner's turns have ended since it caught the disease (1 at the end of its first turn sick), and the
/// infection's variables (<paramref name="infection"/>, e.g. <see cref="DiseaseAbility.DowngradeEveryVar"/>).
/// Add new ones by subclassing; <see cref="DiseaseAbility"/> calls <see cref="OnTick"/> after the age goes up.
/// </summary>
public abstract class DiseaseEffect
{
    /// <summary>The carrier has just reached <paramref name="age"/>; propose what happens (as the disease).</summary>
    public abstract void OnTick(TriggerContext ctx, Piece carrier, int age, AbilityInstance infection);

    /// <summary>True while the effect stops the carrier moving at all.</summary>
    public virtual bool Immobilizes(int age) => false;

    public abstract string Describe();

    /// <summary>Dies once it has been sick for <paramref name="turns"/> turns.</summary>
    public static DiseaseEffect Kill(int turns) => new KillEffect(turns);

    /// <summary>
    /// Drops one rank (Queen → Rook → Bishop → Knight → Pawn) after <paramref name="turns"/> turns, and again every
    /// <paramref name="turns"/> turns if <paramref name="repeat"/>. A pawn that would drop dies. Kings are unaffected.
    /// An infection whose <see cref="DiseaseAbility.DowngradeEveryVar"/> is set uses that many turns instead.
    /// </summary>
    public static DiseaseEffect Downgrade(int turns, bool repeat = true) => new DowngradeEffect(turns, repeat);

    /// <summary>Can't move or capture once it has been sick for <paramref name="turns"/> turns (0 = straight away).</summary>
    public static DiseaseEffect Paralyze(int turns) => new ParalyzeEffect(turns);

    private sealed class KillEffect : DiseaseEffect
    {
        private readonly int _turns;
        public KillEffect(int turns) => _turns = turns >= 1 ? turns : throw new ArgumentException("Kill needs at least 1 turn");

        public override void OnTick(TriggerContext ctx, Piece carrier, int age, AbilityInstance infection)
        {
            if (age == _turns) ctx.Propose(Proposal.Destroy(carrier, Causes.Disease));
        }

        public override string Describe() => _turns == 1 ? "Dies after 1 turn." : $"Dies after {_turns} turns.";
    }

    private sealed class DowngradeEffect : DiseaseEffect
    {
        private readonly int _turns;
        private readonly bool _repeat;

        public DowngradeEffect(int turns, bool repeat)
        {
            _turns = turns >= 1 ? turns : throw new ArgumentException("Downgrade needs at least 1 turn");
            _repeat = repeat;
        }

        public override void OnTick(TriggerContext ctx, Piece carrier, int age, AbilityInstance infection)
        {
            int every = infection.Var(DiseaseAbility.DowngradeEveryVar);
            int turns = every > 0 ? every : _turns;
            if (_repeat ? age % turns != 0 : age != turns) return;
            if (carrier.Def == StandardPieces.King) return;
            var lower = DiseaseAbility.Downgraded(carrier.Def);
            ctx.Propose(lower == null
                ? Proposal.Destroy(carrier, Causes.Disease)
                : Proposal.ChangeDef(carrier, lower, Causes.DiseaseDowngrade));
        }

        public override string Describe()
            => (_repeat ? (_turns == 1 ? "Drops a rank every turn" : $"Drops a rank every {_turns} turns")
                        : $"Drops a rank after {_turns} turns") + "; a pawn dies instead.";
    }

    private sealed class ParalyzeEffect : DiseaseEffect
    {
        private readonly int _turns;
        public ParalyzeEffect(int turns) => _turns = turns >= 0 ? turns : throw new ArgumentException("Paralyze can't start before 0 turns");

        public override void OnTick(TriggerContext ctx, Piece carrier, int age, AbilityInstance infection) { }

        public override bool Immobilizes(int age) => age >= _turns;

        public override string Describe() => _turns == 0 ? "Can't move." : $"Can't move after {_turns} turns.";
    }
}

/// <summary>
/// A disease (status): a contagious ability with its own spread rule and effects. Each disease is its own def, so
/// a piece can carry several different ones, but only one of each.
///
/// Variable 0 is the infection age. Variable 1 (<see cref="DowngradeEveryVar"/>), when above 0, overrides how often
/// a <see cref="DiseaseEffect.Downgrade"/> effect drops this carrier a rank; it passes on with the spread, so a
/// slow Rot stays slow (<see cref="InfectedAbility"/> gives Rot every 4 turns). At the end of each of its owner's turns it goes up by one, then, with the new
/// age, in this order:
/// <list type="number">
/// <item>if <see cref="CureAfter"/> is reached, the piece recovers (the disease is removed) and nothing else happens;</item>
/// <item>if the age is a multiple of the spread interval, the disease passes to nearby pieces (<see cref="DiseaseSpread"/>);</item>
/// <item>every effect gets its tick (kill, downgrade...).</item>
/// </list>
/// A newly infected piece starts at age 0 and isn't ticked by the turn end that infected it.
/// Infections are ordinary <c>AddAbility</c> proposals with cause <see cref="Causes.DiseaseSpread"/>, sourced
/// from the carrier, so the trace says who infected whom.
/// </summary>
public sealed class DiseaseAbility : AbilityDef
{
    public const int AgeVar = 0;

    /// <summary>Turns between downgrades for this infection (0 = the effect's own rate).</summary>
    public const int DowngradeEveryVar = 1;

    public DiseaseAbility(string id, string name, DiseaseSpread spread, IReadOnlyList<DiseaseEffect> effects,
        int cureAfter = 0, int value = -3)
        : base(id, name, value, varCount: 2)
    {
        spread.Validate();
        if (cureAfter < 0) throw new ArgumentException("cureAfter can't be negative", nameof(cureAfter));
        Spread = spread;
        Effects = effects.ToArray();
        CureAfter = cureAfter;
    }

    public DiseaseSpread Spread { get; }
    public IReadOnlyList<DiseaseEffect> Effects { get; }

    /// <summary>Turns after which the piece recovers (0 = never).</summary>
    public int CureAfter { get; }

    // ------------------------------------------------------------------ built-in diseases

    /// <summary>Plague: spreads to one random adjacent piece every 2 turns; the carrier dies after 4.</summary>
    public static readonly DiseaseAbility Plague = new("plague", "Plague",
        DiseaseSpread.RandomAdjacent(2), new[] { DiseaseEffect.Kill(4) });

    /// <summary>Rot: spreads to every adjacent piece every 3 turns; the carrier drops a rank every 2 turns.</summary>
    public static readonly DiseaseAbility Rot = new("rot", "Rot",
        DiseaseSpread.AllAdjacent(3), new[] { DiseaseEffect.Downgrade(2) });

    /// <summary>Miasma: every 2 turns, spreads to every piece within 2 squares; paralyzes at once, cured after 3.</summary>
    public static readonly DiseaseAbility Miasma = new("miasma", "Miasma",
        DiseaseSpread.AllWithin(2, 2), new[] { DiseaseEffect.Paralyze(0) }, cureAfter: 3);

    public static IReadOnlyList<DiseaseAbility> BuiltIn { get; } = new[] { Plague, Rot, Miasma };

    // ------------------------------------------------------------------ rules

    public override int[] InitialVars() => InfectionVars();

    /// <summary>The variables of a fresh infection: age 0, dropping a rank every <paramref name="downgradeEvery"/> turns (0 = the disease's own rate).</summary>
    public static int[] InfectionVars(int downgradeEvery = 0)
        => downgradeEvery >= 0 ? new[] { 0, downgradeEvery } : throw new ArgumentException("downgradeEvery can't be negative", nameof(downgradeEvery));

    public string Describe()
    {
        var parts = new List<string> { Spread.Describe() };
        parts.AddRange(Effects.Select(e => e.Describe()));
        if (CureAfter > 0) parts.Add($"Recovers after {CureAfter} turns.");
        return string.Join(" ", parts);
    }

    public override bool Immobilizes(AbilityInstance self)
    {
        int age = self.Var(AgeVar);
        foreach (var e in Effects)
            if (e.Immobilizes(age)) return true;
        return false;
    }

    public override FactKinds Triggers => FactKinds.TurnEnded;

    public override void OnFact(TriggerContext ctx, in Fact fact)
    {
        var self = ctx.SelfPiece!;
        if (!self.IsOnBoard || fact.Side != self.Side || self.GetAbility(this) is not { } infection) return;
        int age = infection.Var(AgeVar) + 1;

        if (CureAfter > 0 && age >= CureAfter)
        {
            ctx.Propose(Proposal.RemoveAbility(self, this, Causes.DiseaseCured));
            return;
        }
        ctx.Propose(Proposal.AddVar(VarTarget.OfAbility(self, this), AgeVar, 1, "disease-tick"));
        if (Spread.Spreads && age % Spread.Interval == 0) SpreadFrom(ctx, self, infection.Var(DowngradeEveryVar));
        foreach (var e in Effects) e.OnTick(ctx, self, age, infection);
    }

    private void SpreadFrom(TriggerContext ctx, Piece self, int downgradeEvery)
    {
        var board = ctx.Board;
        int cx = board.FileOf(self.Square), cy = board.RankOf(self.Square);
        var candidates = new List<Piece>();
        for (int y = cy - Spread.Range; y <= cy + Spread.Range; y++)
            for (int x = cx - Spread.Range; x <= cx + Spread.Range; x++)
            {
                if (x == cx && y == cy || !board.InBounds(x, y)) continue;
                if (board.PieceAt(board.Sq(x, y)) is not { } p || p.HasAbility(this)) continue;
                if (Spread.Targets == DiseaseTargets.Allies && p.Side != self.Side) continue;
                if (Spread.Targets == DiseaseTargets.Enemies && p.Side == self.Side) continue;
                if (Spread.SparesKings && p.Def == StandardPieces.King) continue;
                candidates.Add(p);
            }
        candidates.Sort((a, b) => a.Square.CompareTo(b.Square));

        // The order of the ctx.Random calls is part of the game's determinism: the shuffle, then the chance rolls.
        int count = Spread.Count == 0 ? candidates.Count : Math.Min(Spread.Count, candidates.Count);
        if (count < candidates.Count)
            for (int i = 0; i < count; i++)
            {
                int j = i + ctx.Random(candidates.Count - i);
                (candidates[i], candidates[j]) = (candidates[j], candidates[i]);
            }
        for (int i = 0; i < count; i++)
        {
            if (Spread.ChancePercent < 100 && ctx.Random(100) >= Spread.ChancePercent) continue;
            ctx.Propose(Proposal.AddAbility(candidates[i], this, Causes.DiseaseSpread, InfectionVars(downgradeEvery)));
        }
    }

    /// <summary>One rank down: Queen → Rook → Bishop → Knight → Pawn → null (dies). Other pieces drop by value.</summary>
    public static PieceDef? Downgraded(PieceDef def)
    {
        if (def == StandardPieces.Queen) return StandardPieces.Rook;
        if (def == StandardPieces.Rook) return StandardPieces.Bishop;
        if (def == StandardPieces.Bishop) return StandardPieces.Knight;
        if (def == StandardPieces.Knight) return StandardPieces.Pawn;
        if (def == StandardPieces.Pawn) return null;
        // A custom piece: the strongest standard piece worth less than it, or a pawn.
        return new[] { StandardPieces.Queen, StandardPieces.Rook, StandardPieces.Bishop, StandardPieces.Knight }
            .FirstOrDefault(d => d.Value < def.Value) ?? StandardPieces.Pawn;
    }
}
