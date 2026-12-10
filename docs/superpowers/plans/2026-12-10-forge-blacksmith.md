# Forge Blacksmith Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A seated, box-built old blacksmith who plays you across the forge's anvil and reaches for his pieces.

**Architecture:** `experiments/forge/blacksmith.gd` copies the structure of `sewer/shady_guard.gd`
(extends `common/scene_kit.gd`; boxes queued per joint and material with `_part`, merged once by
`_merge`; pivots for hips/torso/head/shoulders/elbows/wrists; `_animate` poses them). `forge.gd`
seats him on the opponent stool and drives him the way `sewer/sewer.gd` drives the guard.

**Tech Stack:** Godot 4 GDScript; Compatibility renderer.

**Spec:** `docs/superpowers/specs/2026-12-10-forge-blacksmith-design.md`

## Global Constraints

- Built from boxes like the bartender/guard, merged to one mesh per (joint, material).
- Look: old, short, bald with a crown of white hair, thick white beard to the chest, black leather apron, brown shirt and trousers soiled by sweat (under arms, down chest), oil (sleeves, trousers) and heat (scorch near apron hem); rolled sleeves, bare forearms, heavy boots.
- Public API identical to ShadyGuard: `build(seat_height: float)`, `head_position() -> Vector3`, `look_at_target(target: Node3D)`, `nod()`, `settle()`, `reach(point: Vector3)`, `const REACH_SECONDS := 0.32`.
- Opponent stool seat ~0.80 m; the player's stool unchanged (0.55 m).
- `Forge.tscn` passes `tools/perf/check_budgets.py --strict`.
- Nothing is committed unless the user asks (standing rule); no commit steps.

## Review Focus

- The anvil block is ~1.2 m deep after ANVIL_WIDEN: a stool at 0.80 m would sit inside it. Expected: his stool stands clear of the block, his knees do not poke through anvil or block (seat distance computed from the block, Task 2).
- Window shapes other than 16:9 change the anvil's size at runtime (`_fit_anvil`): expected his stool and body re-place with it, never inside the block (Task 2 places him inside `_fit_anvil`).
- Far squares are out of arm's length: expected the reach still points the hand at the piece with a forward lean and never flips the arm behind him (Task 1 check asserts the hand moves toward the point).
- Reduced motion: expected him built and posed, motionless, no errors (`set_reduced_motion(true)` before any frame, Task 1 check).
- Short stature must still clear the board: expected his eyes above the board surface from the play shot (Task 2 still).

---

### Task 1: The blacksmith figure

**Files:**
- Create: `experiments/forge/blacksmith.gd`
- Create: `experiments/forge/check_blacksmith.gd` (headless SceneTree check)
- Demo: `demos/assets/forge-blacksmith.png`

**Interfaces:**
- Produces: `class blacksmith.gd extends "res://common/scene_kit.gd"` with the Global Constraints API. Local space: origin on the ground under his seat, facing +Z.

- [ ] **Step 1: Write the failing check** `check_blacksmith.gd` (extends SceneTree, `_init` → deferred `_go`, quits with exit code 1 on any failure, prints `BLACKSMITH OK` on success). It builds one at seat 0.80 with reduced motion on, then asserts:
  - mesh count: `find_children("*", "MeshInstance3D").size() <= 40`
  - short and seated: `0.80 + 0.45 < head_position().y < 0.80 + 0.70`
  - reach: record right wrist (`_wrists[0]`) global position, set `_reach_point = Vector3(0, 1.0, 1.0)`, `_reach = 1.0`, call `_animate()`; the wrist's distance to the point drops by at least 0.15 m and the wrist ends with z > its rest z.
  - look: `_look_target` set to a Node3D at (0, 1.3, 2), `_look = 1.0`, `_animate()`; head `rotation.x` is less than the study pose's.

- [ ] **Step 2: Run it, see it fail**
  Run: `"$G" --headless --path . --script res://experiments/forge/check_blacksmith.gd` (`G=$(git config --get godotchess.godot)`)
  Expected: error, `blacksmith.gd` not found.

