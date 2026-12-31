using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content;
using RogueChess.Engine.Encounters;

namespace RogueChess.Runs;

/// <summary>An army draft stop's parameters: how many sets are offered, each set's piece budget (the king is free),
/// and the fewest pawns a set holds.</summary>
public sealed record ArmyDraftParameters(int Offers, int PieceValue, int MinimumPawns);

/// <summary>The <c>draft.pick</c> command: the index of the chosen set.</summary>
public sealed record DraftPick(int Index);

/// <summary>An army draft's saved state: the sets on offer, as piece ids (king first, then by value, then id).</summary>
public sealed record ArmyDraftState(IReadOnlyList<IReadOnlyList<string>> Offers);

/// <summary>
/// The first stop of a run whose class drafts its army: a few generated sets on offer, picking one becomes the run's
/// army (arranged in the case by <see cref="RunInventory.Arranged"/>) and completes the stop. There's no leaving
/// without picking. The sets are generated with the stop and saved, so reloading shows the same ones.
/// </summary>
public sealed class ArmyDraftHandler : IEncounterHandler
{
    public const string Kind = "army-draft";
    public const string PickCommand = "draft.pick";
    /// <summary>Most pieces besides the king a set may hold: the case has 10 slots.</summary>
    public const int MaxPieces = RunInventory.Columns * RunInventory.Rows - 1;
    private const int MaxAttempts = 200;

    private readonly Catalog _catalog = ContentLibrary.CreateCatalog();
    public string Version => "army-draft-v1";

    public EncounterDefinition Resolve(EncounterDefinition definition)
    {
        var p = RunJson.Decode<ArmyDraftParameters>(definition.Parameters);
        if (p.Offers < 1 || p.Offers > 5 || p.PieceValue < 1 || p.PieceValue > 40 || p.MinimumPawns < 0 || p.MinimumPawns > MaxPieces)
            throw new FormatException("An army draft needs 1-5 offers, a piece value of 1-40 and 0-9 minimum pawns.");
        return definition;
    }

    public StatePayload Generate(EncounterDefinition definition, ulong seed)
    {
        var p = RunJson.Decode<ArmyDraftParameters>(definition.Parameters);
        var spec = new ArmySpec { PieceValue = p.PieceValue, MinimumPawns = p.MinimumPawns, AbilityValue = 0, HasKing = true };
        var offers = new List<IReadOnlyList<string>>();
        for (int i = 0; i < p.Offers; i++)
        {
            for (int attempt = 0; ; attempt++)
            {
                if (attempt >= MaxAttempts) throw new InvalidOperationException($"Could not draw {p.Offers} different armies from these rules.");
                var set = EncounterGenerator.GenerateArmy(spec, _catalog, RunRandom.Derive(seed, $"army-draft/{i}/{attempt}"))
                    .Select(a => a.Def).OrderByDescending(d => d.IsRoyal).ThenByDescending(d => d.Value)
                    .ThenBy(d => d.Id, StringComparer.Ordinal).Select(d => d.Id).ToList();
                if (set.Count(id => id != "king") > MaxPieces) continue;
                if (offers.Any(o => o.SequenceEqual(set))) continue;
                offers.Add(set);
                break;
            }
        }
        return StatePayload.From(Kind, new ArmyDraftState(offers));
    }

    public void Enter(EncounterContext context) { }

    public void Execute(EncounterContext context, RunCommand command)
    {
        if (command.Type != PickCommand) throw new CommandRejectedException("Choose one of the armies on offer.");
        var offers = context.Encounter.Data.As<ArmyDraftState>(Kind).Offers;
        int index = RunJson.Decode<DraftPick>(command.Parameters).Index;
        if (index < 0 || index >= offers.Count) throw new CommandRejectedException("There's no such army on offer.");
        context.State.Inventory = RunInventory.Read(context.State.Inventory).Arranged(offers[index]).ToPayload();
        context.Complete(EncounterContext.Left);
    }
}
