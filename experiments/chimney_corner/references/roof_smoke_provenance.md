# Roof and smoke-separated backdrop

Built-in imagegen, 2026-12-06. Both inputs use `city_reference_matched.png`.
Original generated outputs retained in
`C:/Users/isaac/.codex/generated_images/01a24cce-a158-7bb2-9011-864c7ceeeec9/`.

## Roof reconstruction reference

Saved: `left_roof_reference.png`.
Generated source: `exec-fff805c5-4e15-48e7-b029-9bc32973ce5a.png`.
TRELLIS seed-42 job: `c223df0db7ad`; full graph, hashes and source retained in artifacts.

Prompt:

Create a single isolated 3D asset reconstruction reference of the nearest large Victorian rooftop from the LEFT of the provided city image. ONLY one roof assembly, fully visible, centered, on a plain light gray background. Match its worn dark blue slate mansard roof, prominent central projecting gabled dormer with a tall warm amber four-pane window, triangular pediment, broad slate slopes, simple stone cornice along bottom, restrained ridge iron railing and one brick chimney with three terracotta pots on the rear right. Include only a shallow strip of building wall under the cornice, not the full building. Roof width roughly 1.5 times total height. Front three-quarter view showing the broad front slope and modest right side, roof upright. Coherent real architecture, readable medium-scale geometry, slightly uneven aged slate, weathered gray stone, sooty brown brick. Same moody worn painterly realism as reference but neutral studio lighting suitable for 3D reconstruction. No city, no distant buildings, no smoke, no ground, no board, no foreground chimney, no lantern, no text. Every part visible with generous margins. Simplify fine railing details to sturdy sparse bars, no filigree. Main dormer must remain large and central.

## Clean backdrop

Saved: `city_no_smoke.png`.
Generated source: `exec-1165f923-b851-4625-95f4-d1362eb6db10.png`.
Opaque plate; animated exhaust is rendered separately in the scene.

Prompt:

Edit this background plate with strict locked composition. Remove ALL smoke plumes rising from EVERY smokestack, replacing them with continuous purple twilight clouds/sky matching their surroundings. Keep every smokestack itself exactly in position and shape so animated smoke can be anchored later. Keep low horizontal atmospheric fog between buildings; remove ONLY exhaust smoke trails in the sky. Also remove ONLY the closest LARGE LEFT ROOF building: the slate mansard roof with iron ridge railing and large amber dormer occupying x8-52%, y3-60%, including its associated brick chimney near x40%, and its wall below. Inpaint its former region with softer smaller middle-distance industrial roof silhouettes and blue teal fog well behind it. That foreground roof will be a real 3D model, so do not replace it with another large prominent roof. Preserve ALL other architectural placement and scale exactly: central roofs x50-76%, right-edge ornate building, bridge x45-85% at y26-35%, distant dome, factory chimneys, sky horizon and subdued dusk palette. Do NOT move bridge or dome, do NOT change camera, do NOT add prominent new objects. No foreground chess/lantern/platform. Maintain worn painterly mood and soft distant city. Deliver same wide aspect.
