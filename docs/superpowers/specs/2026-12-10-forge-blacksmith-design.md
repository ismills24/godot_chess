# Forge blacksmith (design, approved 2026-12-10)

## Intent
The forge's opponent: the smith who plays you across his anvil. He must move (look up, nod, reach
for his pieces), built the way the inn's bartender is (user's choice).

## Look (user)
Old, short, bald with a crown of white hair, thick beard, black apron, brown clothes soiled by
sweat, oil and heat.

## Calls made (approved with the design)
- Built from `sewer/shady_guard.gd` as the template: the bartender's box method, seated, merged to
  one mesh per material (docs/PERFORMANCE.md section 5). New file `experiments/forge/blacksmith.gd`.
- Stocky build; white beard to the chest; black leather apron; rolled sleeves, bare forearms,
  heavy boots. Grime as darker patches: sweat under the arms and down the chest, oil smears on
  sleeves and trousers, scorch near the apron hem.
- Motion API matches the guard: breathing while studying, `look_at_target`, `nod`, `settle`,
  `reach(point)`; forge.gd drives him as sewer.gd drives the guard.
- His stool raised to ~0.80 m seat and moved in to ~0.80 m from the board centre so his chest is at
  the anvil face (board ~1.1 m up) and he can reach the far squares. The player's stool is unchanged.

## Approaches
- Box-built like the bartender/guard (picked): animates, matches the other opponents.
- TRELLIS sculpt: richer grime and beard, but frozen in one pose; rejected because he must move.

## Out of scope
Putting the forge on the map; dialogue.

## Done when
Play-view still `demos/scenes/forge.png`, close-up `demos/assets/forge-blacksmith.png`;
Forge.tscn passes `--strict`.
