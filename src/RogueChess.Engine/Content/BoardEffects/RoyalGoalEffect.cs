using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;

namespace RogueChess.Engine.Content.BoardEffects;

/// <summary>
/// A race for the gate: <see cref="Side"/> wins by bringing its king onto one of <see cref="Squares"/>
/// (<see cref="GoalTile"/>s, put down when the effect fires, normally at <c>GameStart</c>), and the other side plays
/// without a king: its having no royal doesn't lose it the game (<see cref="SparesRoyalLoss"/>). It can still lose by
/// the goal, or by having no move. <see cref="Side"/> losing its own king still loses as usual.
/// Squares off the board are ignored.
/// </summary>
public sealed class RoyalGoalEffect : BoardEffect
{
    public RoyalGoalEffect(IReadOnlyList<(int X, int Y)> squares, Side side = Side.White)
    {
        if (squares.Count == 0) throw new ArgumentException("a royal goal needs at least one square", nameof(squares));
        Squares = squares.Distinct().ToArray();
        Side = side;
    }

    public RoyalGoalEffect(IEnumerable<string> squares, Side side = Side.White)
        : this(squares.Select(Parse).ToArray(), side) { }

    public IReadOnlyList<(int X, int Y)> Squares { get; }
    public Side Side { get; }

    public IReadOnlyList<string> SquareNames => Squares.Select(q => $"{(char)('a' + q.X)}{q.Y + 1}").ToArray();

    public override string Key => $"RoyalGoal({Side}, {string.Join(" ", SquareNames)})";
    public override string Describe() => $"{Side} wins by bringing its king to {string.Join(" or ", SquareNames)}; {Side.Opponent()} has no king.";

    public override bool SparesRoyalLoss(Side side) => side == Side.Opponent();

    public override void Apply(TriggerContext ctx, int timesFired)
    {
        foreach (var (x, y) in Squares)
            if (ctx.Board.InBounds(x, y)) ctx.Propose(Proposal.ChangeTile(ctx.Board.Sq(x, y), GoalTile.Instance, GoalTile.Cause));
    }

    private static (int X, int Y) Parse(string name)
    {
        if (name.Length < 2 || name[0] < 'a' || name[0] > 'z' || !int.TryParse(name.AsSpan(1), out int rank) || rank < 1)
            throw new FormatException($"'{name}' is not a square");
        return (name[0] - 'a', rank - 1);
    }
}
