# TRELLIS briefs: inn, sewer and town gate

The scenes' **surfaces** already come from the Poly Haven pipeline (`common/surfaces.gd`,
`tools/scene_builders/download_surfaces.py`). What is left for the image-to-3D harness
(`tools/asset_harness/`, routine in `tools/asset_harness/skill/SKILL.md`) is the scenes'
hand-built **hero pieces** and **opponents**. TRELLIS.2 needs an NVIDIA/CUDA GPU, so these
run on the harness machine; packaging and integration can happen on any machine with Blender.

Order: the sewer and gate pieces first, then the inn's, then the opponents (starting with one
pilot).

## Common recipe (per asset)

1. **Reference image.** Generate it from the prompt below: one isolated object, centred, plain
   light-grey background, front three-quarter view, every part visible with margins,
   neutral studio light. Save it as `experiments/<scene>_props/<name>_reference.png`. Keep the
   prompt in a `provenance.md` next to it (see `experiments/chimney_corner/references/`).
2. `harness.py generate REFERENCE --seed 42`, then
   `harness.py export-official RAW.glb OUT --grid-size 512`.
3. Reduce to the budget below, texture and package it the way the rooftop props were
   (`experiments/chimney_corner/texture_corrected_props.py` and
   `package_corrected_props.py`): dense-normal transfer, foot-centred origin, embedded
   textures ≤ 1024, ≤ 2 materials, GLB < 1 MB if possible.
4. Put it in `<scene>/props/<name>.glb`, replace the boxes listed under **Replaces**, and check it
   from the seat and the play view (`experiments/board/capture_play.gd`).
5. `tools/perf/profile_all.sh <scene> | python tools/perf/check_budgets.py --strict`. The scene must
   still pass. Watch `texture_mb`: the sewer is at 87 MB and the gate at 96 MB, against a 96 MB target,
   so a new 1024 texture set has to be paid for elsewhere. If the budget is tight, a 512 albedo and
   512 normal map is enough for anything past the board.
6. Save the demo stills (CLAUDE.md, section Demos).

Budgets are from `docs/PERFORMANCE.md` section 7: large play-set prop ≤ 15K triangles,
opponent figure ≤ 20K.

## Step 1: sewer and town gate

### `sewer_portal`: the outfall's stone face
- **Replaces:** `sewer/sewer_world.gd` `_build_portal()`: the stone rows round the doorway,
  the solid block above, the lintel and coping, the voussoir ring and the two pilasters. **Keep:**
  the iron lattice gate, the dark recess behind it and the water stain. They stay boxes: thin
  bars are where TRELLIS does worst.
- **Size:** 4.6 m wide × 3.6 m tall × 0.9 m deep. The doorway is 1.24 m wide with a round arch
  springing at 1.55 m. Place it at `(0, ground_at(PORTAL), PORTAL - 0.4)`.
- **Budget:** 15K triangles, 1024 textures.
- **Prompt:** "A single isolated 3D asset reference: the stone face of an old Victorian sewer
  outfall built into a hillside. A flat wall of rough, mossy grey rubble stone, about 1.3 times
  as wide as tall, with a round-arched doorway in the lower middle (about a quarter of the wall's
  width), ringed by eleven dressed grey voussoirs with a slightly proud keystone, flanked by two
  flat dressed-stone pilasters. A heavy stone lintel course and a coping on top. Damp streaks
  and moss in the joints. The doorway is an empty dark opening: no gate, no bars. Front
  three-quarter view, upright, plain light-grey background, neutral studio light, generous
  margins. Readable medium-scale geometry, no fine filigree. No ground, no plants, no people,
  no text."

### `gate_cart_arch` and `gate_buttress`: the gatehouse front
- The gatehouse face is 8.4 m wide and 6.2 m tall, too big for one 512-grid generation to hold
  detail. Split it into two assets:
  - **`gate_cart_arch`:** the cart arch section, 3.5 m wide × 5.2 m tall × 1.0 m deep. The arch
    opening is 3.5 m wide and springs at 3.1 m, with 13 voussoirs. It replaces the wedge ring
    and the courses round `CART_ARCH` in `town_gate/town_gate_world.gd` `_build_gatehouse()`.
  - **`gate_buttress`:** one stepped buttress, used for each buttress in that function.
