# CLAUDE.md

## Demos

Every feature that can be shown visually gets a demo, saved automatically to the user's demos folder as part of finishing the task, without being asked.

### One-time setup (per user, per clone)

The folder lives in git config, which every worktree of the clone shares and which is never committed:

```sh
git config --get godotchess.demosDir             # read it
git config godotchess.demosDir "<absolute path>" # set it
```

If it is unset (the SessionStart hook in `.claude/settings.json` says `DEMOS NOT CONFIGURED`), ask the user once, with AskUserQuestion, before starting their next task. Suggest a folder outside the repo, such as `~/Desktop/godot_chess_demos`. Create the folder and save the answer. Never ask again once it is set.

### What gets a demo

| Kind of change | Demo | Saved to |
|---|---|---|
| New or changed piece ability, relic or consumable | GIF of it triggering in play | `<demosDir>/abilities/<id>.gif` (relics and consumables: `relics/`, `consumables/`) |
| New or changed board effect or tile | GIF of it firing on a board | `<demosDir>/board-effects/<id>.gif`, `<demosDir>/tiles/<id>.gif` |
| New or changed asset (piece style, board, prop, texture, model, shader look) | PNG still | `<demosDir>/assets/<name>.png` |
| New or changed scene or place | PNG play-view still | `<demosDir>/scenes/<name>.png` |
| Anything else visible (UI, menus, map, VFX) | PNG, or GIF if it moves | `<demosDir>/other/<name>.png` or `.gif` |

Engine-only work with no visible result (AI, serialization, refactors, tests) gets no demo. When a feature changes, overwrite its demo so the folder always shows the current state. Tell the user the full path of each demo you saved.

### How to make one

- **GIFs of abilities, relics, consumables, tiles and board effects**: add a `DemoScenario` to `experiments/demos/DemoScenarios.cs`. Give it a small position (6x6 FEN), its setup, and a script of moves with captions. `experiments/demos/ContentDemo.tscn` plays it with the real engine and animates the trace: moves, captures, shots, blasts, spawns, promotions, tiles, statuses and clocks. `DemoScenarioTests` checks that every script stays legal. Then render it:
  ```sh
  tools/demos/render_demos.sh <id>   # no ids = all of them
  ```
  An effect that needs its own look (like the tidal wave) gets a hand-made demo scene under `experiments/<feature>/` that quits when it's done. Add it to the `pairs+=` lines in `render_demos.sh`. Keep GIFs to a few seconds and under 10 MB.
- **Stills of assets, scenes and menus**: `tools/demos/render_stills.sh` renders them all. For one scene's play view: `<godot> --path . --resolution 1600x900 --script res://experiments/board/capture_play.gd -- <scene.tscn> <out.png> [style]`. For any other scene: `--script res://tools/demos/capture_scene.gd -- <scene.tscn> <out.png> [frames]`. Add new assets and places to `render_stills.sh`.

`<godot>` is the user's Godot 4 .NET console executable. If it isn't on PATH, check `git config --get godotchess.godot`; if that is unset too, ask the user once and save the answer there. Movie-writer renders aren't headless, and a covered or minimized window can freeze the frames. If that happens, rerun.
