using System;
using System.Diagnostics;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;
using Godot;
using GodotChess.Inn;
using GodotChess.Sandbox;
using RogueChess.Engine.Content;
using RogueChess.Engine.Core;
using RogueChess.Runs;
using FileAccess = Godot.FileAccess;
using RandomNumberGenerator = System.Security.Cryptography.RandomNumberGenerator;

namespace GodotChess.Run;

/// <summary>Survives encounter view changes. Godot owns presentation/storage adapters, never simulation rules.</summary>
public partial class RunHost : Control
{
    [Export] public bool SkipEncounterIntro { get; set; }
    [Export] public string StoragePath { get; set; } = "user://runs/current.json";
    public static RunHost? Active { get; private set; }
    public RunSession? Session { get; private set; }
    private FileRunStore _store = null!;
    private RunPersistence _persistence = null!;
    private Node? _view;
    private Label _error = null!;
    private long _decisionStart;
    private CancellationTokenSource? _replayCancellation;
    private int _viewGeneration;
    private sealed record Presentation(string? ScenePath, Func<Node>? Create = null);
    private readonly Dictionary<string, Presentation> _presentations = new(StringComparer.Ordinal)
    {
        ["bartender"] = new("res://inn/Inn.tscn"),
        ["regular"] = new("res://inn/Inn.tscn"),
        ["urchins"] = new("res://gutter/Gutter.tscn"),
        ["sewer"] = new("res://sewer/Sewer.tscn"),
        ["town_gate"] = new("res://town_gate/TownGate.tscn"),
        ["rooftop"] = new("res://experiments/chimney_corner/ChimneyCorner.tscn"),
        ["forge"] = new("res://experiments/forge/Forge.tscn"),
    };
    // Kinds whose view is built in code rather than loaded (see _Ready).
    private void RegisterCodeViews()
    {
        _presentations["shop"] = new(null, BuildShopPage);
        _presentations[ArmyDraftHandler.Kind] = new(null, BuildDraftPage);
    }
    private static readonly Dictionary<string, string> MapLabels = new(StringComparer.Ordinal)
    {
        ["bartender"] = "The inn",
        ["regular"] = "Regular",
        ["urchins"] = "The gutter",
        ["sewer"] = "The sewer", ["town_gate"] = "The town gate",
        ["rooftop"] = "The rooftop",
        ["forge"] = "The forge",
        ["shop"] = "The shop",
        [ArmyDraftHandler.Kind] = "Your army",
    };
    /// <summary>A small icon per encounter kind for the maps: what you'll meet there at a glance.</summary>
    private static readonly Dictionary<string, string> KindIcons = new(StringComparer.Ordinal)
    {
        ["bartender"] = "res://run/icons/inn.svg", ["urchins"] = "res://run/icons/gutter.svg",
        ["sewer"] = "res://run/icons/sewer.svg", ["rooftop"] = "res://run/icons/rooftop.svg",
        ["forge"] = "res://run/icons/forge.svg", ["town_gate"] = "res://run/icons/town_gate.svg",
        ["regular"] = "res://run/icons/regular.svg", ["shop"] = "res://run/icons/shop.svg",
    };
    private static Texture2D? KindIcon(string kind)
        => KindIcons.TryGetValue(kind, out var path) && ResourceLoader.Exists(path) ? GD.Load<Texture2D>(path) : null;
    private const string BlitzConfigPath = "res://run/blitz.json";
    private const string InventoryScreenPath = "res://run/InventoryScreen.tscn";
    private Catalog? _catalog;
    private BlitzConfig? _blitz;
    private BlitzConfig Blitz => _blitz ??= RunJson.Read<BlitzConfig>(FileAccess.GetFileAsString(BlitzConfigPath));
    private const string ClassesPath = "res://run/classes.json";
    private BlitzClasses? _classes;
    private BlitzClasses Classes => _classes ??= RunJson.Read<BlitzClasses>(FileAccess.GetFileAsString(ClassesPath));
    // Keep the PackedScene alive across visits; Godot's resource cache uses weak references.
    // Only resources load on a worker. Instantiation and scene-tree work stay on the main thread.
    private readonly Dictionary<string, PackedScene> _loadedScenes = new(StringComparer.Ordinal);
    private readonly HashSet<string> _loadingScenes = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _sceneLoadErrors = new(StringComparer.Ordinal);
    public override void _Ready()
    {
        Active = this;
        MouseFilter = MouseFilterEnum.Ignore;
        RegisterCodeViews();
        _store = new FileRunStore(ProjectSettings.GlobalizePath(StoragePath));
        _persistence = new RunPersistence(_store);
        var preferences = new ConfigFile();
        if (preferences.Load(StoragePath + ".settings.cfg") == Error.Ok)
        {
            int policy = preferences.GetValue("saving", "policy", 0).AsInt32();
            if (Enum.IsDefined(typeof(SavePolicy), policy)) _persistence.Policy = (SavePolicy)policy;
        }
        var warnings = new CanvasLayer { Layer = 90 };
        AddChild(warnings);
        _error = new Label { Position = new Vector2(18, 8), MouseFilter = MouseFilterEnum.Ignore };
        _error.AddThemeColorOverride("font_color", new Color("#ffc8a0"));
        _error.AddThemeColorOverride("font_outline_color", Colors.Black);
        _error.AddThemeConstantOverride("outline_size", 6);
        warnings.AddChild(_error);
        string? seedArg = OS.GetCmdlineUserArgs().FirstOrDefault(a => a.StartsWith("--run-seed=", StringComparison.Ordinal));
        // --run-blitz=<rank id> starts a Blitz run at that rank (with --run-seed, or a fixed seed of 1), as
        // --run-class=<class id> (run/classes.json; the first class by default).
        string? blitzArg = OS.GetCmdlineUserArgs().FirstOrDefault(a => a.StartsWith("--run-blitz=", StringComparison.Ordinal));
        string? classArg = OS.GetCmdlineUserArgs().FirstOrDefault(a => a.StartsWith("--run-class=", StringComparison.Ordinal))?.Split('=')[1];
        ulong seed = 0;
        bool seeded = seedArg != null && ulong.TryParse(seedArg.Split('=')[1], out seed);
        if (blitzArg != null) NewRun(seeded ? seed : 1, blitzArg.Split('=')[1], classArg);
        else if (seeded) NewRun(seed);
        else ShowLobby();
    }
    public override void _ExitTree()
    {
        _viewGeneration++;
        _replayCancellation?.Cancel();
        _loadedScenes.Clear();
        if (Active == this) Active = null;
        Input.SetDefaultCursorShape(Input.CursorShape.Arrow);
    }
    private async void RequestScene(string path)
    {
        if (_loadedScenes.ContainsKey(path) || _loadingScenes.Contains(path) || _sceneLoadErrors.ContainsKey(path)) return;
        _loadingScenes.Add(path);
        try
        {
            var error = ResourceLoader.LoadThreadedRequest(path, "PackedScene");
            if (error != Error.Ok) throw new IOException($"Could not load encounter scene '{path}' ({error}).");
            var tree = GetTree();
            // Use the tree's lifetime: finish collecting an outstanding request even if the
            // player leaves this host during preload. Never block _ExitTree waiting on I/O.
            while (ResourceLoader.LoadThreadedGetStatus(path) == ResourceLoader.ThreadLoadStatus.InProgress)
                await tree.ToSignal(tree, SceneTree.SignalName.ProcessFrame);
            var scene = ResourceLoader.LoadThreadedGet(path) as PackedScene;
            if (scene == null) throw new IOException($"Could not load encounter scene '{path}'.");
            if (IsInstanceValid(this) && IsInsideTree()) _loadedScenes[path] = scene;
        }
        catch (Exception e) { _sceneLoadErrors[path] = e.Message; }
        finally { _loadingScenes.Remove(path); }
    }
    private void SetView(Node node)
    {
        _viewGeneration++;
        _replayCancellation?.Cancel();
        if (_view != null) { RemoveChild(_view); _view.QueueFree(); }
        _ladderPage = null;
        _ladderMenu = null;
        _view = node;
        AddChild(node);
    }
    private VBoxContainer Page(string title, string subtitle)
    {
        var (background, box) = BuildPage(title, subtitle);
        SetView(background);
        return box;
    }
    private static (Control Background, VBoxContainer Box) BuildPage(string title, string subtitle)
    {
        var background = new ColorRect { Color = new Color("#142126"), MouseFilter = MouseFilterEnum.Ignore };
        background.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
        var margin = new MarginContainer();
        margin.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
        foreach (string edge in new[] { "left", "right", "top", "bottom" }) margin.AddThemeConstantOverride("margin_" + edge, 42);
        background.AddChild(margin);
        var box = new VBoxContainer();
        box.AddThemeConstantOverride("separation", 14);
        margin.AddChild(box);
        var heading = new Label { Text = title };
        heading.AddThemeFontSizeOverride("font_size", 32);
        heading.AddThemeColorOverride("font_color", new Color("#ebd5aa"));
        box.AddChild(heading);
        box.AddChild(new Label { Text = subtitle, AutowrapMode = TextServer.AutowrapMode.WordSmart });
        return (background, box);
    }
    private static Button Button(Container parent, string text, Action action)
    {
        var button = new Button { Text = text, CustomMinimumSize = new Vector2(0, 42) };
        button.Pressed += () => { try { action(); } catch (Exception e) { Active?.Report(e.Message); GD.PrintErr(e); } };
        parent.AddChild(button);
        return button;
    }
    private void Report(string text) => _error.Text = text;
    private void ShowLobby()
    {
        var page = Page("A night in the district", "Start a seeded run, or return to the one you left behind.");
        var row = new HBoxContainer();
        page.AddChild(row);
        // Board: the district map, go where you like. Blitz: a ranked ladder of fights against the clock.
        var mode = new OptionButton { Name = "Mode", CustomMinimumSize = new Vector2(150, 42) };
        mode.AddItem("Board");
        mode.AddItem("Blitz");
        row.AddChild(mode);
        var rank = new OptionButton { Name = "Rank", CustomMinimumSize = new Vector2(190, 42), Visible = false };
        try { foreach (var r in Blitz.Ranks) rank.AddItem(r.Name); }
        catch (Exception e) { Report("Could not read the Blitz ranks: " + e.Message); }
        row.AddChild(rank);
        var cls = new OptionButton { Name = "Class", CustomMinimumSize = new Vector2(210, 42), Visible = false };
        try { foreach (var c in Classes.Classes) { cls.AddItem(c.Name); cls.SetItemTooltip(cls.ItemCount - 1, c.Description); } }
        catch (Exception e) { Report("Could not read the Blitz classes: " + e.Message); }
        row.AddChild(cls);
        // The lobby remembers the last mode, rank and class you picked.
        var preferences = LoadPreferences();
        if (preferences.GetValue("lobby", "mode", "board").AsString() == BlitzRun.Mode) mode.Selected = 1;
        int savedRank = IndexOf(rank, Blitz.Ranks.Select(r => r.Id), preferences.GetValue("lobby", "rank", "").AsString());
        if (savedRank >= 0) rank.Selected = savedRank;
        int savedClass = IndexOf(cls, Classes.Classes.Select(c => c.Id), preferences.GetValue("lobby", "class", "").AsString());
        if (savedClass >= 0) cls.Selected = savedClass;
        rank.Visible = cls.Visible = mode.Selected == 1;
        void Remember()
        {
            var p = LoadPreferences();
            p.SetValue("lobby", "mode", mode.Selected == 1 ? BlitzRun.Mode : "board");
            if (rank.Selected >= 0) p.SetValue("lobby", "rank", Blitz.Ranks[rank.Selected].Id);
            if (cls.Selected >= 0) p.SetValue("lobby", "class", Classes.Classes[cls.Selected].Id);
            SavePreferences(p, "lobby choice");
        }
        mode.ItemSelected += index => { rank.Visible = cls.Visible = index == 1; Remember(); };
        rank.ItemSelected += _ => Remember();
        cls.ItemSelected += _ => Remember();
        var seed = new LineEdit { PlaceholderText = "Seed (leave blank for a new one)", CustomMinimumSize = new Vector2(370, 42) };
        row.AddChild(seed);
        Button(row, "New run", () =>
        {
            ulong chosen;
            if (string.IsNullOrWhiteSpace(seed.Text)) chosen = BitConverter.ToUInt64(RandomNumberGenerator.GetBytes(8));
            else if (!ulong.TryParse(seed.Text, NumberStyles.None, CultureInfo.InvariantCulture, out chosen))
            { Report("Enter a whole-number seed from 0 to 18446744073709551615."); return; }
            if (mode.Selected == 1)
            {
                if (rank.Selected < 0) { Report("No Blitz ranks to choose from."); return; }
                if (cls.Selected < 0) { Report("No Blitz classes to choose from."); return; }
                NewRun(chosen, Blitz.Ranks[rank.Selected].Id, Classes.Classes[cls.Selected].Id);
            }
            else NewRun(chosen);
        });
        if (Session != null) Button(page, "Return to current run", ShowCurrent);
        if (System.IO.File.Exists(_store.Path)) Button(page, "Continue saved run", ContinueRun);
        Button(page, "Import trace for replay", ImportTrace);
        Button(page, "Main menu", () => GetTree().ChangeSceneToFile("res://menu/MainMenu.tscn"));
    }
    /// <summary>The host's preferences file (save policy, last lobby choice); empty when missing or unreadable.</summary>
    private ConfigFile LoadPreferences()
    {
        var preferences = new ConfigFile();
        preferences.Load(StoragePath + ".settings.cfg");
        return preferences;
    }
    private void SavePreferences(ConfigFile preferences, string what)
    {
        var error = preferences.Save(StoragePath + ".settings.cfg");
        if (error != Error.Ok) Report($"Could not save the {what}: {error}");
    }
    /// <summary>The option index of <paramref name="id"/> among <paramref name="ids"/>, or -1 (also when the list is out of step).</summary>
    private static int IndexOf(OptionButton options, IEnumerable<string> ids, string id)
    {
        int index = ids.ToList().IndexOf(id);
        return index < options.ItemCount ? index : -1;
    }
    /// <summary>Starts a new run, with a fresh seed, in the finished run's mode (and Blitz rank and class).</summary>
    private void PlayAgain()
    {
        if (Session == null) { ShowLobby(); return; }
        var definition = Session.Trace.Header.Definition;
        ulong seed = BitConverter.ToUInt64(RandomNumberGenerator.GetBytes(8));
        if (definition.Mode == BlitzRun.Mode && definition.Rank != null) NewRun(seed, definition.Rank, definition.Class);
        else NewRun(seed);
    }
    /// <summary>Shows an existing session (demo and test captures).</summary>
    public void Open(RunSession session)
    {
        Session = session;
        _decisionStart = 0;
        ShowCurrent();
    }
    /// <summary>Starts a run: a Board run (the district map), or with <paramref name="blitzRank"/> a Blitz ladder at that
    /// rank, as class <paramref name="classId"/> (the first class when null). A class that drafts its army opens on the draft.</summary>
    public void NewRun(ulong seed, string? blitzRank = null, string? classId = null)
    {
        try
        {
            var definition = RunJson.Read<RunDefinition>(FileAccess.GetFileAsString("res://run/prototype.json"));
            if (blitzRank != null)
            {
                var cls = classId == null ? Classes.Classes.FirstOrDefault()
                    : Classes.Classes.FirstOrDefault(c => c.Id == classId) ?? throw new FormatException($"Unknown Blitz class '{classId}'.");
                definition = BlitzRun.Build(seed, blitzRank, Blitz, definition, cls);
            }
            Session = RunSession.Start(seed, definition);
            _decisionStart = 0;
            _persistence.Flush(Session);
            Report(_persistence.LastError ?? "");
            // Choosing your army is the first thing a drafting class does: step straight onto the draft.
            if (Session.State.NextStop is { Definition.Kind: ArmyDraftHandler.Kind } draft)
                MoveWorld(draft.Definition.X, draft.Definition.Y);
            else ShowWorld();
        }
        catch (Exception e) { Report(e.Message); GD.PrintErr(e); }
    }
    private void ContinueRun()
    {
        try { Session = RunSession.Restore(_store.Read()); Report(""); }
        catch (Exception e) when (e is IOException or FormatException or System.Text.Json.JsonException)
        {
            if (!System.IO.File.Exists(_store.Path + ".previous")) throw;
            Session = RunSession.Restore(RunJson.Read<RunSave>(System.IO.File.ReadAllText(_store.Path + ".previous")));
            Report("Recovered the previous save. The latest save could not be read: " + e.Message);
        }
        _decisionStart = 0;
        _persistence.MarkLoaded(Session!.Sequence);
        ShowCurrent();
    }
    private async void ShowCurrent()
    {
        var state = Session?.State;
        if (state?.Phase != RunPhase.Encounter) { ShowWorld(); return; }
        var encounter = state.Encounters.Single(e => e.Definition.Id == state.ActiveEncounterId);
        var started = Stopwatch.GetTimestamp();
        Page($"Entering {encounter.Definition.Name}...", "Preparing the encounter.");
        int generation = _viewGeneration;
        bool IsCurrent() => IsInstanceValid(this) && IsInsideTree() && generation == _viewGeneration;
        string? path = null;
        try
        {
            if (!_presentations.TryGetValue(encounter.Definition.Kind, out var presentation))
                throw new InvalidOperationException($"No view registered for encounter kind '{encounter.Definition.Kind}'.");
            path = presentation.ScenePath;
            if (path != null) RequestScene(path);
            // ProcessFrame fires before drawing. Two boundaries guarantee the feedback has
            // rendered before synchronous instantiation/_Ready, even when called from input.
            var tree = GetTree();
            await ToSignal(tree, SceneTree.SignalName.ProcessFrame);
            if (!IsCurrent()) return;
            await ToSignal(tree, SceneTree.SignalName.ProcessFrame);
            if (!IsCurrent()) return;
            while (path != null && !_loadedScenes.ContainsKey(path))
            {
                if (_sceneLoadErrors.TryGetValue(path, out var error)) throw new IOException(error);
                await ToSignal(tree, SceneTree.SignalName.ProcessFrame);
                if (!IsCurrent()) return;
            }
            var loadedAt = Stopwatch.GetTimestamp();
            var view = path != null ? _loadedScenes[path].Instantiate() : presentation.Create!();
            if (path != null) view.Set("skip_intro", SkipEncounterIntro);
            SetView(view);
            _decisionStart = Stopwatch.GetTimestamp();
            GD.Print($"[Run] enter {encounter.Definition.Kind}: {Stopwatch.GetElapsedTime(started).TotalMilliseconds:F1} ms total, " +
                $"{Stopwatch.GetElapsedTime(loadedAt).TotalMilliseconds:F1} ms instantiate/ready");
        }
        catch (Exception e)
        {
            if (!IsCurrent()) return;
            var page = Page("Could not enter the encounter", e.Message);
            // The world command was already committed. Retry presentation without recording it again.
            Button(page, "Retry", () => { if (path != null) _sceneLoadErrors.Remove(path); ShowCurrent(); });
            Button(page, "Save and return to menu", () => { if (SaveNow()) GetTree().ChangeSceneToFile("res://menu/MainMenu.tscn"); });
            GD.PrintErr(e);
        }
    }
    /// <summary>The run clock as m:ss (rounded up, so 0:00 only when it has run out).</summary>
    public static string RunClockText(long ms)
    {
        long seconds = (Math.Max(0, ms) + 999) / 1000;
        return $"{seconds / 60}:{seconds % 60:00}";
    }
    public void ShowWorld()
    {
        if (Session == null) { ShowLobby(); return; }
        var state = Session.State;
        if (state.Phase == RunPhase.Encounter) { ShowCurrent(); return; }
        if (state.Linear) { ShowLadder(state); return; }
        // Prepare only reachable encounters, not the whole map. Simulation is untouched.
        foreach (var next in state.Encounters.Where(e => (e.Status != EncounterStatus.Completed || e.Replayable) &&
                     Math.Max(Math.Abs(state.X - e.Definition.X), Math.Abs(state.Y - e.Definition.Y)) == 1))
            if (_presentations.TryGetValue(next.Definition.Kind, out var presentation) && presentation.ScenePath is { } path)
                RequestScene(path);
        var page = Page("The district", state.OutOfTime ? "Your time is up. The night is over."
            : state.Phase == RunPhase.Ended ? "The night's encounters are complete." : "Move one square in any direction. Capture an encounter to enter.");
        var row = new HBoxContainer();
        row.AddThemeConstantOverride("separation", 32);
        page.AddChild(row);
        var grid = new GridContainer { Columns = state.Width };
        grid.AddThemeConstantOverride("h_separation", 3);
        grid.AddThemeConstantOverride("v_separation", 3);
        row.AddChild(grid);
        for (int y = state.Height - 1; y >= 0; y--)
            for (int x = 0; x < state.Width; x++)
            {
                int targetX = x, targetY = y;
                var encounter = state.Encounters.SingleOrDefault(e => e.Definition.X == x && e.Definition.Y == y);
                bool player = state.X == x && state.Y == y;
                bool completed = encounter?.Status == EncounterStatus.Completed;
                string label = encounter == null ? "" : MapLabels.GetValueOrDefault(encounter.Definition.Kind, "Battle");
                // Won encounters can be replayed, harder each time.
                string name = encounter == null ? "" : encounter.Replayable ? $"{label}\nRematch {encounter.Rematches + 1}"
                    : completed ? "Cleared" : label;
                var square = Button(grid, (player ? "YOU" : name) + $"\n{(char)('a' + x)}{y + 1}", () => MoveWorld(targetX, targetY));
                square.Name = $"Square_{x}_{y}";
                square.CustomMinimumSize = new Vector2(98, 98);
                if (encounter != null && !player && KindIcon(encounter.Definition.Kind) is { } icon) Iconize(square, icon);
                square.Disabled = state.Phase == RunPhase.Ended || Math.Max(Math.Abs(state.X - x), Math.Abs(state.Y - y)) != 1;
                square.TooltipText = encounter?.Definition.Name ?? "An empty square";
                var fill = new StyleBoxFlat { BgColor = player ? new Color("#9f814b") :
                    ((x + y) % 2 == 0 ? new Color("#425558") : new Color("#283a40")) };
                square.AddThemeStyleboxOverride("normal", fill);
                square.AddThemeStyleboxOverride("disabled", fill);
                square.AddThemeColorOverride("font_color", new Color("#f4e7cd"));
                square.AddThemeColorOverride("font_disabled_color", new Color("#aeb9b8"));
            }
        var details = new VBoxContainer { SizeFlagsHorizontal = SizeFlags.ExpandFill };
        details.AddThemeConstantOverride("separation", 14);
        row.AddChild(details);
        if (state.TimerMs is { } timeLeft)
        {
            // The run clock only runs at the board, so here it just shows what's left.
            var clock = new Label { Text = $"Time left  {RunClockText(timeLeft)}" };
            clock.AddThemeFontSizeOverride("font_size", 30);
            details.AddChild(clock);
        }
        details.AddChild(new Label { Text = $"Seed {Session.Trace.Header.Seed}", AutowrapMode = TextServer.AutowrapMode.WordSmart });
        foreach (var encounter in state.Encounters)
            details.AddChild(new Label { Text = $"{encounter.Definition.Name}\n{(char)('a' + encounter.Definition.X)}{encounter.Definition.Y + 1} · {encounter.Status}" });
        if (state.Phase == RunPhase.Ended) Button(details, "Play again", PlayAgain).Name = "PlayAgain";
        Button(details, "Inventory", ShowInventory).Disabled = state.Phase != RunPhase.Overworld;
        Button(details, "Save and return to menu", () => { if (SaveNow()) GetTree().ChangeSceneToFile("res://menu/MainMenu.tscn"); });
        Button(details, "Run tools", ShowTools);
        Button(details, "New run...", ShowLobby);
        if (_decisionStart == 0) _decisionStart = Stopwatch.GetTimestamp();
    }
    private static void Iconize(Button square, Texture2D icon)
    {
        square.Icon = icon;
        square.ExpandIcon = true;
        square.IconAlignment = HorizontalAlignment.Center;
        square.VerticalIconAlignment = VerticalAlignment.Top;
        square.AddThemeConstantOverride("icon_max_width", 44);
    }
    /// <summary>The piece that stands for a ladder stop: a pawn for a regular fight, a knight or a bishop for a
    /// miniboss (by place), the queen for the boss, the king for the army draft and the coin purse for the shop.</summary>
    private static string StopIcon(EncounterState stop)
    {
        string id = stop.Definition.Id, kind = stop.Definition.Kind;
        if (kind == "shop") return "res://run/icons/shop.svg";
        if (kind == ArmyDraftHandler.Kind) return "res://run/icons/piece_king.svg";
        if (id.StartsWith("boss", StringComparison.Ordinal)) return "res://run/icons/piece_queen.svg";
        if (id.StartsWith("miniboss", StringComparison.Ordinal))
            return kind is "bartender" or "sewer" ? "res://run/icons/piece_bishop.svg" : "res://run/icons/piece_knight.svg";
        return "res://run/icons/piece_pawn.svg";
    }
    private static readonly Vector2 StopSize = new(70, 84);
    /// <summary>The Blitz ladder page's root while it is shown: Escape opens its menu only there.</summary>
    private Control? _ladderPage;
    private Control? _ladderMenu;
    /// <summary>A Blitz run: a bar of pieces across the top, one per stop, only the next one open. A beaten stop's
    /// piece lies on its side. Your relics and consumables sit in the top corners as in a fight; Escape opens the menu.</summary>
    private void ShowLadder(RunState state)
    {
        var header = Session!.Trace.Header.Definition;
        string rankName = Blitz.Ranks.FirstOrDefault(r => r.Id == header.Rank)?.Name ?? header.Rank ?? "?";
        var next = state.NextStop;
        bool open = state.Phase != RunPhase.Ended;
        if (next != null && open && _presentations.TryGetValue(next.Definition.Kind, out var nextView)
            && nextView.ScenePath is { } path) RequestScene(path);
        var background = new ColorRect { Name = "LadderPage", Color = new Color("#142126"), MouseFilter = MouseFilterEnum.Ignore };
        background.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
        SetView(background);
        _ladderPage = background;
        var column = new VBoxContainer { Alignment = BoxContainer.AlignmentMode.Begin, MouseFilter = MouseFilterEnum.Ignore };
        column.SetAnchorsAndOffsetsPreset(LayoutPreset.TopWide);
        column.OffsetTop = 22;
        column.AddThemeConstantOverride("separation", 12);
        background.AddChild(column);
        var bar = new HBoxContainer { Name = "Ladder", Alignment = BoxContainer.AlignmentMode.Center };
        bar.AddThemeConstantOverride("separation", 6);
        column.AddChild(bar);
        foreach (var stop in state.Encounters.Where(e => e.Definition.Y == 0).OrderBy(e => e.Definition.X))
        {
            int targetX = stop.Definition.X;
            bool isNext = stop == next && open;
            bool done = stop.Status == EncounterStatus.Completed;
            bool beaten = done && stop.Outcome == "player" && stop.Definition.Kind != "shop";
            bool lost = done && stop.Outcome is not ("player" or EncounterContext.Left);
            var square = Button(bar, "", () => MoveWorld(targetX, 0));
            square.Name = $"Stop_{targetX}";
            square.CustomMinimumSize = StopSize;
            square.Disabled = !isNext;
            square.FocusMode = FocusModeEnum.None;
            square.TooltipText = stop.Definition.Name;
            var fill = new StyleBoxFlat { BgColor = isNext ? new Color("#9f814b", 0.55f) : new Color(0, 0, 0, 0) };
            fill.SetCornerRadiusAll(8);
            if (isNext) { fill.SetBorderWidthAll(2); fill.BorderColor = new Color("#e8c37a"); }
            var hover = (StyleBoxFlat)fill.Duplicate();
            if (isNext) hover.BgColor = new Color("#b8955a", 0.7f);
            foreach (string style in new[] { "normal", "disabled", "pressed", "focus" }) square.AddThemeStyleboxOverride(style, fill);
            square.AddThemeStyleboxOverride("hover", hover);
            var piece = new TextureRect
            {
                Name = "Piece", Texture = GD.Load<Texture2D>(StopIcon(stop)), ExpandMode = TextureRect.ExpandModeEnum.IgnoreSize,
                StretchMode = TextureRect.StretchModeEnum.KeepAspectCentered, MouseFilter = MouseFilterEnum.Ignore,
            };
            piece.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
            piece.OffsetLeft = piece.OffsetRight = 0;
            piece.OffsetTop = 6; piece.OffsetBottom = -6;
            square.AddChild(piece);
            // Beaten: tipped over onto its side, resting on the same ground line it stood on.
            if (beaten)
            {
                piece.PivotOffset = (StopSize - new Vector2(0, 12)) / 2;
                piece.Rotation = -Mathf.Pi / 2;
                piece.Position += new Vector2(0, 9);
            }
            piece.Modulate = lost ? new Color("#d9776a") : done ? new Color(1, 1, 1, 0.45f)
                : isNext ? Colors.White : new Color(1, 1, 1, 0.8f);
        }
        var rank = new Label { Name = "Rank", Text = rankName, HorizontalAlignment = HorizontalAlignment.Center };
        rank.AddThemeFontSizeOverride("font_size", 22);
        rank.AddThemeColorOverride("font_color", new Color("#ebd5aa"));
        column.AddChild(rank);
        string stats = $"Gold  {state.Gold ?? 0}" + (state.TimerMs is { } timeLeft ? $"      Time left  {RunClockText(timeLeft)}" : "");
        var line = new Label { Name = "Stats", Text = stats, HorizontalAlignment = HorizontalAlignment.Center };
        line.AddThemeFontSizeOverride("font_size", 18);
        line.AddThemeColorOverride("font_color", new Color("#aeb9b8"));
        column.AddChild(line);
        var catalog = _catalog ??= ContentLibrary.CreateCatalog();
        var inventory = RunInventory.Read(state.Inventory);
        var cards = GD.Load<Script>("res://common/item_cards.gd");
        foreach (var (items, anchor) in new[] { (InnMatch.RelicCards(catalog, inventory), "left"), (InnMatch.ConsumableCards(catalog, inventory), "right") })
        {
            var row = (Control)cards.Call("new");
            row.Name = anchor == "left" ? "Relics" : "Consumables";
            background.AddChild(row);
            row.Call("show_items", items, anchor);
        }
        // A finished run has nothing left to click on the map: open the menu with the result as its heading.
        if (!open) ToggleLadderMenu();
        if (_decisionStart == 0) _decisionStart = Stopwatch.GetTimestamp();
    }
    /// <summary>How a finished Blitz run ended, for the menu's heading; null while the run is still going.</summary>
    private static string? LadderResult(RunState state)
        => state.Phase != RunPhase.Ended ? null
            : state.OutOfTime ? "Your time is up. The run is over."
            : state.Encounters.All(e => e.Outcome is "player" or EncounterContext.Left) ? "You beat the gate. The run is won."
            : "You lost. The run is over.";
    /// <summary>The ladder's menu, toggled with Escape: a modal over the map. It opens by itself when the run ends.</summary>
    private void ToggleLadderMenu()
    {
        if (_ladderPage == null || Session?.State is not { } state) return;
        if (_ladderMenu != null && IsInstanceValid(_ladderMenu)) { _ladderMenu.QueueFree(); _ladderMenu = null; return; }
        var shade = new ColorRect { Name = "LadderMenu", Color = new Color(0, 0, 0, 0.6f), MouseFilter = MouseFilterEnum.Stop };
        shade.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
        _ladderPage.AddChild(shade);
        _ladderMenu = shade;
        var center = new CenterContainer();
        center.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
        shade.AddChild(center);
        var panel = new PanelContainer();
        var style = new StyleBoxFlat { BgColor = new Color("#1d2b2f"), BorderColor = new Color("#c9a45c") };
        style.SetBorderWidthAll(2);
        style.SetCornerRadiusAll(8);
        style.SetContentMarginAll(24);
        panel.AddThemeStyleboxOverride("panel", style);
        center.AddChild(panel);
        var buttons = new VBoxContainer { CustomMinimumSize = new Vector2(320, 0) };
        buttons.AddThemeConstantOverride("separation", 10);
        panel.AddChild(buttons);
        if (LadderResult(state) is { } result)
        {
            var heading = new Label { Name = "Result", Text = result, HorizontalAlignment = HorizontalAlignment.Center };
            heading.AddThemeFontSizeOverride("font_size", 24);
            heading.AddThemeColorOverride("font_color", new Color("#ebd5aa"));
            buttons.AddChild(heading);
        }
        if (LadderResult(state) != null) Button(buttons, "Play again", PlayAgain).Name = "PlayAgain";
        Button(buttons, LadderResult(state) == null ? "Resume" : "View the map", ToggleLadderMenu);
        Button(buttons, "Inventory", ShowInventory).Disabled = state.Phase != RunPhase.Overworld
            || RunInventory.Read(state.Inventory).Pieces.Count == 0;
        Button(buttons, "Save and return to menu", () => { if (SaveNow()) GetTree().ChangeSceneToFile("res://menu/MainMenu.tscn"); });
        Button(buttons, "Run tools", ShowTools);
        Button(buttons, "New run...", ShowLobby);
        buttons.GetChildren().OfType<Button>().First().GrabFocus();
    }
    public override void _UnhandledInput(InputEvent @event)
    {
        if (@event is InputEventKey { Pressed: true, Echo: false, Keycode: Key.Escape } && _ladderPage != null && _view == _ladderPage)
        {
            ToggleLadderMenu();
            GetViewport().SetInputAsHandled();
        }
    }
    /// <summary>The case between games (run/InventoryScreen.tscn): drag pieces between slots, then Confirm
    /// submits <c>inventory.arrange</c> and returns to the map; Cancel just returns.</summary>
    public void ShowInventory()
    {
        if (Session?.State is not { Phase: RunPhase.Overworld } state) { ShowWorld(); return; }
        var inventory = RunInventory.Read(state.Inventory);
        var catalog = _catalog ??= ContentLibrary.CreateCatalog();
        var pieces = new Godot.Collections.Array<Godot.Collections.Dictionary>();
        foreach (var piece in inventory.Pieces)
        {
            var def = catalog.FindPiece(piece.Piece);
            pieces.Add(new Godot.Collections.Dictionary
            {
                ["symbol"] = char.ToUpperInvariant(def?.Symbol ?? 'P').ToString(), ["name"] = def?.Name ?? piece.Piece,
                ["abilities"] = string.Join(", ", piece.Abilities.Select(a => catalog.FindAbility(a)?.Name ?? a)),
                ["col"] = piece.Col, ["row"] = piece.Row,
            });
        }
        var screen = GD.Load<PackedScene>(InventoryScreenPath).Instantiate<Control>();
        SetView(screen);
        screen.Connect("confirmed", Callable.From<Godot.Collections.Array>(SubmitArrangement));
        screen.Connect("cancelled", Callable.From(ShowWorld));
        screen.Call("show_inventory", pieces, InnMatch.RelicCards(catalog, inventory), InnMatch.ConsumableCards(catalog, inventory));
    }
    private void SubmitArrangement(Godot.Collections.Array slots)
    {
        if (Session == null) return;
        var arrangement = new ArrangeInventory(slots.Select(s => s.AsGodotDictionary())
            .Select(s => new Slot(s["col"].AsInt32(), s["row"].AsInt32())).ToList());
        // Nothing moved: the engine would reject a no-op command, so just go back to the map.
        if (Session.State.Phase == RunPhase.Overworld
            && RunInventory.Read(Session.State.Inventory).Pieces.Select(p => new Slot(p.Col, p.Row)).SequenceEqual(arrangement.Slots))
        { ShowWorld(); return; }
        // Between games: the run clock isn't running.
        var result = Session.Execute(RunCommand.Create("inventory.arrange", arrangement), 0, Session.Sequence);
        if (!result.Accepted) { Report(result.Reason ?? "Could not rearrange the case."); return; }
        NotifyCommit(RunPhase.Overworld, result);
        ShowWorld();
    }
    /// <summary>The shop stop. Nothing for sale yet: you can only walk on.</summary>
    /// <summary>The army draft (placeholder UI): one button per set on offer; picking one makes it your army.</summary>
    private Node BuildDraftPage()
    {
        var (background, box) = BuildPage("Choose your army", "Pick the pieces you'll start the run with. You can rearrange them in your case between games.");
        var catalog = _catalog ??= ContentLibrary.CreateCatalog();
        var encounter = Session?.State is { ActiveEncounterId: { } active } state ? state.Encounters.Single(e => e.Definition.Id == active) : null;
        var offers = encounter?.Data.As<ArmyDraftState>(ArmyDraftHandler.Kind).Offers ?? Array.Empty<IReadOnlyList<string>>();
        for (int i = 0; i < offers.Count; i++)
        {
            int index = i;
            // Strongest first: the king, then by value.
            var pieces = offers[i].Select(id => (Id: id, Def: catalog.FindPiece(id)))
                .OrderByDescending(p => p.Def?.IsRoyal ?? false).ThenByDescending(p => p.Def?.Value ?? 0)
                .ThenBy(p => p.Id, StringComparer.Ordinal).ToList();
            var button = Button(box, "", () =>
            {
                if (Session?.State.ActiveEncounterId is not { } id) { ShowWorld(); return; }
                var result = Session.Execute(RunCommand.Create(ArmyDraftHandler.PickCommand, new DraftPick(index), id), 0, Session.Sequence);
                if (!result.Accepted) { Report(result.Reason ?? "Could not pick that army."); return; }
                NotifyCommit(RunPhase.Encounter, result);
                ShowWorld();
            });
            button.Name = $"Offer_{i}";
            button.SizeFlagsHorizontal = SizeFlags.ShrinkBegin;
            button.TooltipText = string.Join(", ", pieces.GroupBy(p => p.Id).Select(g =>
                (g.First().Def?.Name ?? g.Key) + (g.Count() > 1 ? $" ×{g.Count()}" : "")));
            var icons = new HBoxContainer { Name = "Pieces", MouseFilter = MouseFilterEnum.Ignore };
            icons.AddThemeConstantOverride("separation", 2);
            foreach (var (id, def) in pieces)
            {
                string path = $"res://run/icons/piece_{id}.svg";
                if (ResourceLoader.Exists(path))
                    icons.AddChild(new TextureRect
                    {
                        Texture = GD.Load<Texture2D>(path), CustomMinimumSize = new Vector2(56, 72), MouseFilter = MouseFilterEnum.Ignore,
                        ExpandMode = TextureRect.ExpandModeEnum.IgnoreSize, StretchMode = TextureRect.StretchModeEnum.KeepAspectCentered,
                    });
                else icons.AddChild(new Label { Text = def?.Name ?? id, VerticalAlignment = VerticalAlignment.Center, MouseFilter = MouseFilterEnum.Ignore });
            }
            var margin = new MarginContainer { MouseFilter = MouseFilterEnum.Ignore };
            foreach (string edge in new[] { "left", "right" }) margin.AddThemeConstantOverride("margin_" + edge, 10);
            margin.AddChild(icons);
            button.AddChild(margin);
            // A Button doesn't size to its children: make it as wide as the row of pieces.
            button.CustomMinimumSize = new Vector2(pieces.Count * 58 + 20, 72);
            margin.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
        }
        return background;
    }