- The flat wall either side stays as textured boxes (Poly Haven `red_sandstone`).
- **Budget:** 15K triangles for the arch, 6K for the buttress, 1024 textures shared if possible.
- **Prompt (arch):** "A single isolated 3D asset reference: one bay of a medieval town
  gatehouse in weathered red sandstone ashlar, a wide round cart arch about as wide as the bay,
  thirteen dressed voussoirs with a proud keystone, square-cut blocks with fine mortar joints,
  slightly worn edges. Only this bay, a flat wall section above the arch, cut off cleanly at
  both sides and the top. The arch opening is empty. Front three-quarter view, upright,
  plain light-grey background, neutral studio light, generous margins. No street, no doors, no
  banners, no text."

## Step 3: the inn

### `inn_hearth`: the chimney breast
- **Replaces:** `inn/inn_world.gd` `_build_hearth()`: the pillars, breast, firebox, mantel
  beam and hearthstone, and `_brick_face`. **Keep:** the logs, embers, flames, sparks, smoke
  and the hearth light. They are animated or lit, and the code positions them.
- **Size:** 2.6 m wide × 3.7 m tall × 0.8 m deep. The opening is 1.2 × 1.05 m. Place it at
  `HEARTH_AT`.
- **Budget:** 15K triangles, 1024 textures, plus an emission mask for the firebox glow if needed.
- **Prompt:** "A single isolated 3D asset reference: the brick chimney breast of an old tavern
  fireplace. Dark sooty red brick, an open firebox about half the breast's width, a heavy dark
  oak mantel beam, a worn stone hearthstone in front, soot blackening above the opening. The
  firebox is empty: no fire, no logs. Front three-quarter view, upright, plain light-grey
  background, neutral studio light, generous margins. No room, no floor, no props, no text."

### `inn_bar_counter`: the bar
- **Replaces:** the counter boxes at the top of `_build_bar()` (body, bed, three top planks,
  panels and foot rail). TRELLIS bakes the texture to the mesh's own UVs, so the grain follows
  the planks. Triplanar Poly Haven wood couldn't do that, which is why the inn's timber kept its
  shader.
- **Size:** 0.6 m deep × 1.1 m tall × 5.8 m long. That is long and thin: generate a 1.5 m
  section and repeat it along the bar, or a 2.9 m half that is mirrored.
- **Budget:** 15K triangles for the whole run.
- **Prompt:** "A single isolated 3D asset reference: a 1.5 m section of an old tavern bar
  counter, dark oak, a top of three long planks with hairline gaps, a panelled front with
  vertical battens, an iron foot rail near the floor. Worn edges, darker where hands rest. Cut
  off cleanly at both ends. Front three-quarter view, plain light-grey background, neutral
  studio light. No bottles, no mugs, no text."

## Step 4: the opponents

The bartender (`inn/bartender.gd`), the sewer guard (`sewer/shady_guard.gd`) and the gate guard
(`town_gate/gate_guard.gd`) are box figures animated by rotating joint pivots: hips, torso,
head, shoulder, elbow and wrist. A single TRELLIS figure would be one rigid statue, needing a
skeleton, skinning and new animation code.

**Recommended instead: one TRELLIS part per body segment.** Generate the head (helm),
torso, upper arm, forearm, hand and thigh/shin as separate small assets, and parent each one
to the existing pivot in place of that segment's boxes. Every pose, the nod, reach(), serve()
and the drinking keep working unchanged, and no rigging is involved. Joints need overlap
(slightly oversized shoulder and elbow caps) so gaps don't show when they bend.

- **Pilot:** the gate guard (kettle helm, scale mail, golden tabard with the red tower). It has
  the cleanest silhouette, and the play view shows mostly his hands and helm.
- **Budget:** the whole figure ≤ 20K triangles, roughly helm 4K, torso 6K, each arm 2.5K,
  each hand 1K, legs 3K. Share one 1024 texture atlas if packaging allows.
- **Prompt (helm):** "A single isolated 3D asset reference: a medieval kettle helmet with a
  broad round brim over a barred iron face guard, dull grey steel, slight wear. Only the helm,
  no head or body. Front three-quarter view, plain light-grey background, neutral studio light,
  generous margins. No text."
- Write the torso, arm, hand and leg prompts the same way, from the descriptions at the top of
  `gate_guard.gd`. Each segment should be in a neutral straight pose, matching the box it
  replaces.

If the pilot reads well from the seat, do the sewer guard (hood and cloak: the cloak may need
to stay boxes, since it hangs across joints), then the bartender.
