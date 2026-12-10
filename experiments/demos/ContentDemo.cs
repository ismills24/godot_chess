using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Godot;
using GodotChess.Sandbox;
using GodotChess.Sandbox.Visuals;
using RogueChess.Engine.Content;
using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Content.Spells;
using RogueChess.Engine.Core;
using RogueChess.Engine.Notation;
using RogueChess.Engine.Resolution;
using RogueChess.Engine.Rules;
using Side = RogueChess.Engine.Core.Side;

namespace GodotChess.Experiments.Demos;

/// <summary>
/// Plays one <see cref="DemoScenario"/> with the real engine on the street board and animates each turn's trace
/// wave by wave: moves, captures, shots, explosions, spawns, promotions, tiles, statuses and clock changes. One
/// scene serves every ability, relic, consumable, tile and board effect demo.
/// Render: Godot --path . --resolution 1280x720 --fixed-fps 30 --write-movie out\f.png res://experiments/demos/ContentDemo.tscn -- --demo=marksman
/// The demo quits by itself when its script ends. tools/demos/render_demos.sh renders them all.
/// </summary>
public partial class ContentDemo : Node3D
{
    private const float Cell = 1.45f;

    private static readonly Color Ice = new(0.62f, 0.86f, 1f, 0.42f);
    private static readonly Color Flame = new(1f, 0.45f, 0.08f, 0.85f);
    private static readonly Color DeathRed = new(1f, 0.3f, 0.25f);
    private static readonly Color Gold = new(1f, 0.82f, 0.25f);

    /// <summary>A disease's colour (its badge colour), or a sickly green.</summary>
    private static Color DiseaseColor(AbilityDef? disease)
        => disease is DiseaseAbility d ? BoardView.BadgeColor(d.Id) : new Color(0.45f, 0.75f, 0.15f);

    private DemoScenario _demo = null!;
    private GameState _state = null!;
    private Camera3D _camera = null!;
    private readonly Dictionary<int, Node3D> _pieces = new();
    private readonly Dictionary<int, (string Id, Node3D Node)> _tiles = new();
    private readonly List<Node3D> _markers = new();
    private Node3D? _beer;
    private Control _hud = null!;
    private Label _caption = null!, _turn = null!, _clocks = null!, _spells = null!;
    private readonly Dictionary<int, Label> _badges = new();
    private readonly Dictionary<int, Label> _tileLabels = new();

    public override void _Ready()
    {
        string id = OS.GetCmdlineUserArgs().FirstOrDefault(a => a.StartsWith("--demo="))?["--demo=".Length..] ?? "marksman";
        _demo = DemoScenarios.Find(id) ?? throw new ArgumentException($"no demo '{id}'; known: {string.Join(", ", DemoScenarios.Ids)}");
        _state = _demo.Build();

        var root = GetParent().GetParent();
        var display = root.GetNode<ColorRect>("Display");
        ((ShaderMaterial)display.Material).SetShaderParameter("stage_texture", GetViewport().GetTexture());

        var setting = GD.Load<PackedScene>("res://stages/street/StreetSetting.tscn").Instantiate<Node3D>();
        AddChild(setting);
        var board = GD.Load<PackedScene>("res://stages/street/StreetBoard.tscn").Instantiate<Node3D>();
        board.Set("board_width", _state.Width);
        board.Set("board_height", _state.Height);
        AddChild(board);
        setting.Call("fit", _state.Width, _state.Height);

        var resolver = new PieceVisualResolver();
        foreach (var p in _state.PiecesOnBoard()) AddPiece(p, resolver);

        _camera = new Camera3D { Fov = 40, Current = true };
        AddChild(_camera);
        float depth = _state.Height * Cell;
        _camera.Position = new Vector3(0, depth * 1.42f, depth * 1.28f);
        _camera.LookAt(new Vector3(0, 0, 0.75f));

        var layer = new CanvasLayer { Layer = 2 };
        root.CallDeferred(Node.MethodName.AddChild, layer);
        _hud = new Control { MouseFilter = Control.MouseFilterEnum.Ignore };
        _hud.SetAnchorsAndOffsetsPreset(Control.LayoutPreset.FullRect);
        layer.AddChild(_hud);
        var box = new VBoxContainer { Position = new Vector2(28, 20) };
        _hud.AddChild(box);
        box.AddChild(MakeLabel(_demo.Title, 42, Colors.White));
        var blurb = MakeLabel(_demo.Blurb, 24, new Color("e4e4e4"));
        blurb.AutowrapMode = TextServer.AutowrapMode.WordSmart;
        blurb.CustomMinimumSize = new Vector2(620, 0);
        box.AddChild(blurb);
        _turn = MakeLabel("", 22, new Color("bfe3ff"));
        box.AddChild(_turn);
        _clocks = MakeLabel("", 26, new Color("bfe3ff"));
        _clocks.Visible = _demo.ShowClocks;
        box.AddChild(_clocks);
        _spells = MakeLabel("", 26, new Color("9fe6ee"));
        box.AddChild(_spells);
        _caption = MakeLabel("", 32, new Color("ffe08a"));
        _caption.HorizontalAlignment = HorizontalAlignment.Center;
        _caption.AutowrapMode = TextServer.AutowrapMode.WordSmart;
        _caption.SetAnchorsAndOffsetsPreset(Control.LayoutPreset.BottomWide);
        _caption.OffsetTop = -110; _caption.OffsetBottom = -28; _caption.OffsetLeft = 80; _caption.OffsetRight = -80;
        _hud.AddChild(_caption);

        SyncTiles(animate: false);
        SyncStatuses();
        _ = RunGuarded();
    }

    /// <summary>An exception in the script would otherwise vanish and leave the movie writer running forever.</summary>
    private async Task RunGuarded()
    {
        try { await Run(); }
        catch (Exception e)
        {
            GD.PushError($"demo {_demo.Id} failed: {e}");
            GetTree().Quit(1);
        }
    }

    public override void _Process(double delta) => PlaceLabels();

    // ------------------------------------------------------------------ script