- [ ] **Step 3: Write `blacksmith.gd`** from `shady_guard.gd`'s skeleton (keep `_part`, `_merge`, pivots, `_animate`, the API bodies; drop helm/cloak/tabard/scale/sword). Proportions short and stocky: torso pivot height 0.48 (guard 0.6), shoulders at 0.42 and 0.30 apart each side, chest boxes ~0.46 wide x 0.30 deep; thighs 0.36, shins to the ground from `seat_height`. Materials via `_paint`: shirt brown `6b4a2e`, trousers darker brown `4a3422`, apron black leather `1a1614` (roughness 0.6), skin `b08a72`, white hair/beard `d8d2c8`, boots `221a14`, sweat `4f3622`, oil `1c1916` (roughness 0.35), scorch `120d0b`. Parts: bald dome + white crown band round sides/back, bushy brows, broad nose, thick beard block (chin to mid-chest) with tufts, moustache; apron bib on the chest and skirt over the thighs, neck strap, waist ties; rolled-sleeve cuffs at the elbow, bare forearms and big hands. Grime as thin `_part` patches 0.002 m proud of the cloth. `_study_pitch` and rest arms tuned so his forearms rest toward the anvil. The idle chin-rub becomes a beard stroke.

- [ ] **Step 4: Run the check, see it pass**
  Expected: `BLACKSMITH OK`, exit 0.

- [ ] **Step 5: Close-up demo** — a throwaway SceneTree script in the scratchpad (not the repo) that adds the figure on a stool-height box in a small lit scene, frames him 3/4 from the front, saves `demos/assets/forge-blacksmith.png` at 1600x900. Look at it; fix proportions until he reads as old, short, bald with the white crown, bearded, black-aproned, grimy.

### Task 2: Seat him at the forge

**Files:**
- Modify: `experiments/forge/forge.gd` (`_fit_anvil`, encounter hooks)
- Demo: `demos/scenes/forge.png`, `demos/assets/forge-anvil-set.png`

**Interfaces:**
- Consumes: Task 1's API, `REACH_SECONDS`.

- [ ] **Step 1: Place stool and figure** — in `forge.gd` add `const SMITH_SEAT_HEIGHT := 0.80`. In `_fit_anvil`: the opponent stool's y scale gives a 0.80 m seat while x/z keep the player's stool scale (`SEAT_HEIGHT / HEIGHTS["stool"]`); its distance is `block half-depth + stool half-footprint + 0.03`, i.e. clear of the block. Create the blacksmith once in `_build_encounter` (`build(SMITH_SEAT_HEIGHT)`, `set_reduced_motion(_reduced_motion)`, added under `$Stage/World`), facing +Z (toward the board), and set his position to the stool's in `_fit_anvil`.
- [ ] **Step 2: Hooks** — `_before_move`: on enemy moves `reach(_board.to_global(_board.square_point(from)))` then await `REACH_SECONDS` (as sewer.gd). `_thinking_text`: `"The smith considers the board..."`. `_finish_encounter`: player `"You take the smith's king. He grunts, and goes back to his hammer."`, enemy `"The smith takes your king. He goes back to his hammer."`, timeout `"Your time is up. The forge goes cold."`, draw `"A draw. The smith wipes his brow."`.
- [ ] **Step 3: Verify** — play still with `capture_play.gd` to `demos/scenes/forge.png`: his head and beard show past the board's far edge, eyes above the board. A 3/4 side view (throwaway script, scratchpad) to `demos/assets/forge-anvil-set.png`: stool clear of the block, knees not through the anvil.
- [ ] **Step 4: Budgets** — `tools/perf/profile_all.sh experiments/forge/Forge.tscn | tail -2 | python tools/perf/check_budgets.py --strict` → `0 regression(s), 0 target miss(es)`.
- [ ] **Step 5:** Rerun Task 1's check (still `BLACKSMITH OK`); update `memory/forge-scene.md`.
