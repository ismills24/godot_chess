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

- **GIFs**: add a scripted demo scene under `experiments/<feature>/` that plays the effect with the real engine. Use `experiments/tidal_wave/TidalWaveDemo.tscn` or `experiments/reinforcements/ReinforcementsDemo.tscn` as a model. Render its frames with Godot's movie writer into a scratch folder, then turn them into a GIF:
  ```sh
  dotnet build GodotChess.csproj
  <godot> --path . --resolution 1280x720 --fixed-fps 30 --write-movie <scratch>/f.png --quit-after <frames> res://experiments/<feature>/<Demo>.tscn
  python tools/demos/make_gif.py <scratch> <demosDir>/abilities/<id>.gif --width 480 --step 2
  ```
  Keep GIFs short (a few seconds) and under 10 MB.
- **Stills of a scene's play view**: `<godot> --path . --resolution 1600x900 --script res://experiments/board/capture_play.gd -- <scene.tscn> <out.png> [style]`.
- **Stills of an isolated asset**: use or add a preview scene (`experiments/wood_set/`, `experiments/shop/`, `assets/pieces/wood_hd/preview_wood_hd.gd`) and save the viewport to PNG.

`<godot>` is the user's Godot 4 .NET console executable. If it isn't on PATH, check `git config --get godotchess.godot`; if that is unset too, ask the user once and save the answer there. Movie-writer renders aren't headless, and a covered or minimized window can freeze the frames. If that happens, rerun.
