using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Godot;
using GodotChess.Run;
using GodotChess.Sandbox;
using RogueChess.Engine.AI;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Core;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using RogueChess.Runs;
using Side = RogueChess.Engine.Core.Side;

namespace GodotChess.Inn;

/// <summary>Presentation adapter. RunSession owns game state; this node plays its derived move frames.</summary>
public partial class InnMatch : Node
{
    [Signal] public delegate void MovedEventHandler(int from, int to, bool byBartender);
    [Signal] public delegate void ThinkingEventHandler();
    [Signal] public delegate void FinishedEventHandler(string winner);
    [Signal] public delegate void RefreshedEventHandler();
    /// <summary>The next game of a multi-game battle (the town gate's second) has begun on a fresh board.</summary>
    [Signal] public delegate void GameStartedEventHandler(int stage);
    [Signal] public delegate void FailedEventHandler(string reason);
    /// <summary>Something (an ability, relic, item...) gave or took run-clock time: <paramref name="deltaMs"/>.</summary>
    [Signal] public delegate void TimerChangedEventHandler(long deltaMs, string cause);

    private readonly Catalog _catalog = ContentLibrary.CreateCatalog();
    private readonly Queue<BattleStep> _frames = new();
    private RunSession _session = null!;
    private RunHost? _host;
    private string _encounterId = "";
    private GameState _state = null!;
    private Task<CommandResult>? _pending;
    private CancellationTokenSource? _cancel;
    private bool _readyForInput, _finished, _autoplay, _returnAfter;
    private double _sinceFrame;
    /// <summary>The gas clouds the last played frame released (<see cref="GasBursts"/>); presentation only.</summary>
    private Godot.Collections.Array<Godot.Collections.Dictionary> _gas = new();
    private long _decisionStart;
    // Presentation-only advice: a private snapshot and agent, never a RunSession command.
    private Task<AgentDecision>? _hintTask;
    private CancellationTokenSource? _hintCancel;
    private bool _hintRequested;
    private ulong _hintHash;
    private int _hintSquare = -1;
    private static readonly AgentProfile HintProfile = new()
    {
        Id = "inspect-hint", Name = "Inspect hint", MaxDepth = 3,
        NodeBudget = 40_000, TimeBudgetMs = 500, QuiescenceDepth = 4, TableBits = 16,
    };
    /// <summary>The run clock at the last commit (-1 = the run has no clock), and whether the scene has started
    /// play (it doesn't run during the intro).</summary>
    private long _timerMs = -1;
    private bool _clockStarted;
    private RunPhase _before;
    /// <summary>Something in the scene is holding the game up (a coin in the air): no input, the enemy's frames wait,
    /// and the run clock stops; your time starts again when it clears.</summary>
    public bool Busy
    {
        get => _busy;
        set
        {
            if (_busy && !value) _decisionStart = Stopwatch.GetTimestamp();
            _busy = value;
        }
    }
    private bool _busy;
    /// <summary>The encounter kind the standalone preview (F6, no run) plays. "bartender" plays <see cref="PreviewBattle"/>;
    /// any other kind plays that kind's first encounter in run/prototype.json, so a scene previews the real game.</summary>
    [Export] public string PreviewKind { get; set; } = "bartender";
    [Export] public string PreviewConfig { get; set; } = "res://run/prototype.json";
    public int Width => _state.Width;
    public int Height => _state.Height;
    public GameState DisplayState => _state;

    /// <summary>The standalone preview's game (F6 on a scene): the run's rogue battle on a 6x6 board.</summary>
    private static readonly BattleParameters PreviewBattle = new()
    {
        Width = 6, Height = 6,
        // Your army is the run's inventory (the default case), placed when the battle is entered.
        // The bartender: no queens or rooks, one Bouncer on a knight or bishop, no other abilities.
        Enemy = new()
        {
            PieceValue = 8, MinimumPawns = 3, Pieces = new[] { "pawn", "knight", "bishop" },
            StartingAbilities = new[] { "bouncer" }, StartingAbilityPieces = new[] { "knight", "bishop" },
        },
        BoardEffects = new() { System.Text.Json.JsonDocument.Parse(BeerSpill).RootElement.Clone() },
    };
    /// <summary>The bartender's beer spill (same as the inn encounter in run/prototype.json).</summary>
    private const string BeerSpill = """
        { "id": "beer-spill", "name": "Beer spill",
          "condition": { "type": "TurnInterval", "params": { "interval": 6, "startTurn": 2 } },
          "effect": { "type": "RandomTiles", "params": { "count": 3, "includeOccupied": true, "tile": "slippery", "duration": 8, "cause": "beer-spill" } } }
        """;