    private Node BuildShopPage()
    {
        var (background, box) = BuildPage("The shop", "The shop is closed for now. Pieces, powers and other wares will be sold here soon.");
        if (Session?.State is { } state) box.AddChild(new Label { Text = $"Gold  {state.Gold ?? 0}" });
        Button(box, "Continue", () =>
        {
            if (Session?.State.ActiveEncounterId is not { } id) { ShowWorld(); return; }
            // Not a board: the run clock doesn't run in the shop.
            var result = Session.Execute(RunCommand.Create(ShopHandler.LeaveCommand, new { }, id), 0, Session.Sequence);
            if (!result.Accepted) { Report(result.Reason ?? "Could not leave the shop."); return; }
            NotifyCommit(RunPhase.Encounter, result);
            ShowWorld();
        });
        return background;
    }
    private void MoveWorld(int x, int y)
    {
        if (Session == null) return;
        var before = Session.State.Phase;
        var result = Session.Execute(RunCommand.Create("world.move", new WorldMove(x, y)),
            (long)Stopwatch.GetElapsedTime(_decisionStart).TotalMilliseconds, Session.Sequence);
        if (!result.Accepted) { Report(result.Reason ?? "Move rejected."); return; }
        NotifyCommit(before, result);
        ShowCurrent();
    }
    public void NotifyCommit(RunPhase before, CommandResult result)
    {
        if (Session == null || !result.Accepted) return;
        _persistence.OnCommand(Session, before);
        _decisionStart = Stopwatch.GetTimestamp();
        Report(_persistence.LastError ?? "");
        GD.Print($"[Run] command {result.Sequence}: {Session.Trace.Commands[^1].Command.Type}");
    }
    public bool SaveNow()
    {
        if (Session == null) return false;
        bool saved = _persistence.Flush(Session);
        Report(saved ? "Run saved." : "Could not save: " + _persistence.LastError);
        return saved;
    }
    // Called by the inn if Escape is pressed during its introductory walk.
    public void LeaveEncounter()
    {
        if (Session?.State.ActiveEncounterId is not { } id) { ShowWorld(); return; }
        // In Blitz a resign ends the whole run: Escape during the walk-in doesn't do that.
        if (Session.State.EndOnLoss) { Report("Leaving now would end the run. Concede from the board if you mean it."); return; }
        // Leaving during the intro: you never had a move to make, so the run clock isn't charged.
        var result = Session.Execute(RunCommand.Create("battle.resign", new { }, id), 0, Session.Sequence);
        NotifyCommit(RunPhase.Encounter, result);
        if (result.Accepted) ShowWorld();
    }
    private void ShowTools()
    {
        if (Session == null) return;
        var page = Page("Run tools", $"Seed {Session.Trace.Header.Seed} · {Session.Sequence} recorded commands · {_persistence.LastSavedSequence} last saved");
        var policy = new OptionButton { CustomMinimumSize = new Vector2(320, 42) };
        policy.AddItem("Save on return to the overworld");
        policy.AddItem("Save after every accepted command");
        policy.Selected = (int)_persistence.Policy;
        policy.ItemSelected += index =>
        {
            _persistence.Policy = (SavePolicy)index;
            var preferences = LoadPreferences();
            preferences.SetValue("saving", "policy", (int)index);
            SavePreferences(preferences, "save-policy preference");
        };
        page.AddChild(policy);
        Button(page, "Save now", () => SaveNow());
        Button(page, "Export trace", ExportTrace);
        Button(page, "Inspect this trace", () => ShowReplay(Session.Trace, 0));
        Button(page, "Import trace", ImportTrace);
        page.AddChild(new Label { Text = "Inventory state" });
        page.AddChild(new TextEdit { Text = RunJson.Write(Session.State.Inventory), Editable = false, CustomMinimumSize = new Vector2(400, 100) });
        Button(page, "Back to run", ShowCurrent);
    }
    private void ExportTrace()
    {
        if (Session == null) return;
        var dialog = new FileDialog { Access = FileDialog.AccessEnum.Filesystem, FileMode = FileDialog.FileModeEnum.SaveFile,
            Title = "Export run trace", CurrentFile = $"run-{Session.Trace.Header.Seed}.json", Filters = new[] { "*.json ; Run trace" } };
        AddChild(dialog);
        dialog.FileSelected += path =>
        {
            try { System.IO.File.WriteAllText(path, RunJson.Write(Session.Trace)); Report("Trace exported."); }
            catch (Exception e) { Report(e.Message); }
            dialog.QueueFree();
        };
        dialog.Canceled += dialog.QueueFree;
        dialog.PopupCenteredRatio(0.8f);
    }
    private void ImportTrace()
    {
        var dialog = new FileDialog { Access = FileDialog.AccessEnum.Filesystem, FileMode = FileDialog.FileModeEnum.OpenFile,
            Title = "Import run trace", Filters = new[] { "*.json ; Run trace" } };
        AddChild(dialog);
        dialog.FileSelected += path =>
        {
            try { ShowReplay(RunJson.Read<RunTrace>(System.IO.File.ReadAllText(path)), 0); }
            catch (Exception e) { Report(e.Message); }
            dialog.QueueFree();
        };
        dialog.Canceled += dialog.QueueFree;
        dialog.PopupCenteredRatio(0.8f);
    }
    private async void ShowReplay(RunTrace trace, int sequence)
    {
        var page = Page("Trace inspector", $"Reconstructing command {sequence} of {trace.Commands.Count}...");
        Button(page, "Back", Session == null ? ShowLobby : ShowCurrent);
        _replayCancellation = new CancellationTokenSource();
        var token = _replayCancellation.Token;
        int generation = _viewGeneration;
        try
        {
            var replay = await Task.Run(() => RunSession.Replay(trace, sequence, cancellation: token), token);
            if (!IsInsideTree() || generation != _viewGeneration) return;
            var state = replay.State;
            page = Page("Trace inspector", $"Verified through command {sequence} / {trace.Commands.Count} · Seed {trace.Header.Seed}");
            var controls = new HBoxContainer();
            page.AddChild(controls);
            Button(controls, "Previous", () => ShowReplay(trace, sequence - 1)).Disabled = sequence == 0;
            Button(controls, "Next", () => ShowReplay(trace, sequence + 1)).Disabled = sequence == trace.Commands.Count;
            Button(controls, "Verify full trace", () => ShowReplay(trace, trace.Commands.Count));
            Button(controls, "Back to run", Session == null ? ShowLobby : ShowCurrent);
            page.AddChild(new Label { Text = sequence == 0 ? "Initial generated state" :
                $"{trace.Commands[sequence - 1].Command.Type} · {trace.Commands[sequence - 1].DecisionMilliseconds} ms decision time" });
            var data = new HBoxContainer { SizeFlagsVertical = SizeFlags.ExpandFill };
            page.AddChild(data);
            string? encounterId = state.ActiveEncounterId ?? (sequence > 0 ? trace.Commands[sequence - 1].Command.EncounterId : null);
            var encounter = state.Encounters.FirstOrDefault(e => e.Definition.Id == encounterId);
            if (encounter?.Data.Kind == "battle")
            {
                var catalog = ContentLibrary.CreateCatalog();
                BattleHandler.RegisterBoardEffects(catalog, RunJson.Decode<BattleParameters>(encounter.Definition.Parameters));
                var board = new BoardView3D { State = GameState.Restore(encounter.Data.As<BattleState>("battle").Position, catalog),
                    SizeFlagsHorizontal = SizeFlags.ExpandFill };
                data.AddChild(board);
                board.CustomMinimumSize = new Vector2(600, 450);
                board.RefreshVisuals();
            }
            data.AddChild(new TextEdit { Editable = false, CustomMinimumSize = new Vector2(360, 300), SizeFlagsVertical = SizeFlags.ExpandFill,
                Text = $"Phase: {state.Phase}\nLocation: {state.X}, {state.Y}\nUndos used: {state.UndosUsed}\n\nInventory\n{RunJson.Write(state.Inventory)}\n\nState digest\n{RunJson.Hash(state)}" });
            Report("");
        }
        catch (OperationCanceledException) { }
        catch (Exception e) { if (IsInsideTree() && generation == _viewGeneration) Report(e.Message); }
    }
}