    private async Task Run()
    {
        await Wait(0.1);
        UpdateHud();
        await Wait(1.4);
        foreach (var step in _demo.Steps)
        {
            _caption.Text = step.Caption;
            if (step.Caption.Length > 0) await Wait(0.5);
            if (step.Move.StartsWith("show:"))
            {
                await ShowTargets(MoveText.ParseSquare(_state, step.Move[5..]), step.Hold + 0.8);
                continue;
            }
            var move = MoveText.FindLegal(_state, step.Move) ?? throw new InvalidOperationException($"{_demo.Id}: {step.Move} is not legal");
            var result = Game.PlayTurn(_state, move, new ResolveOptions(Trace: true));
            if (!result.Accepted) throw new InvalidOperationException($"{_demo.Id}: {step.Move} rejected: {result.RejectReason}");
            foreach (var resolution in result.Trace!.Resolutions.Where(r => !r.RolledBack))
                foreach (var wave in resolution.Waves)
                    await Animate(wave);
            UpdateHud();
            await Wait(step.Hold);
        }
        await Wait(1.2);
        GetTree().Quit();
    }

    private async Task Animate(WaveTrace wave)
    {
        double busy = 0;
        bool capture = wave.Facts.Any(f => f.Kind == FactKinds.Moved) && wave.Facts.Any(f => f.Kind == FactKinds.Died && f.Cause != Causes.Ranged);
        var blasts = new HashSet<int>();
        var clouds = new HashSet<int>();
        // A Bouncer knight walking its L lands first; everything else this wave (the knock, the hit) waits for it.
        double lead = wave.Facts.Any(f => f.Kind == FactKinds.Moved && IsBouncerL(f)) ? 0.55 : 0;
        // The forge's hammer comes down on its red-hot squares first; what it crushes dies as it lands.
        var struck = ForgeHammerEffect.Struck(wave.Facts);
        if (struck.Count > 0) await Hammer(struck);
        foreach (var f in wave.Facts)
        {
            switch (f.Kind)
            {
                case FactKinds.Moved when _pieces.TryGetValue(f.Piece!.Id, out var node):
                    int dx = Math.Abs(_state.FileOf(f.From) - _state.FileOf(f.To)), dy = Math.Abs(_state.RankOf(f.From) - _state.RankOf(f.To));
                    if (IsBouncerL(f))
                    {
                        LeapL(node, f.From, f.To);
                        busy = Math.Max(busy, 0.75);
                        break;
                    }
                    if (f.Jump || dx * dy == 2) Hop(node, Center(f.To), lead); else Slide(node, Center(f.To), lead);
                    busy = Math.Max(busy, lead + 0.5);
                    break;
                case FactKinds.Collided when _pieces.TryGetValue(f.Piece!.Id, out var node):
                    Bump(node, Center(f.To));
                    busy = Math.Max(busy, 0.55);
                    break;
                case FactKinds.Died when _pieces.TryGetValue(f.Piece!.Id, out var node):
                    _pieces.Remove(f.Piece.Id);
                    double delay = 0;
                    if (f.Cause == Causes.Ranged && f.Source.Piece is { } shooter && _pieces.TryGetValue(shooter.Id, out var gun))
                    {
                        Tracer(gun.Position, node.Position);
                        delay = 0.3;
                    }
                    else if (f.Cause == Causes.Explosion)
                    {
                        if (blasts.Add(f.Source.Square)) Blast(Center(f.Source.Square));
                        delay = 0.1;
                    }
                    else if (capture) delay = 0.32;
                    delay += lead;
                    Die(node, delay, f.Cause == Causes.Burned ? Flame : f.Cause == Causes.Disease ? DiseaseColor(f.Source.Ability?.Def) : DeathRed);
                    busy = Math.Max(busy, delay + 0.6);
                    break;
                case FactKinds.Spawned:
                    var spawned = AddPiece(f.Piece!, new PieceVisualResolver());
                    spawned.Position = Center(f.To);
                    Rise(spawned);
                    busy = Math.Max(busy, 0.7);
                    break;
                case FactKinds.PieceChanged when f.Added && f.Cause == InfectedAbility.Cause:
                    if (clouds.Add(f.Source.Square)) GasCloud(f.Source.Square, DiseaseColor(f.Ability));
                    busy = Math.Max(busy, 1.3);
                    break;
                case FactKinds.PieceChanged when f.Added && f.Cause == Causes.DiseaseSpread
                                                 && f.Source.Piece is { } carrier && _pieces.TryGetValue(carrier.Id, out var from)
                                                 && _pieces.TryGetValue(f.Piece!.Id, out var to):
                    Spores(from.Position, to.Position, DiseaseColor(f.Ability));
                    busy = Math.Max(busy, 0.7);
                    break;
                case FactKinds.PieceChanged when !f.Added && f.Cause == Causes.Freed
                                                 && f.Source.Piece is { } rescuer && _pieces.TryGetValue(rescuer.Id, out var friend):
                    // The ally lunges at the trapped piece and back: the cage breaks (SyncStatuses, after the wave).
                    Bump(friend, Center(f.From));
                    busy = Math.Max(busy, 0.6);
                    break;
                case FactKinds.PieceChanged when f.Added && f.Cause == ThrowNetSpell.Cause && _pieces.TryGetValue(f.Piece!.Id, out var netted):
                    // The net flies from the caster's spell generator (or its side's edge) and drops over the target.
                    var thrower = Generator(_state.SideToMove) is { } g && _pieces.TryGetValue(g.Id, out var gNode) ? gNode.Position
                        : Center(_state.Sq(_state.Width / 2, _state.SideToMove == Side.White ? 0 : _state.Height - 1));
                    Net(thrower, netted.Position);
                    busy = Math.Max(busy, 0.75);
                    break;
                case FactKinds.VarChanged when f.Var.Kind == VarTargetKind.Side && f.Slot == VarTarget.SpellSlot && f.NewValue != 0:
                    if (f.Source.Piece is { } maker && _pieces.TryGetValue(maker.Id, out var makerNode)) Ring(makerNode.Position, NetColor, 0.7f);
                    busy = Math.Max(busy, 0.6);
                    break;
                case FactKinds.PieceChanged when f.NewDef != null && _pieces.ContainsKey(f.Piece!.Id):
                    Evolve(f.Piece, f.NewDef, f.Cause == Causes.DiseaseDowngrade ? DiseaseColor(f.Source.Ability?.Def) : Gold);
                    busy = Math.Max(busy, 0.75);
                    break;
                case FactKinds.ClockChanged:
                    Floater(f.Side, f.NewValue);
                    busy = Math.Max(busy, 0.6);
                    break;
            }
        }
        if (wave.Facts.Any(f => f.Kind == FactKinds.TileChanged))
        {
            SyncTiles(animate: true);
            busy = Math.Max(busy, 0.65);
        }
        if (busy > 0) await Wait(busy);
        SyncStatuses();
        UpdateHud();
    }