    /// <summary>The preview's battle, at the size `-- --board=WxH` asks for (up to 10x10, at least 5x3 to fit the case).</summary>
    private static BattleParameters PreviewBoard()
    {
        string? arg = OS.GetCmdlineUserArgs().FirstOrDefault(a => a.StartsWith("--board=", StringComparison.Ordinal));
        var size = arg?["--board=".Length..].Split('x');
        if (size is { Length: 2 } && int.TryParse(size[0], out int w) && int.TryParse(size[1], out int h))
            return PreviewBattle with { Width = Math.Clamp(w, RunInventory.Columns, BattleHandler.MaxBoardSide), Height = Math.Clamp(h, 3, BattleHandler.MaxBoardSide) };
        return PreviewBattle;
    }

    /// <summary>The preview's run seed: 1, or `-- --run-seed=N`.</summary>
    private static ulong PreviewSeed()
    {
        string? arg = OS.GetCmdlineUserArgs().FirstOrDefault(a => a.StartsWith("--run-seed=", StringComparison.Ordinal));
        return arg != null && ulong.TryParse(arg["--run-seed=".Length..], out ulong seed) ? seed : 1;
    }

    /// <summary>The preview's case: the default army, holding the relics and consumables `-- --relics=a,b --consumables=c`
    /// names (none by default), so the HUD cards can be seen without a run.</summary>
    private static StatePayload PreviewInventory()
    {
        string?[] Named(string key, int slots)
        {
            string? arg = OS.GetCmdlineUserArgs().FirstOrDefault(a => a.StartsWith(key, StringComparison.Ordinal));
            var ids = arg?[key.Length..].Split(',', StringSplitOptions.RemoveEmptyEntries) ?? Array.Empty<string>();
            return Enumerable.Range(0, slots).Select(i => i < ids.Length ? ids[i] : null).ToArray();
        }
        return (RunInventory.Default() with { Relics = Named("--relics=", RunInventory.RelicSlots),
            Consumables = Named("--consumables=", RunInventory.ConsumableSlots) }).ToPayload();
    }

    /// <summary>The parameters of the first encounter of <paramref name="kind"/> in run/prototype.json.</summary>
    private System.Text.Json.JsonElement PrototypeParameters(string kind)
    {
        var definition = RunJson.Read<RunDefinition>(FileAccess.GetFileAsString(PreviewConfig));
        return definition.Encounters.FirstOrDefault(e => e.Kind == kind)?.Parameters
            ?? throw new InvalidOperationException($"{PreviewConfig} has no '{kind}' encounter to preview.");
    }

    public void Begin(bool autoplay = false)
    {
        Cancel();
        _host = RunHost.Active;
        if (_host?.Session?.State.ActiveEncounterId is { } id)
        {
            _session = _host.Session;
            _encounterId = id;
        }
        else
        {
            // F6 remains a standalone preview, but follows the same command/replay path.
            _host = null;
            _encounterId = PreviewKind + "-preview";
            _session = RunSession.Start(PreviewSeed(), new RunDefinition
            {
                StartX = 0, Inventory = PreviewInventory(), Encounters = new()
                {
                    new() { Id = _encounterId, Kind = PreviewKind, X = 1, Y = 1,
                        Parameters = PreviewKind == "bartender" ? RunJson.Data(PreviewBoard()) : PrototypeParameters(PreviewKind) },
                },
            });
            _session.Execute(RunCommand.Create("world.move", new WorldMove(1, 1)));
        }
        // Saved positions name the encounter's board effects (e.g. the beer spill); register them before restoring.
        BattleHandler.RegisterBoardEffects(_catalog, RunJson.Decode<BattleParameters>(Encounter().Definition.Parameters));
        _autoplay = autoplay;
        _finished = false;
        _returnAfter = false;
        Synchronize();
        _readyForInput = !_finished;
        _decisionStart = Stopwatch.GetTimestamp();
        _clockStarted = false;
    }
    /// <summary>The scene calls this once you're at the board: from now on the run clock runs on your turns.</summary>
    public void StartClock()
    {
        if (!_clockStarted) _decisionStart = Stopwatch.GetTimestamp();
        _clockStarted = true;
    }
    /// <summary>Whether the run clock is running right now: play has started and it's your move.</summary>
    public bool ClockRunning() => _clockStarted && _timerMs >= 0 && _readyForInput && !_finished && !Busy && _pending == null
        && _frames.Count == 0 && _state.SideToMove == Side.White;
    /// <summary>The run clock's time left in ms, live (-1 = the run has no clock).</summary>
    public long TimeLeftMs() => _timerMs < 0 ? -1
        : Math.Max(0, _timerMs - (ClockRunning() ? (long)Stopwatch.GetElapsedTime(_decisionStart).TotalMilliseconds : 0));
    /// <summary>Your move, and nothing (like the bartender's drink, <see cref="Busy"/>) is holding the game up.</summary>
    public bool IsPlayerTurn() => _readyForInput && !_finished && !_autoplay && !Busy && _state.SideToMove == Side.White;
    /// <summary>A suggested legal move's source square, or -1 while advice is unavailable.</summary>
    public int HintSquare() => IsPlayerTurn() && _hintHash == _state.Hash ? _hintSquare : -1;

