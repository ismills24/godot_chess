using System;
using System.Collections.Generic;
using System.Linq;
using RogueChess.Engine.Content.Tiles;
using RogueChess.Engine.Core;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;

namespace RogueChess.Engine.Content.BoardEffects;

/// <summary>
/// The forge's red-hot anvil: the smith heats a square under one of <see cref="Side"/>'s pieces and, once that
/// side has moved, smashes it with his hammer.
///
/// <list type="bullet">
/// <item><b>Mark</b>: at the end of the turn before <see cref="Side"/>'s <see cref="StartTurn"/>-th turn, and
/// before every <see cref="Interval"/>-th of its turns after that, one of its pieces is drawn with the game's
/// seeded generator (<see cref="TriggerContext.Random"/>, one draw) and its square turns
/// <see cref="RedHotTile"/> (cause <see cref="MarkCause"/>). Never a royal piece, and only a piece on plain floor,
/// so the mark never wipes another tile out. Pieces with a legal move in the coming turn come first: one that
/// can't move (a blocked pawn) is drawn only when none can. No such piece at all: no mark that cycle.</item>
/// <item><b>Dodge</b>: the side then plays its turn and can move the piece off the square.</item>
/// <item><b>Smash</b>: at the end of <see cref="Side"/>'s turn, every red-hot square is struck (cause
/// <see cref="Cause"/>): whatever piece stands on it then is destroyed, whoever owns it and whatever it is
/// (a piece that moved onto it, a king that walked onto it), and the square turns back into floor. The destroy
/// is an ordinary death, so Armored and other prevent-layer content can cancel it.</item>
/// </list>
///
/// Turns are counted from the ply: a side's turns all share a ply parity, so the side's coming turn is
/// <c>(ply + 1) / 2 + 1</c>, whichever side moved first. The effect reads the board each turn end, so its
/// condition should fire every turn (<c>TurnInterval</c> with interval 1); it does nothing on the other turns.
/// The mark and the smash show as <see cref="FactKinds.TileChanged"/> facts with their causes, and the smash's
/// death as a <see cref="FactKinds.Died"/> fact with <see cref="Cause"/>.
/// </summary>
public sealed class ForgeHammerEffect : BoardEffect
{
    /// <summary>The hammer blow: the death of the piece on the square, and the square cooling back to floor.</summary>
    public const string Cause = "forge-hammer";

    /// <summary>The square turning red hot.</summary>
    public const string MarkCause = "forge-hammer-mark";

    public const int DefaultInterval = 3;
    public const int DefaultStartTurn = 2;

    public ForgeHammerEffect(int interval = DefaultInterval, int startTurn = DefaultStartTurn, Side side = Side.White)
    {
        if (interval < 1) throw new ArgumentOutOfRangeException(nameof(interval), "the hammer needs an interval of at least 1");
        if (startTurn < 1) throw new ArgumentOutOfRangeException(nameof(startTurn), "the hammer's first turn is at least 1");
        Interval = interval;
        StartTurn = startTurn;
        Side = side;
    }

    /// <summary>A mark before every this many of <see cref="Side"/>'s turns.</summary>
    public int Interval { get; }

    /// <summary>The first of <see cref="Side"/>'s turns (counted from 1) to start with a red-hot square.</summary>
    public int StartTurn { get; }

    /// <summary>Whose pieces are marked, and whose turn ends with the smash (the player's).</summary>
    public Side Side { get; }

    public override string Key => $"ForgeHammer(every {Interval} from turn {StartTurn}, {Side})";

    public override string Describe()
        => $"From {Side}'s turn {StartTurn}, {(Interval == 1 ? "every turn" : $"every {Interval} turns")}, a square under one of its "
         + "pieces (never the king) turns red hot; after that turn the smith's hammer smashes whatever stands on it.";

    /// <summary>Whether <see cref="Side"/>'s turn number <paramref name="turn"/> (from 1) starts with a mark.</summary>
    public bool MarksBefore(int turn) => turn >= StartTurn && (turn - StartTurn) % Interval == 0;

    public override void Apply(TriggerContext ctx, int timesFired)
    {
        var board = ctx.Board;
        // At a turn end the side to move is still the side whose turn is ending.
        if (board.SideToMove == Side)
        {
            Smash(ctx);
            return;
        }

        int coming = (board.Ply + 1) / 2 + 1;
        if (!MarksBefore(coming)) return;
        for (int sq = 0; sq < board.Area; sq++)
            if (board.TileAt(sq).Def == RedHotTile.Instance) return;

        var candidates = board.PiecesOnBoard(Side)
            .Where(p => !p.Def.IsRoyal && board.TileAt(p.Square).Def.IsDefault)
            .Select(p => p.Square)
            .OrderBy(sq => sq)
            .ToList();
        if (candidates.Count == 0) return;
        // Prefer a piece that can actually step off the square: a blocked pawn is only picked when none can.
        var movable = Movable(board);
        var dodgeable = candidates.Where(movable.Contains).ToList();
        if (dodgeable.Count > 0) candidates = dodgeable;
        int target = candidates[ctx.Random(candidates.Count)];
        ctx.Propose(Proposal.ChangeTile(target, RedHotTile.Instance, MarkCause));
    }

    /// <summary>
    /// The squares of <see cref="Side"/>'s pieces that have at least one legal move in its coming turn. Worked out
    /// on a copy of the board with <see cref="Side"/> to move, so the real game (its undo log, hash and random
    /// stream) is untouched.
    /// </summary>
    private HashSet<int> Movable(IBoardView board)
    {
        var squares = new HashSet<int>();
        if (board is not GameState state) return squares;
        var copy = state.Clone();
        copy.SetSideToMove(Side);
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(copy, moves);
        foreach (var m in moves)
            if (!m.IsFreeAction && m.From >= 0) squares.Add(m.From);
        return squares;
    }

    private static void Smash(TriggerContext ctx)
    {
        var board = ctx.Board;
        for (int sq = 0; sq < board.Area; sq++)
        {
            if (board.TileAt(sq).Def != RedHotTile.Instance) continue;
            if (board.PieceAt(sq) is { } victim) ctx.Propose(Proposal.Destroy(victim, Cause));
            ctx.Propose(Proposal.ChangeTile(sq, TileDef.Standard, Cause));
        }
    }

    /// <summary>The red-hot squares marked in a turn (for animation): read the turn's facts right after it.</summary>
    public static IReadOnlyList<int> Marked(IEnumerable<Fact> facts)
        => facts.Where(f => f.Kind == FactKinds.TileChanged && f.Cause == MarkCause).Select(f => f.From).ToList();

    /// <summary>The squares the hammer struck in a turn (for animation), whether or not anything stood there.</summary>
    public static IReadOnlyList<int> Struck(IEnumerable<Fact> facts)
        => facts.Where(f => f.Kind == FactKinds.TileChanged && f.Cause == Cause).Select(f => f.From).ToList();
}
