# Known gaps

A read-through of this reference from the point of view of someone actually
shipping a game — Doom-, Quake-, CAD-, or flight-sim-shaped — surfaces a
handful of things worth knowing before you design around gpu64, rather than
discovering them by trial and error on hardware. None of these are bugs;
they're the edges of a small, real 3D pipeline.

## #1: there is no level-scale visibility system yet

If your level is bigger than what fits comfortably in one frame's draw
calls, this is the gap that matters most. `UPLOAD_POLYS`/`DRAW_WORLD` give
you a resident polygon table and a batch-less draw (`DRAW_WORLD` costs ten
register writes regardless of level size) — but there is no PVS, no portal
culling, and no frustum culling done for you. `DRAW_WORLD`'s `first`/`count`
range is drawn exactly as given; picking *which* range is visible from the
current camera position is still your problem, on the 6502, this session.
The one exception is a level loaded from the Pi's SD card (`LOAD_LEVEL`):
its world nodes are culled by the level file's baked PVS, with no work on
your side. See "Loading a level from the Pi's SD card" in
[class1-3d-mesh-reference.md](class1-3d-mesh-reference.md).
See [level-scale-visibility.md](level-scale-visibility.md) for the frozen
requirements this was scoped against, and size your level (or your own
coarse cell/room culling) accordingly rather than assuming gpu64 will skip
what's off-screen.

## Class 2 budgets: now covered by recipes

Six items that used to be listed here have worked examples in
[class2-recipes.md](../guide/class2-recipes.md), checked against
`examples/gpu64_demo_budget.a` and `games/quake/gpu64_demo_quake.a`. They
cover several batches over one depth buffer (and reading `RASTER_STATS`
per batch), textures per area with `RASTER_RESET`, choosing 8 of N dynamic
lights, `BATCH_CAM3D`, eight-view `THING_DIRECTIONAL` sets, and the page
count from `GET_INFO`.

Two facts from that work worth repeating here:

- **`FREE_TEXTURE` never gives bytes back.** Only `RASTER_RESET` does,
  and it clears *all* class 2 state: view, colormap, both cameras,
  sectors, vertex pool, texinfos, resident world, lights and the depth
  buffer.
- **`RASTER_STATS` describes the last batch only.**

## Still not covered

- **Class-1 point lights are still positioned affinely** — a mesh's
  texture coordinates are perspective correct, but the view-space position
  the point lights are evaluated at is interpolated affinely across the
  triangle (`px`/`py`/`pz` in `gpu64_3dRasterTriangle()`). The lit patch is
  in the right place on a face seen roughly head-on and drifts by a few
  pixels on a large one at a grazing angle; `tools/hostsim`'s "point light
  orbit" checks print that error directly. Class 2 already corrects it, the
  same way and in the same place it corrects `s`/`t`.

## Visual-quality facts easy to miss in a table

- **`SET_LIGHT` falls off linear in distance *squared***, not distance —
  full strength only at the light's exact centre, exactly 0 at its radius.
  That avoids a square root, but it also means a light's *apparent* size
  doesn't scale the way a linear falloff would; test radius/strength
  together, not separately.
- **Not every draw opcode is lit.** `DRAW_POLYS` evaluates lights per pixel;
  `DRAW_THINGS` once per record at the billboard's centre; the Doom layer
  (`DRAW_SECTORS`/`DRAW_WALLS`/`DRAW_COLUMNS`/`DRAW_SPANS`) **ignores
  dynamic lights entirely, by design** — it takes its light per column/span
  from the record's own `light` field instead. Mixing the Doom layer and
  `DRAW_POLYS`/`DRAW_THINGS` in one scene means two different lighting
  models sharing one frame.
- **`DRAW_POLYS`/`FILL_VIEW`'s depth-clear contract**: `FILL_VIEW` and
  `DRAW_SECTORS` both clear the depth buffer; `DRAW_POLYS` **does not** —
  it depth-tests against whatever the buffer already holds. Skip
  `FILL_VIEW` at the top of a frame and you're depth-testing against last
  frame's geometry, silently.
- **8.8 fixed point bounds world space to roughly ±128 units** on each
  axis (the format's own integer range). That's the hard ceiling for how
  large a single coordinate space can be — a level bigger than that needs
  chunking (multiple coordinate spaces stitched at load boundaries), and
  nothing here designs that for you yet.

## Setting expectations

This is a small, real pipeline: backface and near-plane rejection happen,
but there is no on-device frustum or occlusion culling, and (per #1 above)
no level-scale visibility structure. Size a first level around a room- or
cell-based structure you cull yourself, not around the assumption that
gpu64 will skip what's off-screen for you.

See also: [level-scale-visibility.md](level-scale-visibility.md) for the
one gap above that's a real design item rather than a documentation gap,
and [dev/gap_filling_plan.md](../../dev/gap_filling_plan.md) for
where that work is actually tracked.