    private void UpdateHint()
    {
        if (!_clockStarted || !IsPlayerTurn()) return;
        if (!_hintRequested)
        {
            _hintRequested = true;
            _hintHash = _state.Hash;
            var snapshot = _state.Clone();
            _hintCancel = new CancellationTokenSource();
            var token = _hintCancel.Token;
            _hintTask = Task.Run(() => new AgentFactory().Create(HintProfile).Decide(snapshot, token), token);
        }
        if (_hintTask is not { IsCompleted: true } task) return;
        _hintTask = null;
        _hintCancel?.Dispose();
        _hintCancel = null;
        if (task.IsFaulted) { GD.PushWarning($"Inspect hint unavailable: {task.Exception?.GetBaseException().Message}"); return; }
        if (task.IsCanceled || _hintHash != _state.Hash) return;
        // Validate once on the main thread before exposing advice to presentation.
        if (task.Result.Move is { } move && Legal().Contains(move)) _hintSquare = move.From;
    }

    private void ClearHint()
    {
        _hintSquare = -1;
        _hintRequested = false;
        _hintCancel?.Cancel();
        if (_hintTask is { } task && _hintCancel is { } source)
            _ = task.ContinueWith(t => { _ = t.Exception; source.Dispose(); }, TaskScheduler.Default);
        else _hintCancel?.Dispose();
        _hintTask = null;
        _hintCancel = null;
    }
    /// <summary>Which game of a multi-game battle is on (0 = the first).</summary>
    public int Stage() => Encounter().Data.As<BattleState>("battle").Stage;
    /// <summary>The board finish the current game asks for (<see cref="BattleParameters.BoardStyle"/>), or "" for
    /// the scene's own.</summary>
    public string BoardStyle() => RunJson.Decode<BattleParameters>(Encounter().Definition.Parameters).Stage(Stage()).BoardStyle ?? "";
    /// <summary>In a run where any loss ends it (Blitz), conceding ends the whole run.</summary>
    public bool LossEndsRun() => RunHost.Active?.Session?.State.EndOnLoss == true;
    public bool CanUndo() => _readyForInput && !_finished && Encounter().Data.As<BattleState>("battle").CanUndo;
    public bool IsMine(int square) => square >= 0 && square < _state.Area && IsPlayerTurn()
        && _state.PieceAt(square) is { Side: Side.White };
    public Godot.Collections.Array<Godot.Collections.Dictionary> Pieces()
    {
        var list = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        var visible = Visibility.VisibleSquares(_state, Side.White);
        foreach (var p in _state.PiecesOnBoard())
        {
            // Fog of war: an enemy out of sight is an unknown piece, marked only by whether it has a power.
            if (FogView.IsHidden(_state, visible, p.Square))
            {
                list.Add(new Godot.Collections.Dictionary { ["id"] = p.Id, ["square"] = p.Square, ["symbol"] = "?",
                    ["unknown"] = true, ["powered"] = FogView.IsPowered(p), ["badges"] = new Godot.Collections.Array<Godot.Collections.Dictionary>() });
                continue;
            }
            var badges = new Godot.Collections.Array<Godot.Collections.Dictionary>();
            foreach (var ability in p.Abilities)
                badges.Add(new Godot.Collections.Dictionary { ["code"] = BoardView.BadgeCode(ability.Def.Id, ability.Def.Name),
                    ["color"] = BoardView.BadgeColor(ability.Def.Id).Lightened(0.35f), ["name"] = ability.Def.Name, ["id"] = ability.Def.Id });
            list.Add(new Godot.Collections.Dictionary { ["id"] = p.Id, ["square"] = p.Square, ["badges"] = badges,
                ["sick"] = p.Abilities.Any(a => a.Def is DiseaseAbility),
                ["symbol"] = (p.Side == Side.White ? char.ToUpperInvariant(p.Def.Symbol) : char.ToLowerInvariant(p.Def.Symbol)).ToString() });
        }
        return list;
    }
    /// <summary>The run's case (<see cref="RunInventory"/>), one entry per occupied slot: {piece_id, symbol, col, row, square}
    /// (<see cref="CaseSlots.Map"/>). In the battle's first game <c>square</c> is where the formation put the piece and
    /// <c>piece_id</c> the white piece that started there; in a later game (survivors carried over) each slot takes a
    /// white piece of its kind, square -1; in a FEN battle (not from the case) both are -1. <c>symbol</c> is the light FEN letter.</summary>
    public Godot.Collections.Array<Godot.Collections.Dictionary> InventorySlots()
    {
        var list = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        var encounter = Encounter();
        var battle = encounter.Data.As<BattleState>("battle");
        bool fromCase = battle.Started && RunJson.Decode<BattleParameters>(encounter.Definition.Parameters).Fen == null;
        // The placed position is the earliest undo point; with none, no move has been played yet.
        var start = fromCase && battle.Stage == 0 ? (battle.UndoPositions.Count > 0 ? battle.UndoPositions[0] : battle.Position) : null;
        var current = fromCase && battle.Stage > 0 ? _state.Capture() : null;
        foreach (var slot in CaseSlots.Map(RunInventory.Read(_session.State.Inventory), start, current))
        {
            char symbol = _catalog.FindPiece(slot.Piece.Piece)?.Symbol ?? 'P';
            list.Add(new Godot.Collections.Dictionary { ["piece_id"] = slot.PieceId, ["symbol"] = char.ToUpperInvariant(symbol).ToString(),
                ["col"] = slot.Piece.Col, ["row"] = slot.Piece.Row, ["square"] = slot.Square });
        }
        return list;
    }
    /// <summary>The enemy's case (<see cref="RogueChess.Runs.EnemyCase"/>), one entry per black piece it holds:
    /// {piece_id, symbol, col, row, square}, filled from the battle's starting position in its first game and from the
    /// current position in a later one. <c>symbol</c> is the dark FEN letter, or "?" for every piece when the battle has
    /// fog of war (the case doesn't give away what the fog hides). Empty when the enemy has no pieces.</summary>
    public Godot.Collections.Array<Godot.Collections.Dictionary> EnemySlots()
    {
        var list = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        bool fog = Visibility.VisibleSquares(_state, Side.White) != null;
        foreach (var slot in RogueChess.Runs.EnemyCase.Map(EnemyCasePosition()))
        {
            char symbol = _catalog.FindPiece(slot.Piece)?.Symbol ?? 'p';
            list.Add(new Godot.Collections.Dictionary { ["piece_id"] = slot.PieceId, ["col"] = slot.Col, ["row"] = slot.Row,
                ["square"] = slot.Square, ["symbol"] = fog ? "?" : char.ToLowerInvariant(symbol).ToString() });
        }
        return list;
    }
    /// <summary>How many columns of slots the enemy's case has (it always has two rows).</summary>
    public int EnemyCaseColumns() => RogueChess.Runs.EnemyCase.Columns(RogueChess.Runs.EnemyCase.Map(EnemyCasePosition()).Count);