    // ------------------------------------------------------------------ pieces

    private Node3D AddPiece(Piece p, PieceVisualResolver resolver)
    {
        var node = PieceVisualAssembler.Assemble(resolver.Resolve(p));
        node.Position = Center(p.Square);
        AddChild(node);
        _pieces[p.Id] = node;
        return node;
    }

    private bool IsBouncerL(in Fact f)
    {
        int dx = Math.Abs(_state.FileOf(f.From) - _state.FileOf(f.To)), dy = Math.Abs(_state.RankOf(f.From) - _state.RankOf(f.To));
        return dx * dy == 2 && f.Piece!.Def == StandardPieces.Knight && f.Piece.HasAbility(BouncerAbility.Instance);
    }

    private void Hop(Node3D node, Vector3 to, double delay = 0)
    {
        var t = CreateTween();
        if (delay > 0) t.TweenInterval(delay);
        var mid = (node.Position + to) / 2 + Vector3.Up * 0.8f;
        t.TweenProperty(node, "position", mid, 0.22).From(node.Position).SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.Out);
        t.TweenProperty(node, "position", to, 0.22).SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.In);
    }

    /// <summary>A Bouncer knight walks its L: the long leg, then the short leg (the way its knock goes), hopping each.</summary>
    private void LeapL(Node3D node, int from, int to)
    {
        int dx = _state.FileOf(to) - _state.FileOf(from), dy = _state.RankOf(to) - _state.RankOf(from);
        int corner = Math.Abs(dx) > Math.Abs(dy) ? _state.Sq(_state.FileOf(to), _state.RankOf(from)) : _state.Sq(_state.FileOf(from), _state.RankOf(to));
        Vector3 a = Center(from), b = Center(corner), c = Center(to);
        var t = CreateTween();
        t.TweenMethod(Callable.From<float>(k =>
        {
            float first = 2f / 3f;
            float leg = k < first ? k / first : (k - first) / (1 - first);
            var at = k < first ? a.Lerp(b, leg) : b.Lerp(c, leg);
            node.Position = at + Vector3.Up * (0.35f * Mathf.Sin(leg * Mathf.Pi));
        }), 0f, 1f, 0.6).SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.InOut);
    }

    private void Slide(Node3D node, Vector3 to, double delay = 0)
    {
        float time = 0.22f + 0.07f * node.Position.DistanceTo(to) / Cell;
        var t = CreateTween();
        if (delay > 0) t.TweenInterval(delay);
        t.TweenProperty(node, "position", to, Math.Min(time, 0.5f)).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.InOut);
    }

    /// <summary>A blocked move: lunge part of the way toward the target and spring back.</summary>
    private void Bump(Node3D node, Vector3 toward)
    {
        var home = node.Position;
        var t = CreateTween();
        t.TweenProperty(node, "position", home.Lerp(toward, 0.45f), 0.2).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.Out);
        t.TweenCallback(Callable.From(() => Ring(toward, new Color(1f, 0.85f, 0.3f), 0.5f)));
        t.TweenProperty(node, "position", home, 0.3).SetTrans(Tween.TransitionType.Back).SetEase(Tween.EaseType.Out);
    }

    private void Die(Node3D node, double delay, Color ring)
    {
        var t = CreateTween();
        t.TweenInterval(delay);
        t.TweenCallback(Callable.From(() => Ring(node.Position, ring, 0.45f)));
        t.TweenProperty(node, "scale", new Vector3(1.25f, 0.2f, 1.25f), 0.28).SetTrans(Tween.TransitionType.Back).SetEase(Tween.EaseType.In);
        t.Parallel().TweenProperty(node, "position:y", -0.2f, 0.28);
        t.TweenCallback(Callable.From(node.QueueFree));
    }

    private void Rise(Node3D node)
    {
        node.Scale = new Vector3(0.01f, 0.01f, 0.01f);
        Ring(node.Position, new Color(0.7f, 1f, 0.75f), 0.6f);
        CreateTween().TweenProperty(node, "scale", Vector3.One, 0.45).SetTrans(Tween.TransitionType.Back).SetEase(Tween.EaseType.Out);
    }

    /// <summary>A promotion or evolution (a golden flash) or a disease's downgrade: the new model grows out of the old one.</summary>
    private void Evolve(Piece piece, PieceDef def, Color flash)
    {
        var old = _pieces[piece.Id];
        var t = CreateTween();
        t.TweenInterval(0.15);
        t.TweenCallback(Callable.From(() =>
        {
            Ring(old.Position, flash, 0.7f);
            var resolved = new PieceVisualResolver().Resolve(piece);
            var fresh = PieceVisualAssembler.Assemble(resolved);
            fresh.Position = old.Position;
            AddChild(fresh);
            _pieces[piece.Id] = fresh;
            old.QueueFree();
            fresh.Scale = new Vector3(0.6f, 0.6f, 0.6f);
            CreateTween().TweenProperty(fresh, "scale", Vector3.One, 0.4).SetTrans(Tween.TransitionType.Back).SetEase(Tween.EaseType.Out);
        }));
    }

    /// <summary>Frozen pieces stand in a block of ice; trapped ones in an iron cage; burning ones flicker with flames.</summary>
    private void SyncStatuses()
    {
        foreach (var p in _state.PiecesOnBoard())
        {
            if (!_pieces.TryGetValue(p.Id, out var node)) continue;
            bool armored = p.Abilities.Any(a => a.Def.Id == PieceVisualResolver.ArmoredId);
            if (node.GetMeta("armored", false).AsBool() != armored) node = Rearm(p, node, armored);
            SetStatus(node, "Ice", p.Abilities.Any(a => a.Def.Id == "frozen"), MakeIce);
            SetStatus(node, "Trap", p.Abilities.Any(a => a.Def.Id == "trapped"), MakeCage);
            SetStatus(node, "Fire", p.Abilities.Any(a => a.Def.Id == "on-fire"), MakeFlames);
            var disease = p.Abilities.Select(a => a.Def).OfType<DiseaseAbility>().FirstOrDefault();
            SetStatus(node, "Sick", disease != null, () => MakeSickCloud(DiseaseColor(disease)));
        }
    }

    private static readonly Color Steel = new(0.8f, 0.85f, 0.95f);

    /// <summary>An Armored piece is its usual model forged in metal; when the armour breaks it jolts back to its
    /// normal finish with a steel-grey ring.</summary>
    private Node3D Rearm(Piece piece, Node3D old, bool armored)
    {
        var fresh = PieceVisualAssembler.Assemble(new PieceVisualResolver().Resolve(piece));
        fresh.Position = old.Position;
        AddChild(fresh);
        _pieces[piece.Id] = fresh;
        old.QueueFree();
        if (!armored)
        {
            Ring(fresh.Position, Steel, 0.6f);
            fresh.Scale = new Vector3(1.2f, 0.8f, 1.2f);
            CreateTween().TweenProperty(fresh, "scale", Vector3.One, 0.4).SetTrans(Tween.TransitionType.Elastic).SetEase(Tween.EaseType.Out);
        }
        return fresh;
    }

    private void SetStatus(Node3D node, string name, bool on, Func<Node3D> make)
    {
        var existing = node.GetNodeOrNull<Node3D>(name);
        if (on && existing == null)
        {
            var fx = make();
            fx.Name = name;
            node.AddChild(fx);
            fx.Scale = new Vector3(0.01f, 0.01f, 0.01f);
            CreateTween().TweenProperty(fx, "scale", Vector3.One, 0.35).SetTrans(Tween.TransitionType.Back).SetEase(Tween.EaseType.Out);
        }
        else if (!on && existing != null) existing.QueueFree();
    }

    private Node3D MakeIce() => new MeshInstance3D
    {
        Mesh = new BoxMesh { Size = new Vector3(1.0f, 1.9f, 1.0f) },
        Position = new Vector3(0, 0.95f, 0),
        RotationDegrees = new Vector3(0, 12, 0),
        MaterialOverride = Translucent(Ice, 0.25f),
        CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
    };

    /// <summary>A cage of iron bars round the piece, with a band at the top and bottom.</summary>
    private static Node3D MakeCage()
    {
        var cage = new Node3D();
        var iron = new StandardMaterial3D { AlbedoColor = new Color(0.28f, 0.27f, 0.26f), Metallic = 0.7f, Roughness = 0.45f };
        const int bars = 8;
        for (int i = 0; i < bars; i++)
        {
            float a = i * Mathf.Tau / bars;
            cage.AddChild(new MeshInstance3D
            {
                Mesh = new BoxMesh { Size = new Vector3(0.06f, 1.75f, 0.06f) },
                Position = new Vector3(Mathf.Cos(a) * 0.46f, 0.9f, Mathf.Sin(a) * 0.46f),
                MaterialOverride = iron,
            });
        }
        foreach (float y in new[] { 0.06f, 1.75f })
            cage.AddChild(new MeshInstance3D
            {
                Mesh = new TorusMesh { InnerRadius = 0.42f, OuterRadius = 0.52f, Rings = 16, RingSegments = 6 },
                Position = new Vector3(0, y, 0),
                MaterialOverride = iron,
            });
        return cage;
    }

    private Node3D MakeFlames()
    {
        var flames = new Node3D();
        for (int i = 0; i < 5; i++)
        {
            float a = i * Mathf.Tau / 5;
            var flame = new MeshInstance3D
            {
                Mesh = new CylinderMesh { TopRadius = 0, BottomRadius = 0.16f, Height = 0.55f },
                Position = new Vector3(Mathf.Cos(a) * 0.38f, 0.3f, Mathf.Sin(a) * 0.38f),
                MaterialOverride = Translucent(Flame, 2.2f),
                CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            };
            flames.AddChild(flame);
            var t = flame.CreateTween().SetLoops();
            t.TweenProperty(flame, "scale", new Vector3(1, 1.5f + 0.1f * i, 1), 0.18 + 0.03 * i).SetTrans(Tween.TransitionType.Sine);
            t.TweenProperty(flame, "scale", new Vector3(1, 0.8f, 1), 0.2 + 0.02 * i).SetTrans(Tween.TransitionType.Sine);
        }
        return flames;
    }

    /// <summary>A diseased piece: a ring of little bubbles bobbing around it in the disease's colour.</summary>
    private Node3D MakeSickCloud(Color color)
    {
        var cloud = new Node3D();
        var spin = cloud.CreateTween().SetLoops();
        spin.TweenProperty(cloud, "rotation:y", Mathf.Tau, 4.0).From(0f);
        for (int i = 0; i < 7; i++)
        {
            float a = i * Mathf.Tau / 7;
            float y = 0.35f + 0.22f * (i % 3);
            var bubble = new MeshInstance3D
            {
                Mesh = new SphereMesh { Radius = 0.09f + 0.03f * (i % 2), Height = 0.18f + 0.06f * (i % 2) },
                Position = new Vector3(Mathf.Cos(a) * 0.42f, y, Mathf.Sin(a) * 0.42f),
                MaterialOverride = Translucent(new Color(color, 0.9f), 0.35f),
                CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            };
            cloud.AddChild(bubble);
            var bob = bubble.CreateTween().SetLoops();
            bob.TweenProperty(bubble, "position:y", y + 0.25f, 0.5 + 0.07 * i).SetTrans(Tween.TransitionType.Sine);
            bob.TweenProperty(bubble, "position:y", y, 0.5 + 0.07 * i).SetTrans(Tween.TransitionType.Sine);
        }
        return cloud;
    }

    // ------------------------------------------------------------------ effects

    /// <summary>A disease spreading: a puff of spores drifts from the carrier to the newly infected piece.</summary>
    private void Spores(Vector3 from, Vector3 to, Color color)
    {
        for (int i = 0; i < 4; i++)
        {
            var spore = new MeshInstance3D
            {
                Mesh = new SphereMesh { Radius = 0.1f, Height = 0.2f },
                Position = from + Vector3.Up * 0.8f,
                MaterialOverride = Translucent(new Color(color, 0.9f), 2.2f),
                CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            };
            AddChild(spore);
            var side = new Vector3(0.12f * (i - 1.5f), 0.35f + 0.08f * i, 0);
            var t = CreateTween();
            t.TweenInterval(0.06 * i);
            t.TweenProperty(spore, "position", (from + to) / 2 + Vector3.Up * 1.1f + side, 0.25).SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.Out);
            t.TweenProperty(spore, "position", to + Vector3.Up * 0.6f, 0.25).SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.In);
            t.TweenCallback(Callable.From(() => Ring(to, color, 0.4f)));
            t.TweenCallback(Callable.From(spore.QueueFree));
        }
    }

    private void Ring(Vector3 at, Color color, float seconds)
    {
        var ring = new MeshInstance3D
        {
            Mesh = new TorusMesh { InnerRadius = 0.42f, OuterRadius = 0.56f },
            Position = at + Vector3.Up * 0.06f,
            MaterialOverride = Translucent(color, 1.6f),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        };
        AddChild(ring);
        var t = CreateTween();
        t.TweenProperty(ring, "scale", new Vector3(1.6f, 1, 1.6f), seconds).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.Out);
        t.Parallel().TweenProperty(ring, "transparency", 1f, seconds);
        t.TweenCallback(Callable.From(ring.QueueFree));
    }

    private static readonly Color NetColor = new(0.55f, 0.9f, 0.95f);

    /// <summary>A piece of <paramref name="side"/> carrying a spell generator, or null.</summary>
    private Piece? Generator(Side side)
        => _state.PiecesOnBoard(side).FirstOrDefault(p => p.Abilities.Any(a => a.Def is SpellGeneratorAbility));

    /// <summary>Throw Net: a spinning mesh disc arcs from the thrower to the target, then spreads over it.</summary>
    private void Net(Vector3 from, Vector3 to)
    {
        var net = new MeshInstance3D
        {
            Mesh = new TorusMesh { InnerRadius = 0.3f, OuterRadius = 0.42f, Rings = 16, RingSegments = 6 },
            Position = from + Vector3.Up * 1.0f,
            Scale = Vector3.One * 0.5f,
            MaterialOverride = Translucent(NetColor, 2.2f),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        };
        AddChild(net);
        var top = (from + to) / 2 + Vector3.Up * 2.2f;
        var t = CreateTween();
        t.TweenMethod(Callable.From<float>(k =>
        {
            var a = from.Lerp(top, k); var b = top.Lerp(to + Vector3.Up * 0.9f, k);
            net.Position = a.Lerp(b, k);
            net.Rotation = new Vector3(0, k * Mathf.Tau * 1.5f, 0);
        }), 0f, 1f, 0.45);
        t.TweenProperty(net, "scale", new Vector3(1.5f, 1f, 1.5f), 0.2).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.Out);
        t.Parallel().TweenProperty(net, "position:y", to.Y + 0.25f, 0.2);
        t.TweenProperty(net, "transparency", 1f, 0.15);
        t.TweenCallback(Callable.From(() => Ring(to, NetColor, 0.4f)));
        t.TweenCallback(Callable.From(net.QueueFree));
    }

    /// <summary>A ranged shot: a bright streak from the shooter to its target.</summary>
    private void Tracer(Vector3 from, Vector3 to)
    {
        from += Vector3.Up * 1.0f; to += Vector3.Up * 0.7f;
        var bolt = new MeshInstance3D
        {
            Mesh = new SphereMesh { Radius = 0.14f, Height = 0.28f },
            Position = from,
            MaterialOverride = Translucent(new Color(1f, 0.95f, 0.6f, 1f), 4f),
        };
        AddChild(bolt);
        var t = CreateTween();
        t.TweenProperty(bolt, "position", to, 0.28).SetTrans(Tween.TransitionType.Linear);
        t.TweenCallback(Callable.From(bolt.QueueFree));
    }

    /// <summary>An Infected piece's gas: puffs roll out from where it was taken over the 3x3 around it, hang, then thin out.</summary>
    private void GasCloud(int square, Color color)
    {
        int cx = _state.FileOf(square), cy = _state.RankOf(square);
        var from = Center(square) + Vector3.Up * 0.3f;
        int i = 0;
        for (int y = cy - 1; y <= cy + 1; y++)
            for (int x = cx - 1; x <= cx + 1; x++, i++)
            {
                if (!_state.InBounds(x, y)) continue;
                var puff = new MeshInstance3D
                {
                    Mesh = new SphereMesh { Radius = 0.5f, Height = 0.7f },
                    Position = from,
                    Scale = Vector3.One * 0.2f,
                    MaterialOverride = Translucent(new Color(color.Lerp(new Color(0.5f, 0.8f, 0.2f), 0.5f), 0.55f), 0.6f),
                    Transparency = 0.1f,
                    CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
                };
                AddChild(puff);
                var to = Center(_state.Sq(x, y)) + Vector3.Up * (0.35f + 0.08f * (i % 3));
                var t = CreateTween();
                t.TweenProperty(puff, "position", to, 0.45).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.Out);
                t.Parallel().TweenProperty(puff, "scale", Vector3.One * Cell * (1.05f + 0.1f * (i % 2)), 0.45).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.Out);
                t.TweenProperty(puff, "position:y", to.Y + 0.25f, 0.8).SetTrans(Tween.TransitionType.Sine);
                t.Parallel().TweenProperty(puff, "transparency", 1f, 0.8).SetDelay(0.2);
                t.TweenCallback(Callable.From(puff.QueueFree));
            }
    }

    /// <summary>
    /// The forge's hammer: a smith's hammer swings up over each struck square, hangs, and slams down; sparks and a hot ring
    /// burst off the blow. Returns at the moment of impact, so whatever it crushed dies then; the hammer lifts away after.
    /// </summary>
    private async Task Hammer(IReadOnlyList<int> squares)
    {
        var iron = new StandardMaterial3D { AlbedoColor = new Color("2e2b29"), Metallic = 0.7f, Roughness = 0.45f };
        var wood = new StandardMaterial3D { AlbedoColor = new Color("6a4628"), Roughness = 0.8f };
        var hammers = new List<Node3D>();
        foreach (int sq in squares)
        {
            // Head across the square, handle running back toward the far (smith's) side; pivoting at the handle's end.
            var pivot = new Node3D { Position = Center(sq) + new Vector3(0, 0.55f, -2.6f) };
            var arm = new Node3D();
            pivot.AddChild(arm);
            arm.AddChild(new MeshInstance3D { Mesh = new BoxMesh { Size = new Vector3(0.16f, 0.16f, 2.5f) }, Position = new Vector3(0, 0, 1.25f), MaterialOverride = wood });
            arm.AddChild(new MeshInstance3D { Mesh = new BoxMesh { Size = new Vector3(0.95f, 0.55f, 0.55f) }, Position = new Vector3(0, 0, 2.6f), MaterialOverride = iron });
            arm.RotationDegrees = new Vector3(-75, 0, 0);
            AddChild(pivot);
            hammers.Add(pivot);
            var t = CreateTween();
            t.TweenProperty(arm, "rotation_degrees:x", -95f, 0.45).SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.Out);
            t.TweenInterval(0.15);
            t.TweenProperty(arm, "rotation_degrees:x", 8f, 0.1).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.In);
        }
        await Wait(0.7);
        foreach (int sq in squares)
        {
            Ring(Center(sq), Flame, 0.5f);
            Ring(Center(sq), new Color(1f, 0.85f, 0.5f), 0.3f);
            for (int i = 0; i < 14; i++)
            {
                float a = i * Mathf.Tau / 14 + (float)GD.RandRange(-0.2, 0.2);
                var spark = new MeshInstance3D
                {
                    Mesh = new SphereMesh { Radius = 0.06f, Height = 0.12f, RadialSegments = 6, Rings = 3 },
                    Position = Center(sq) + Vector3.Up * 0.2f,
                    MaterialOverride = Translucent(new Color(1f, 0.6f, 0.15f, 1f), 3f),
                    CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
                };
                AddChild(spark);
                var to = Center(sq) + new Vector3(Mathf.Cos(a), 0, Mathf.Sin(a)) * (float)GD.RandRange(0.7, 1.5) + Vector3.Up * 0.05f;
                var peak = Vector3.Up * (float)GD.RandRange(0.4, 0.9);
                var from = spark.Position;
                var t = CreateTween();
                t.TweenMethod(Callable.From<float>(k => spark.Position = from.Lerp(to, k) + peak * 4 * k * (1 - k)), 0f, 1f, GD.RandRange(0.3, 0.5));
                t.TweenCallback(Callable.From(spark.QueueFree));
            }
        }
        foreach (var pivot in hammers)
        {
            var arm = pivot.GetChild<Node3D>(0);
            var t = CreateTween();
            t.TweenInterval(0.45);
            t.TweenProperty(arm, "rotation_degrees:x", -70f, 0.35).SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.InOut);
            t.Parallel().TweenProperty(pivot, "scale", Vector3.One * 0.01f, 0.35).SetDelay(0.15);
            t.TweenCallback(Callable.From(pivot.QueueFree));
        }
    }

    private void Blast(Vector3 at)
    {
        var ball = new MeshInstance3D
        {
            Mesh = new SphereMesh { Radius = 0.5f, Height = 1f },
            Position = at + Vector3.Up * 0.4f,
            Scale = new Vector3(0.2f, 0.2f, 0.2f),
            MaterialOverride = Translucent(new Color(1f, 0.38f, 0.04f, 0.85f), 1.3f),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        };
        AddChild(ball);
        var t = CreateTween();
        t.TweenProperty(ball, "scale", Vector3.One * 3.4f * Cell / 1.45f, 0.35).SetTrans(Tween.TransitionType.Expo).SetEase(Tween.EaseType.Out);
        t.Parallel().TweenProperty(ball, "transparency", 1f, 0.55);
        t.TweenCallback(Callable.From(ball.QueueFree));
    }

    /// <summary>"+3 s" rising from the clock line.</summary>
    private void Floater(Side side, int deltaMs)
    {
        var label = MakeLabel($"{(side == Side.White ? "White" : "Black")} {(deltaMs >= 0 ? "+" : "")}{deltaMs / 1000.0:0.#} s", 34, new Color("9dff9d"));
        var at = _demo.ShowClocks ? _clocks.GlobalPosition + new Vector2(_clocks.Size.X + 24, -6) : new Vector2(40, 200);
        label.Position = at;
        _hud.AddChild(label);
        var t = label.CreateTween();
        t.TweenProperty(label, "position:y", at.Y - 46, 1.1).SetTrans(Tween.TransitionType.Quad).SetEase(Tween.EaseType.Out);
        t.Parallel().TweenProperty(label, "modulate:a", 0f, 1.1).SetDelay(0.4);
        t.TweenCallback(Callable.From(label.QueueFree));
    }

    private async Task ShowTargets(int from, double seconds)
    {
        var moves = new List<Move>();
        MoveGenerator.GenerateLegal(_state, moves);
        var mine = moves.Where(m => m.From == from && m.To >= 0).ToList();
        foreach (var m in mine)
        {
            bool takes = _state.PieceAt(m.To) is { } target && target.Side != _state.PieceAt(from)!.Side;
            AddMarker(Center(m.To), takes ? new Color(1f, 0.3f, 0.25f, 0.8f) : new Color(0.35f, 1f, 0.45f, 0.65f), takes);
        }
        AddMarker(Center(from), mine.Count == 0 ? new Color(1f, 0.25f, 0.2f, 0.85f) : new Color(1f, 0.9f, 0.4f, 0.7f), ring: true);
        await Wait(seconds);
        foreach (var marker in _markers) marker.QueueFree();
        _markers.Clear();
    }

    private void AddMarker(Vector3 at, Color color, bool ring)
    {
        var marker = new MeshInstance3D
        {
            Mesh = ring ? new TorusMesh { InnerRadius = 0.5f, OuterRadius = 0.62f } : new CylinderMesh { TopRadius = 0.2f, BottomRadius = 0.2f, Height = 0.03f },
            Position = at + Vector3.Up * 0.04f,
            MaterialOverride = Translucent(color, 1.2f),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        };
        AddChild(marker);
        _markers.Add(marker);
    }

    // ------------------------------------------------------------------ tiles

    private void SyncTiles(bool animate)
    {
        var beer = new Godot.Collections.Dictionary();
        for (int sq = 0; sq < _state.Area; sq++)
        {
            string id = _state.TileAt(sq).Def.Id;
            if (id == "slippery") beer[sq] = Center(sq);
            string shown = _tiles.TryGetValue(sq, out var entry) ? entry.Id : "standard";
            if (shown == id) continue;
            if (entry.Node != null)
            {
                var old = entry.Node;
                var t = CreateTween();
                t.TweenProperty(old, "scale", new Vector3(1, 0.01f, 1), animate ? 0.3 : 0.01);
                t.TweenCallback(Callable.From(old.QueueFree));
                _tiles.Remove(sq);
            }
            var node = MakeTile(id);
            if (node == null) continue;
            node.Position = Center(sq);
            AddChild(node);
            _tiles[sq] = (id, node);
            if (animate)
            {
                node.Scale = new Vector3(1, 0.01f, 1);
                CreateTween().TweenProperty(node, "scale", Vector3.One, 0.4).SetTrans(Tween.TransitionType.Back).SetEase(Tween.EaseType.Out);
            }
        }
        if (beer.Count > 0 || _beer != null) Beer().Call("sync", beer, animate);
    }

    private Node3D? MakeTile(string id) => id switch
    {
        "wall" => MakeWall(),
        "guardian" => Plate(new Color(1f, 0.82f, 0.25f, 0.5f), 0.9f, new Color(1f, 0.82f, 0.25f, 0.9f)),
        "fog" => MakeFog(),
        "fire" => Plate(new Color(1f, 0.35f, 0.05f, 0.62f), 1.6f, Flame),
        "red-hot" => MakeRedHot(),
        "freeze" => Plate(new Color(0.55f, 0.85f, 1f, 0.6f), 0.7f, new Color(0.85f, 0.97f, 1f, 0.9f)),
        "tomb" => MakeTomb(),
        "coin" => MakeCoin(),
        _ => null,
    };

    private Node3D Plate(Color fill, float emission, Color rim)
    {
        var plate = new Node3D();
        plate.AddChild(new MeshInstance3D
        {
            Mesh = new BoxMesh { Size = new Vector3(Cell * 0.92f, 0.05f, Cell * 0.92f) },
            Position = new Vector3(0, 0.03f, 0),
            MaterialOverride = Translucent(fill, emission),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        });
        plate.AddChild(new MeshInstance3D
        {
            Mesh = new TorusMesh { InnerRadius = 0.5f, OuterRadius = 0.58f },
            Position = new Vector3(0, 0.07f, 0),
            MaterialOverride = Translucent(rim, emission + 0.5f),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        });
        return plate;
    }

    /// <summary>A square of metal at red heat: an orange-red glowing slab with a yellow-hot core, throbbing.</summary>
    private Node3D MakeRedHot()
    {
        var hot = new Node3D();
        var slab = new MeshInstance3D
        {
            Mesh = new BoxMesh { Size = new Vector3(Cell * 0.96f, 0.04f, Cell * 0.96f) },
            Position = new Vector3(0, 0.025f, 0),
            MaterialOverride = Translucent(new Color(0.9f, 0.14f, 0.03f, 0.9f), 1.1f),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        };
        hot.AddChild(slab);
        var core = new MeshInstance3D
        {
            Mesh = new BoxMesh { Size = new Vector3(Cell * 0.55f, 0.045f, Cell * 0.55f) },
            Position = new Vector3(0, 0.03f, 0),
            MaterialOverride = Translucent(new Color(1f, 0.42f, 0.08f, 0.85f), 1.3f),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        };
        hot.AddChild(core);
        var light = new OmniLight3D { LightColor = new Color(1f, 0.3f, 0.08f), LightEnergy = 1.0f, OmniRange = Cell * 1.6f, Position = new Vector3(0, 0.6f, 0) };
        hot.AddChild(light);
        var t = hot.CreateTween().SetLoops();
        t.TweenProperty(light, "light_energy", 1.5f, 0.5).SetTrans(Tween.TransitionType.Sine);
        t.Parallel().TweenProperty(core, "scale", new Vector3(1.25f, 1, 1.25f), 0.5).SetTrans(Tween.TransitionType.Sine);
        t.TweenProperty(light, "light_energy", 0.8f, 0.5).SetTrans(Tween.TransitionType.Sine);
        t.Parallel().TweenProperty(core, "scale", Vector3.One, 0.5).SetTrans(Tween.TransitionType.Sine);
        return hot;
    }

    private Node3D MakeWall()
    {
        var stone = new StandardMaterial3D { AlbedoColor = new Color("6b6157"), Roughness = 0.95f };
        var wall = new Node3D();
        for (int layer = 0; layer < 3; layer++)
            for (int i = 0; i < 2; i++)
                wall.AddChild(new MeshInstance3D
                {
                    Mesh = new BoxMesh { Size = new Vector3(0.62f, 0.3f, 1.25f) },
                    Position = new Vector3((layer % 2 == 0 ? -0.32f : -0.22f) + i * 0.64f, 0.16f + layer * 0.31f, 0),
                    RotationDegrees = new Vector3(0, (layer * 7 + i * 3) % 5 - 2, 0),
                    MaterialOverride = stone,
                });
        return wall;
    }

    private Node3D MakeFog()
    {
        var fog = new Node3D();
        var mat = Translucent(new Color(0.88f, 0.92f, 1f, 0.38f), 0.2f);
        for (int i = 0; i < 6; i++)
        {
            float a = i * Mathf.Tau / 6;
            var puff = new MeshInstance3D
            {
                Mesh = new SphereMesh { Radius = 0.42f, Height = 0.6f },
                Position = new Vector3(Mathf.Cos(a) * 0.32f, 0.3f + (i % 2) * 0.25f, Mathf.Sin(a) * 0.32f),
                MaterialOverride = mat,
                CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            };
            fog.AddChild(puff);
            var t = puff.CreateTween().SetLoops();
            t.TweenProperty(puff, "position:y", puff.Position.Y + 0.12f, 1.1 + 0.15 * i).SetTrans(Tween.TransitionType.Sine);
            t.TweenProperty(puff, "position:y", puff.Position.Y, 1.1 + 0.15 * i).SetTrans(Tween.TransitionType.Sine);
        }
        return fog;
    }

    private Node3D MakeTomb()
    {
        var stone = new StandardMaterial3D { AlbedoColor = new Color("8d8d93"), Roughness = 0.9f };
        var tomb = new Node3D();
        tomb.AddChild(new MeshInstance3D { Mesh = new BoxMesh { Size = new Vector3(1.0f, 0.12f, 1.15f) }, Position = new Vector3(0, 0.06f, 0), MaterialOverride = stone });
        tomb.AddChild(new MeshInstance3D { Mesh = new BoxMesh { Size = new Vector3(0.7f, 0.85f, 0.16f) }, Position = new Vector3(0, 0.5f, -0.42f), MaterialOverride = stone });
        tomb.AddChild(new MeshInstance3D { Mesh = new CylinderMesh { TopRadius = 0.35f, BottomRadius = 0.35f, Height = 0.16f }, Position = new Vector3(0, 0.92f, -0.42f), RotationDegrees = new Vector3(90, 0, 0), MaterialOverride = stone });
        return tomb;
    }

    private Node3D MakeCoin()
    {
        var silver = new StandardMaterial3D
        {
            AlbedoColor = new Color("e4e7ea"), Metallic = 0.85f, Roughness = 0.25f,
            EmissionEnabled = true, Emission = new Color("dfe6ec"), EmissionEnergyMultiplier = 0.9f,
        };
        var coin = new Node3D();
        coin.AddChild(new MeshInstance3D
        {
            Mesh = new CylinderMesh { TopRadius = Cell * 0.34f, BottomRadius = Cell * 0.34f, Height = 0.08f, RadialSegments = 32 },
            Position = new Vector3(0, 0.03f, 0),
            MaterialOverride = silver,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        });
        coin.AddChild(new MeshInstance3D
        {
            Mesh = new CylinderMesh { TopRadius = Cell * 0.25f, BottomRadius = Cell * 0.25f, Height = 0.09f, RadialSegments = 32 },
            Position = new Vector3(0, 0.03f, 0),
            MaterialOverride = new StandardMaterial3D { AlbedoColor = new Color("aab1b6"), Metallic = 0.85f, Roughness = 0.4f, EmissionEnabled = true, Emission = new Color("aab1b6"), EmissionEnergyMultiplier = 0.5f },
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        });
        return coin;
    }

    private Node3D Beer()
    {
        if (_beer != null) return _beer;
        _beer = (Node3D)GD.Load<GDScript>("res://common/beer_spill.gd").New().AsGodotObject();
        _beer.Set("square_size", Cell);
        _beer.Set("lift", 0.005f);
        AddChild(_beer);
        return _beer;
    }

    // ------------------------------------------------------------------ HUD

    private void UpdateHud()
    {
        _turn.Text = $"Turn {_state.Ply + 1} · {(_state.SideToMove == Side.White ? "White" : "Black")} to move";
        bool spells = _state.PiecesOnBoard().Any(p => p.Abilities.Any(a => a.Def is SpellGeneratorAbility))
            || _state.Spell(Side.White) != null || _state.Spell(Side.Black) != null;
        _spells.Visible = spells;
        _spells.Text = $"Banked spell · White: {_state.Spell(Side.White)?.Name ?? "none"} · Black: {_state.Spell(Side.Black)?.Name ?? "none"}";
        _clocks.Text = $"Clock bonus · White {_state.ClockMs(Side.White) / 1000.0:+0.#;-0.#;0} s · Black {_state.ClockMs(Side.Black) / 1000.0:+0.#;-0.#;0} s";
        foreach (var p in _state.PiecesOnBoard())
        {
            string text = string.Join("  ", p.Abilities.Select(a =>
                a.VarCount > 0 && a.Var(0) != 0 ? $"{a.Def.Name} {a.Var(0)}" : a.Def.Name));
            if (!_badges.TryGetValue(p.Id, out var badge))
            {
                badge = MakeLabel("", 21, Colors.White);
                _hud.AddChild(badge);
                _badges[p.Id] = badge;
            }
            badge.Text = text;
            var color = p.Abilities.Count > 0 ? BoardView.BadgeColor(p.Abilities[0].Def.Id).Lightened(0.45f) : Colors.White;
            badge.AddThemeColorOverride("font_color", color);
        }
        foreach (int id in _badges.Keys.Where(id => !_pieces.ContainsKey(id) || _state.PiecesOnBoard().All(p => p.Id != id)).ToArray())
        {
            _badges[id].QueueFree();
            _badges.Remove(id);
        }
        for (int sq = 0; sq < _state.Area; sq++)
        {
            var def = _state.TileAt(sq).Def;
            bool labelled = !def.IsDefault && def.Id is not ("wall" or "slippery");
            if (labelled && !_tileLabels.ContainsKey(sq))
            {
                var label = MakeLabel(def.Name, 19, new Color("e8f0ff"));
                _hud.AddChild(label);
                _tileLabels[sq] = label;
            }
            else if (!labelled && _tileLabels.Remove(sq, out var gone)) gone.QueueFree();
            if (labelled) _tileLabels[sq].Text = def.Name;
        }
    }

    /// <summary>Keeps the badges over their pieces and the tile names at the front edge of their squares.</summary>
    private void PlaceLabels()
    {
        if (_hud == null || !_hud.IsInsideTree()) return;
        var scale = _hud.Size / GetViewport().GetVisibleRect().Size;
        foreach (var (id, badge) in _badges)
        {
            if (!_pieces.TryGetValue(id, out var node) || !IsInstanceValid(node)) { badge.Visible = false; continue; }
            var at = _camera.UnprojectPosition(node.Position + Vector3.Up * 2.1f) * scale;
            badge.Visible = badge.Text.Length > 0;
            badge.Position = at - new Vector2(badge.Size.X / 2, badge.Size.Y);
        }
        foreach (var (sq, label) in _tileLabels)
        {
            var at = _camera.UnprojectPosition(Center(sq) + new Vector3(0, 0, Cell * 0.42f)) * scale;
            label.Position = at - new Vector2(label.Size.X / 2, 0);
        }
    }

    // ------------------------------------------------------------------ helpers

    private Vector3 Center(int sq) => new(
        (_state.FileOf(sq) - (_state.Width - 1) * 0.5f) * Cell, 0,
        ((_state.Height - 1) * 0.5f - _state.RankOf(sq)) * Cell);

    private static Label MakeLabel(string text, int size, Color color)
    {
        var label = new Label { Text = text, MouseFilter = Control.MouseFilterEnum.Ignore };
        label.AddThemeFontSizeOverride("font_size", size);
        label.AddThemeColorOverride("font_color", color);
        label.AddThemeColorOverride("font_outline_color", new Color(0, 0, 0, 0.9f));
        label.AddThemeConstantOverride("outline_size", 7);
        return label;
    }

    private static StandardMaterial3D Translucent(Color color, float emission) => new()
    {
        AlbedoColor = color,
        Transparency = BaseMaterial3D.TransparencyEnum.Alpha,
        Roughness = 0.2f,
        EmissionEnabled = emission > 0,
        Emission = new Color(color.R, color.G, color.B),
        EmissionEnergyMultiplier = emission,
    };


    private SignalAwaiter Wait(double seconds) => ToSignal(GetTree().CreateTimer(seconds), SceneTreeTimer.SignalName.Timeout);
}
