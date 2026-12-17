namespace RogueChess.Runs;

/// <summary>
/// A shop stop on a Blitz ladder. For now it sells nothing: the only command is <c>shop.leave</c>, which
/// completes it with <see cref="EncounterContext.Left"/> (not a loss). Buying, stock and the inventory come later.
/// </summary>
public sealed class ShopHandler : IEncounterHandler
{
    public const string LeaveCommand = "shop.leave";
    public string Version => "shop-v0";
    public EncounterDefinition Resolve(EncounterDefinition definition) => definition;
    public StatePayload Generate(EncounterDefinition definition, ulong seed) => StatePayload.From("shop", new ShopState());
    public void Enter(EncounterContext context) { }
    public void Execute(EncounterContext context, RunCommand command)
    {
        if (command.Type != LeaveCommand) throw new CommandRejectedException("The shop is closed for now: you can only leave.");
        context.Complete(EncounterContext.Left);
    }
    private sealed record ShopState;
}
