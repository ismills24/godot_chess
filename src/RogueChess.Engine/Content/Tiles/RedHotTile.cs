namespace RogueChess.Engine.Content.Tiles;

/// <summary>
/// Red hot: the square the forge's smith will smash with his hammer once the player's turn ends
/// (<see cref="BoardEffects.ForgeHammerEffect"/>). Only a marker: it doesn't react to pieces, block moves or
/// protect anyone. The hammer effect lays it, and clears it again with the blow.
/// </summary>
public sealed class RedHotTile : TileDef
{
    public static readonly RedHotTile Instance = new();

    private RedHotTile() : base("red-hot", "Red hot") { }
}