    private GameStateSnapshot EnemyCasePosition()
    {
        var battle = Encounter().Data.As<BattleState>("battle");
        // The first game's starting position is its earliest undo point; with none, no move has been played yet.
        if (battle.Started && battle.Stage == 0) return battle.UndoPositions.Count > 0 ? battle.UndoPositions[0] : battle.Position;
        return _state.Capture();
    }
    /// <summary>The run's relic slots, always 3: {} when empty, else {id, name, description}.</summary>
    public Godot.Collections.Array<Godot.Collections.Dictionary> Relics() => RelicCards(_catalog, RunInventory.Read(_session.State.Inventory));

    /// <summary>The run's consumable slots, always 2: {} when empty, else {id, name, description}.</summary>
    public Godot.Collections.Array<Godot.Collections.Dictionary> Consumables() => ConsumableCards(_catalog, RunInventory.Read(_session.State.Inventory));

    /// <summary>common/item_cards.gd's entries for <paramref name="inventory"/>'s relic slots (also the inventory screen's).</summary>
    public static Godot.Collections.Array<Godot.Collections.Dictionary> RelicCards(Catalog catalog, RunInventory inventory) => Cards(inventory.Relics,
        id => catalog.FindRelic(id)?.Invoke(Side.White) is { } r ? (r.Name, r.Description) : null);

