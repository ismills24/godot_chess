using System.Collections.Generic;
using System.Linq;
using Godot;
using GodotChess.Run;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Engine.Rules;
using RogueChess.Runs;
using FileAccess = Godot.FileAccess;

namespace GodotChess.Experiments;

/// <summary>
/// Demo helper (experiments/blitz/capture_blitz.gd): a Blitz run with the first stops already played, so the
/// ladder map shows cleared stops and gold. The regular enemies are weakened and a stronger AI plays your side,
/// so the wins come quickly; the map is otherwise the real one.
/// </summary>
public partial class BlitzDemo : Node
{
    public void OpenAdvanced(RunHost host, int stops)
    {
        var places = RunJson.Read<RunDefinition>(FileAccess.GetFileAsString("res://run/prototype.json"));
        var config = RunJson.Read<BlitzConfig>(FileAccess.GetFileAsString("res://run/blitz.json"));
        config = config with { Ranks = config.Ranks.Select(r => r with { PieceValue = 1, AbilityValue = 0, AiDepth = 1 }).ToList() };
        var session = RunSession.Start(4, BlitzRun.Build(4, "novice", config, places));
        var catalog = ContentLibrary.CreateCatalog();
        var player = AgentProfile.Casual with { MaxDepth = 3, NodeBudget = 60000, TimeBudgetMs = 0, Seed = 1 };
        for (int i = 0; i < stops; i++)
        {
            var stop = session.State.NextStop!;
            session.Execute(RunCommand.Create("world.move", new WorldMove(stop.Definition.X, 0)));
            string id = stop.Definition.Id;
            if (stop.Definition.Kind == "shop") { session.Execute(RunCommand.Create(ShopHandler.LeaveCommand, new { }, id)); continue; }
            for (int turn = 0; turn < 200 && session.State.ActiveEncounterId == id; turn++)
            {
                var encounter = session.State.Encounters.Single(e => e.Definition.Id == id);
                var board = GameState.Restore(encounter.Data.As<BattleState>("battle").Position, catalog);
                var move = new AgentFactory().Create(player).Decide(board, default).Move!.Value;
                var result = session.Execute(RunCommand.Create("battle.move",
                    new BattleMove(move.From, move.To, move.Promotion, move.Is(MoveFlags.Free), move.IsSpell), id));
                if (!result.Accepted) { GD.PrintErr(result.Reason); break; }
            }
        }
        host.Open(session);
    }
}
