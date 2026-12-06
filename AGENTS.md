# Encounter authoring

When adding or changing an encounter, preserve the shared run contract:

- For battle variants, configure `BattleParameters` and inherit `common/Encounter.tscn`.
  Override presentation hooks only; keep input, moves, undo, clock and leave wiring shared.
- For a new mechanic, implement and register `IEncounterHandler`; register its view in
  `RunHost` and add its definition to the run configuration. A non-battle view must submit
  its own commands, including leaving, rather than reuse `battle.resign` blindly.
- Submit every authoritative player action through `RunSession.Execute`. Notify the host
  of accepted commits for persistence. Never implement separate trace/replay logic in a scene.
- Keep all future-affecting mutable data in `RunState` / `EncounterState.Data` (`StatePayload`).
  Handlers and scene nodes must not own hidden gameplay state; handlers must tolerate fresh
  instances on replay/restore. Keep external side effects in presentation after commit.
- Use the supplied generation seed, `context.Random("stable-purpose", maximum)` for encounter
  draws, and the engine's seeded context for board effects. Use stable encounter IDs and
  purpose names. Visual randomness must not affect simulation; never use wall time or global
  randomness to choose gameplay outcomes. Battle AI uses deterministic work budgets.
- Reject invalid actions with `CommandRejectedException`. Mutate only the transaction's
  context; use `context.Complete` for completion. RunSession owns recording and rollback.
- Version handler rules and payload schemas deliberately when behavior/serialization changes;
  update simulation/content versions when needed. Do not silently reinterpret old traces.
- Add a scenario using `tests/RogueChess.Runs.Tests/EncounterContractHarness.cs` for each new
  mechanic (and representative battle variants). Cover accepted actions, rejected/no-op actions,
  active-encounter saves followed by more play, completion, and undo when supported. Include
  randomness and rejection after mutation when the mechanic has them. Add gameplay assertions
  too: deterministic behavior alone does not establish correct rules.
- Run `dotnet test tests/RogueChess.Runs.Tests/RogueChess.Runs.Tests.csproj`.

See [the harness examples](tests/RogueChess.Runs.Tests/EncounterContractTests.cs),
[scene authoring](docs/CONTENT_GUIDE.md#creating-encounter-scenes), and
[run architecture](docs/RUN_ARCHITECTURE.md). The run command trace is authoritative;
the engine's optional turn-resolution trace is derived diagnostic output.

Existing performance and demo requirements are in [CLAUDE.md](CLAUDE.md).