    /// <summary>common/item_cards.gd's entries for <paramref name="inventory"/>'s consumable slots.</summary>
    public static Godot.Collections.Array<Godot.Collections.Dictionary> ConsumableCards(Catalog catalog, RunInventory inventory) => Cards(inventory.Consumables,
        id => catalog.FindConsumable(id) is { } c ? (c.Name, c.Description) : null);

    private static Godot.Collections.Array<Godot.Collections.Dictionary> Cards(IReadOnlyList<string?> slots, Func<string, (string Name, string Description)?> find)
    {
        var list = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        foreach (var id in slots)
            list.Add(id != null && find(id) is { } info
                ? new Godot.Collections.Dictionary { ["id"] = id, ["name"] = info.Name, ["description"] = info.Description }
                : new Godot.Collections.Dictionary());
        return list;
    }

    /// <summary>The board's special squares (walls, fire, tombs...): {square, id, name, color}. chess_set.gd's
    /// show_tiles draws Slippery ones ("slippery") as beer puddles.</summary>
    public Godot.Collections.Array<Godot.Collections.Dictionary> Tiles()
    {
        var list = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        var visible = Visibility.VisibleSquares(_state, Side.White);
        for (int sq = 0; sq < _state.Area; sq++)
        {
            var tile = _state.TileAt(sq);
            if (tile.Def.IsDefault || FogView.IsHidden(_state, visible, sq)) continue;
            list.Add(new Godot.Collections.Dictionary { ["square"] = sq, ["id"] = tile.Def.Id, ["name"] = tile.Def.Name, ["color"] = TileColor(tile.Def.Id) });
        }
        return list;
    }
    /// <summary>A taken piece's symbol ("q", "N"), so a piece the fog hid can show what it was as it leaves the
    /// board; "" for a piece still on the board (that would give it away) or one that doesn't exist.</summary>
    public string TakenSymbol(int id) => _state.GetPiece(id) is { IsOnBoard: false } p
        ? (p.Side == Side.White ? char.ToUpperInvariant(p.Def.Symbol) : char.ToLowerInvariant(p.Def.Symbol)).ToString() : "";
    /// <summary>Fog of war: the squares the player can't see (empty without fog), for chess_set.gd's show_vision.</summary>
    public int[] DarkSquares()
    {
        var visible = Visibility.VisibleSquares(_state, Side.White);
        return visible == null ? Array.Empty<int>() : Enumerable.Range(0, _state.Area).Where(sq => !visible[sq]).ToArray();
    }
    /// <summary>The gas clouds Infected pieces released in the frame just played (read it when <see cref="SignalName.Moved"/>
    /// fires): {square (where the carrier was taken), squares (the cloud, on the board), infected (ids of pieces the
    /// gas made sick that the player can see)}. Empty for a frame without one. The cloud itself shows even over squares
    /// the fog hides; who it infected there doesn't.</summary>
    public Godot.Collections.Array<Godot.Collections.Dictionary> GasBursts() => _gas;

