using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using Godot;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Core;
using Side = RogueChess.Engine.Core.Side;

namespace GodotChess.Sandbox.Visuals;

/// <summary>Presentation data only: changing a recipe never changes the piece's rules.</summary>
public sealed record PieceVisualRecipe
{
    public string? Scene { get; init; }
    public string Base { get; init; } = "pawn";
    public string Body { get; init; } = "pawn";
    public string Head { get; init; } = "pawn";
    public float Scale { get; init; } = 1;
    public float YawDegrees { get; init; }
}

/// <summary>A resolved piece's look; <paramref name="Fat"/> is the fat build a Bouncer wears,
/// <paramref name="Armored"/> the metal finish an Armored piece wears until its armour breaks.</summary>
public sealed record ResolvedPieceVisual(PieceVisualRecipe? Recipe, bool Dark, string Symbol, bool Fat = false, bool Armored = false);

public sealed class PieceVisualResolver
{
    private readonly Dictionary<string, PieceVisualRecipe> _recipes;

    public PieceVisualResolver(string path = "res://assets/pieces/visual_catalog.json")
    {
        try
        {
            _recipes = JsonSerializer.Deserialize<Dictionary<string, PieceVisualRecipe>>(
                FileAccess.GetFileAsString(path), new JsonSerializerOptions { PropertyNameCaseInsensitive = true }) ?? new();
        }
        catch (JsonException e)
        {
            GD.PushWarning($"Visual catalog unavailable; using tokens: {e.Message}");
            _recipes = new();
        }
    }

    public ResolvedPieceVisual Resolve(Piece piece) => new(
        _recipes.GetValueOrDefault(piece.Def.Id), piece.Side == Side.Black,
        char.ToUpperInvariant(piece.Def.Symbol).ToString(), piece.HasAbility(BouncerAbility.Instance),
        piece.Abilities.Any(a => a.Def.Id == ArmoredId));

    /// <summary>The Armored ability's id; matched by id so the look needs nothing else from it.</summary>
    public const string ArmoredId = "armored";
}