    /// <summary>Plays the frame's action again on a copy of the position before it, with the engine's trace on, to see
    /// which Infected pieces were captured and whom their gas infected (a frame carries only the position after).
    /// Presentation only: the result is checked against the frame's position and dropped if it doesn't match.</summary>
    private Godot.Collections.Array<Godot.Collections.Dictionary> ReadGas(GameState before, GameState after)
    {
        var bursts = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        if (after.History.Count != before.History.Count + 1) return bursts;
        var probe = before.Clone();
        var result = Game.PlayTurn(probe, after.History[^1].Move, new ResolveOptions(Trace: true));
        if (!result.Accepted || result.Trace == null || probe.Hash != after.Hash) return bursts;
        var visible = Visibility.VisibleSquares(after, Side.White);
        var infected = new Dictionary<int, Godot.Collections.Array<int>>();
        foreach (var f in result.Trace.AllFacts)
        {
            if (f.Kind == FactKinds.Died && InfectedAbility.IsCapture(f.Cause)
                && f.Piece?.Abilities.FirstOrDefault(a => a.Def is InfectedAbility)?.Def is InfectedAbility gas)
            {
                var squares = new Godot.Collections.Array<int>();
                int cx = after.FileOf(f.From), cy = after.RankOf(f.From);
                for (int dy = -gas.Radius; dy <= gas.Radius; dy++)
                    for (int dx = -gas.Radius; dx <= gas.Radius; dx++)
                        if (after.InBounds(cx + dx, cy + dy)) squares.Add(after.Sq(cx + dx, cy + dy));
                infected[f.From] = new Godot.Collections.Array<int>();
                bursts.Add(new Godot.Collections.Dictionary { ["square"] = f.From, ["squares"] = squares, ["infected"] = infected[f.From] });
            }
            else if (f.Kind == FactKinds.PieceChanged && f.Added && f.Cause == InfectedAbility.Cause && f.Piece is { } sick
                     && infected.TryGetValue(f.Source.Square, out var ids)
                     && after.GetPiece(sick.Id) is { IsOnBoard: true } now && !FogView.IsHidden(after, visible, now.Square))
                ids.Add(sick.Id);
        }
        return bursts;
    }
    private static Color TileColor(string id) => id switch
    {
        "wall" => Colors.Silver, "guardian" => Colors.Gold, "gate" => new Color(1f, 0.85f, 0.35f), "fog" => Colors.LightSteelBlue,
        "fire" => new Color(1f, 0.45f, 0.1f), "slippery" => new Color(1f, 0.72f, 0.25f), "freeze" => new Color(0.55f, 0.85f, 1f), "tomb" => new Color(0.6f, 0.55f, 0.5f),
        _ => Colors.Orchid,
    };
    /// <summary>What's on a square, for the hover line: "Your Knight: Exploding, Phantom".</summary>
    public string Describe(int square)
    {
        if (square < 0 || square >= _state.Area) return "";
        if (FogView.IsHidden(_state, Visibility.VisibleSquares(_state, Side.White), square))
            return _state.PieceAt(square) is { } unseen
                ? FogView.IsPowered(unseen) ? "Unknown piece (empowered)" : "Unknown piece" : "";
        var parts = new List<string>();
        if (_state.PieceAt(square) is { } piece)
        {
            string owner = piece.Side == Side.White ? "Your" : "Their";
            parts.Add(piece.Abilities.Count == 0 ? $"{owner} {piece.Def.Name}"
                : $"{owner} {piece.Def.Name}: {string.Join(", ", piece.Abilities.Select(a => a.Def.Name))}");
        }
        var tile = _state.TileAt(square);
        if (!tile.Def.IsDefault) parts.Add(tile.Def.Name);
        return string.Join("  ·  ", parts);
    }
    private List<Move> Legal()
    {
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(_state, moves);
        return moves;
    }
    public int[] Targets(int square) => IsMine(square)
        ? Legal().Where(m => m.From == square).Select(m => m.To).Distinct().ToArray() : Array.Empty<int>();
    public bool IsCapture(int from, int to) => Legal().Any(m => m.From == from && m.To == to && m.IsCapture);
    /// <summary>Whether <paramref name="from"/> can free the trapped ally on <paramref name="to"/> (it stays put).</summary>
    public bool IsFree(int from, int to) => Legal().Any(m => m.From == from && m.To == to && m.Is(MoveFlags.Free));
    /// <summary>Moves played so far (0: the opening position, as the encounter set it up).</summary>
    public int Ply => _state.Ply;
    /// <summary>The coin's square (the street urchins' stake, tile "coin"), or -1 while there's none on the board.</summary>
    public int CoinSquare()
    {
        for (int sq = 0; sq < _state.Area; sq++)
            if (_state.TileAt(sq).Def.Id == "coin") return sq;
        return -1;
    }
    /// <summary>Whose king stands on the coin: "player", "enemy", or "" (nobody's). It wins at that side's next turn start.</summary>
    public string CoinHolder()
    {
        int sq = CoinSquare();
        if (sq < 0 || _state.PieceAt(sq) is not { Def.IsRoyal: true } king) return "";
        return king.Side == Side.White ? "player" : "enemy";
    }
    /// <summary>Who won outright, the way a king on the coin does: "player", "enemy", or "" (nobody, or a king was taken).</summary>
    public string DeclaredWinner() => _state.HasWon(Side.White) ? "player" : _state.HasWon(Side.Black) ? "enemy" : "";
    public int CheckedKing()
    {
        if (!MoveGenerator.IsInCheck(_state, _state.SideToMove)) return -1;
        return _state.PiecesOnBoard(_state.SideToMove).FirstOrDefault(p => p.Def.IsRoyal)?.Square ?? -1;
    }
    public bool TryMove(int from, int to)
    {
        if (!IsMine(from) || Legal().Where(m => m.From == from && m.To == to).Select(m => (Move?)m).FirstOrDefault() is not { } move)
            return false;
        return Submit(RunCommand.Create("battle.move", new BattleMove(from, to, Free: move.Is(MoveFlags.Free)), _encounterId));
    }
    /// <summary>Your banked spell's name ("Throw Net"), or "" while you hold none.</summary>
    public string SpellName() => _state.Spell(Side.White)?.Name ?? "";
    /// <summary>What your banked spell does, or "".</summary>
    public string SpellDescription() => _state.Spell(Side.White)?.Description ?? "";
    /// <summary>Your banked spell's id ("throw-net"), or "" while you hold none.</summary>
    public string SpellId() => _state.Spell(Side.White)?.Id ?? "";
    /// <summary>Each of your periodic spell generators on the board: {square, filled (your turns counted toward its
    /// next spell), interval (turns per spell)}.</summary>
    public Godot.Collections.Array<Godot.Collections.Dictionary> SpellCharges()
    {
        var list = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        foreach (var p in _state.PiecesOnBoard(Side.White))
            foreach (var ability in p.Abilities)
                if (ability.Def is RogueChess.Engine.Content.Spells.PeriodicSpellGenerator g)
                    list.Add(new Godot.Collections.Dictionary { ["square"] = p.Square,
                        ["filled"] = ability.Var(RogueChess.Engine.Content.Spells.PeriodicSpellGenerator.CountVar), ["interval"] = g.Interval });
        return list;
    }
    /// <summary>Squares your banked spell can be cast at right now (empty when it isn't your move or you hold none).</summary>
    public int[] SpellTargets() => IsPlayerTurn()
        ? Legal().Where(m => m.IsSpell).Select(m => m.To).Distinct().ToArray() : Array.Empty<int>();
    /// <summary>Cast your banked spell at <paramref name="target"/>. A free action: it stays your move.</summary>
    public bool TryCastSpell(int target)
    {
        if (!IsPlayerTurn() || !Legal().Any(m => m.IsSpell && m.To == target)) return false;
        return Submit(RunCommand.Create("battle.move", new BattleMove(-1, target, Spell: true), _encounterId));
    }
    /// <summary>The consumable id in inventory slot <paramref name="slot"/>, or null for an empty or missing slot.</summary>
    private string? ConsumableIn(int slot)
    {
        var slots = RunInventory.Read(_session.State.Inventory).Consumables;
        return slot >= 0 && slot < slots.Count ? slots[slot] : null;
    }
    /// <summary>Where the consumable in inventory slot <paramref name="slot"/> can be used right now: [-1] for an
    /// untargeted one, empty when it isn't your move, the slot is empty or there's nowhere to use it.</summary>
    public int[] ConsumableTargets(int slot)
    {
        if (!IsPlayerTurn() || ConsumableIn(slot) is not { } id) return Array.Empty<int>();
        return Legal().Where(m => m.IsConsumable && _state.Globals[m.Aux].Def.Id == id).Select(m => m.To).Distinct().ToArray();
    }
    /// <summary>Use the consumable in inventory slot <paramref name="slot"/> at <paramref name="target"/> (-1 untargeted).
    /// A free action: it stays your move. The run spends it at once and undo can't bring it back.</summary>
    public bool TryUseConsumable(int slot, int target)
    {
        if (ConsumableIn(slot) is not { } id || !ConsumableTargets(slot).Contains(target)) return false;
        return Submit(RunCommand.Create("battle.move", new BattleMove(-1, target, Consumable: id), _encounterId));
    }
    public bool Undo() => CanUndo() && Submit(RunCommand.Create("battle.undo", new { }, _encounterId));
    public bool Leave()
    {
        if (_pending != null || _frames.Count > 0 || (!_readyForInput && !_finished)) return false;
        if (_finished) { ReturnToWorld(); return true; }
        _returnAfter = true;
        return Submit(RunCommand.Create("battle.resign", new { }, _encounterId));
    }
    private bool Submit(RunCommand command)
    {
        if (!_readyForInput || _pending != null) return false;
        ClearHint();
        // Only time at the board, on your turn, is charged to the run clock.
        long duration = _clockStarted ? (long)Stopwatch.GetElapsedTime(_decisionStart).TotalMilliseconds : 0;
        long revision = _session.Sequence;
        _before = _session.State.Phase;
        _readyForInput = false;
        _cancel = new CancellationTokenSource();
        var token = _cancel.Token;
        _pending = Task.Run(() => _session.Execute(command, duration, revision, token), token);
        EmitSignal(SignalName.Thinking);
        return true;
    }
    public override void _Process(double delta)
    {
        if (_state == null) return;
        _sinceFrame += delta;
        if (_pending != null)
        {
            if (!_pending.IsCompleted) return;
            var task = _pending; _pending = null;
            _cancel?.Dispose(); _cancel = null;
            if (task.IsCanceled || task.IsFaulted)
            {
                _readyForInput = true;
                EmitSignal(SignalName.Failed, task.Exception?.GetBaseException().Message ?? "Move cancelled.");
                return;
            }
            var result = task.Result;
            if (!result.Accepted)
            {
                _readyForInput = true;
                EmitSignal(SignalName.Failed, result.Reason ?? "Move rejected.");
                return;
            }
            _host?.NotifyCommit(_before, result);
            _timerMs = _session.State.TimerMs ?? -1;
            foreach (var change in result.Effects.OfType<TimerChanged>())
                EmitSignal(SignalName.TimerChanged, change.DeltaMs, change.Cause);
            foreach (var frame in result.Effects.OfType<BattleStep>()) _frames.Enqueue(frame);
            _sinceFrame = 1;
            if (_frames.Count == 0) { FinishPlayback(); return; }
        }
        if (_frames.Count > 0)
        {
            var next = _frames.Peek();
            // A new game waits a little longer, so the move that won the last one can be seen.
            if (_sinceFrame < (next.NewGame ? 1.6 : 0.65) || (next.ByEnemy && Busy)) return;
            _frames.Dequeue();
            var before = _state;
            _state = GameState.Restore(next.State, _catalog);
            _gas = ReadGas(before, _state);
            _sinceFrame = 0;
            if (next.NewGame) EmitSignal(SignalName.GameStarted, Stage());
            else EmitSignal(SignalName.Moved, next.From, next.To, next.ByEnemy);
            return;
        }
        if (!_readyForInput && !_finished && _sinceFrame >= 0.45) FinishPlayback();
        // Out of time while thinking: the run is over.
        if (ClockRunning() && TimeLeftMs() <= 0)
        {
            Submit(RunCommand.Create(RunSession.TimeoutCommand, new { }, _encounterId));
            return;
        }
        if (_autoplay && _readyForInput && !Busy && !_finished && _sinceFrame >= 0.8)
        {
            var agent = new AgentFactory().Create(AgentProfile.Novice with { TimeBudgetMs = 0, NodeBudget = 2000 });
            if (agent.Decide(_state.Clone()).Move is { } move)
                Submit(RunCommand.Create("battle.move", new BattleMove(move.From, move.To, move.Promotion, move.Is(MoveFlags.Free), move.IsSpell), _encounterId));
        }
        UpdateHint();
    }
    private EncounterState Encounter() => _session.State.Encounters.Single(e => e.Definition.Id == _encounterId);
    private void Synchronize()
    {
        ClearHint();
        var encounter = Encounter();
        _state = GameState.Restore(encounter.Data.As<BattleState>("battle").Position, _catalog);
        _finished = encounter.Status == EncounterStatus.Completed;
        _timerMs = _session.State.TimerMs ?? -1;
    }
    private void FinishPlayback()
    {
        Synchronize();
        _readyForInput = !_finished;
        _decisionStart = Stopwatch.GetTimestamp();
        EmitSignal(SignalName.Refreshed);
        if (_finished)
        {
            string winner = Encounter().Outcome ?? "draw";
            EmitSignal(SignalName.Finished, winner);
        }
        if (_returnAfter) Callable.From(ReturnToWorld).CallDeferred();
    }
    private void ReturnToWorld()
    {
        if (_host != null) _host.ShowWorld();
        else GetTree().ChangeSceneToFile("res://menu/MainMenu.tscn");
    }
    public override void _ExitTree() => Cancel();
    private void Cancel()
    {
        ClearHint();
        _cancel?.Cancel();
        _frames.Clear();
        if (_pending is { } task && _cancel is { } source) _ = task.ContinueWith(_ => source.Dispose(), TaskScheduler.Default);
        else _cancel?.Dispose();
        _cancel = null; _pending = null;
    }
}
