# Class 2 recipes: living inside the budgets

A one-room demo never reaches any of class 2's limits. A real level reaches
all of them. This page is how to handle each limit. It is written for
someone who has read
[class2-raster-reference.md](../api/class2-raster-reference.md) and is
designing a level.

Each recipe points at code that runs. Two programs cover all of them:

- [`examples/gpu64_demo_budget.a`](../../examples/gpu64_demo_budget.a) was
  written for this page. It has sixteen lamps and eight light slots, two
  areas with their own textures, two batches over one depth buffer, and it
  reads the page count. It prints every number it relies on to the C64
  screen.
- [`games/quake/gpu64_demo_quake.a`](../../games/quake/gpu64_demo_quake.a)
  covers the eight-view monsters and the 3D-camera thing batch.

```
tools/examples.sh -v budget     # build, simulate 400 frames, print the C64 screen
```

The last frame is written to `out/examples/budget.ppm`.

---

## More lights than slots

`SET_LIGHT` has eight slots. A ninth light is `BAD_ARGS`, not queued. A level
with sixteen torches needs a rule for which eight are live.

**Recipe.** Every frame, rank the lights by distance to the point the camera
is looking at, and send the nearest eight. Use the point the camera looks at,
not the camera itself: what matters is what is on screen. Manhattan distance
in whole units is enough. Ranking sixteen candidates for eight slots is 128
byte compares.

```asm
	; dist[i] = |lx - fx| + |ly - fy|, whole units
	ldx #NLIGHT-1
plDist	lda lgtX,x
	sec
	sbc focX
	bcs +
	eor #$ff
	adc #1			; carry is clear here
+	sta plTmp
	...			; the same for y, add, store lgtD,x
	dex
	bpl plDist

	; eight times: take the smallest, mark it taken ($ff), send it
	; to slot y with SET_LIGHT
```

The full routine is `pickLights` in `gpu64_demo_budget.a`.

Things to get right:

- **Re-send all eight every frame.** It costs 88 register writes. A slot
  damaged by a dropped write then repairs itself on the next frame, and you
  never need to track which slot holds which light.
- **Make the radius smaller than the spacing between lights, or accept that
  pools merge.** The falloff is linear in distance squared, so a light is
  already dim well inside its radius. A light that loses its slot while its
  pool is still on screen pops. Keep the candidates' radii small enough that
  a light is out of view before it is out of the top eight. In the example,
  the radius is under half the four-unit spacing.
- **Lights only reach `DRAW_POLYS` (per pixel) and `DRAW_THINGS` (once per
  record).** The Doom layer ignores them. Send lights after the camera and
  before the first batch, because a light applies to every batch that
  follows it.

## Areas with their own textures

The texture arena is a bump allocator. `FREE_TEXTURE` and re-uploading over
a live id release the **id**, not the bytes. Only `RASTER_RESET` gives the
bytes back. There are also only 255 ids.

**Recipe.** Split the game into areas whose textures fit together. Treat
entering an area as a load: `RASTER_RESET`, then upload everything again.

The part that is easy to miss is that **`RASTER_RESET` clears all class 2
state, not only textures.** It drops the view, the colormap, both cameras,
the sector table, the vertex pool, the texinfos, the resident world
(`UPLOAD_POLYS`), every light and the depth buffer. A program that resets
and re-uploads only its textures draws nothing and gets no error for it.

```asm
enterArea
	sta area
	#cmd2 R2_RESET
	; view, colormap, verts, texinfo, world -- all of it again
	#argw 0, 0
	#argw 2, 0
	#argw 4, FB_W
	#argw 6, VIEW_H
	#cmd2 R2_SET_VIEW
	...
	; then this area's textures, from a per-area address table
	ldx area
	lda #SPACE_C64
	#stad 0
	lda floorLo,x
	#stad 1
	...
	#cmd2 R2_UPLOAD_TEX
```

Class 0 state survives a `RASTER_RESET`: the palette, the pages and the
border are not part of it.

To see how full the arena is, read `RASTER_STATS` after the load. Bytes
12-13 are live textures and 14-15 are free kilobytes, and both are valid
before any batch has been drawn. The example prints them on the C64 screen
(`TEX 002  FREE KB $1FFE`). Check the free space at the end of the biggest
area's load during development. That load is the one an `OUT_OF_MEMORY`
will hit first, and it will not evict anything for you.

## Several batches in one frame

A scene does not have to fit in one batch. Walls, polygons and things share
one depth buffer, so later batches are depth-tested against earlier ones.

**Recipe.**

1. `FILL_VIEW` first. It is the only per-frame op that empties the depth
   buffer over the view. (`DRAW_SECTORS` also clears it at the start of each
   of its batches.) `DRAW_POLYS`, `DRAW_WORLD` and `DRAW_THINGS` never clear
   it, which is what lets you split them.
2. Geometry next (`DRAW_SECTORS`, or `DRAW_WORLD`/`DRAW_POLYS`), then the
   things that stand in it.
3. Anything that must be drawn over the world without being occluded goes
   last, as a `THING_NODEPTH` batch or a `DRAW_SPRITE`. `NODEPTH` things
   neither test nor write depth, so among themselves they depend on order.

**`RASTER_STATS` describes the last batch only.** To check every batch, read
the stats after each one:

```asm
	#r2batch lampRecs, NLAMP, R2_BATCH_CAM3D
	#cmd2 R2_DRAW_THINGS
	#argblob 0, SPACE_C64, statA, 16
	#cmd2 R2_STATS			; statA = the lamps

	#r2batch markRec, 1, R2_BATCH_CAM3D
	#cmd2 R2_DRAW_THINGS
	#argblob 0, SPACE_C64, statB, 16
	#cmd2 R2_STATS			; statB = the marker; statA is history
```

Compare `requested` (bytes 6-7) with `accepted + rejected` (2-3 and 4-5) for
each batch. A batch that arrived damaged shows up as `rejected` going up.

## Things through the 3D camera

`DRAW_THINGS` projects through `SET_CAMERA` by default (the Doom camera). Set
`ARG8` bit 1, `R2_BATCH_CAM3D`, and the batch projects through
`SET_CAMERA3D` instead. That is what a `DRAW_POLYS`/`DRAW_WORLD` level
needs.

```asm
	#r2batch monsters, NMON, R2_BATCH_CAM3D
	#cmd2 R2_DRAW_THINGS
```

- The flag is per batch, so a frame can contain both kinds of batch.
- A `BATCH_CAM3D` batch sent before any `SET_CAMERA3D` is `BAD_ARGS`.
- `SET_CAMERA`'s horizon offset is not applied. The 3D camera's pitch does
  all the vertical aiming.
- `base` stays the absolute height of the thing's feet, now on the 3D
  camera's `z` axis.

Both `gpu64_demo_budget.a` and `gpu64_demo_quake.a` use only this form. The
Doom-camera form is in [`examples/gpu64_demo_sectors.a`](../../examples/gpu64_demo_sectors.a).

## Eight-view monsters

With `THING_DIRECTIONAL` (`R2_THING_DIR`, flags bit 4), byte 10 is the
**first of eight consecutive texture ids** and byte 13 is the way the thing
faces. gpu64 picks the view from where the camera stands.

**Recipe.** Upload the eight views together, in order, under consecutive
ids. If one is missing, the record is rejected. `gpu64_demo_quake.a` keeps
the views contiguous in memory, so the upload loop is one add per view:

```asm
	ldx #0
mtUpload
	lda #SPACE_C64
	#stad 0
	lda #<monTex
	#stad 1
	txa			; TEXLEN is 1024: four pages per view
	asl a
	asl a
	clc
	adc #>monTex
	#stad 2
	...
	txa
	clc
	adc #TEX_MON		; ids TEX_MON .. TEX_MON+7
	sta ID_LO
	#cmd2 R2_UPLOAD_TEX
	inx
	cpx #8
	bne mtUpload
```

The record then names `TEX_MON` and a facing, for example
`#r2thingd x, y, base, w, h, TEX_MON, light, R2_THING_MASKED | R2_THING_DIR, 64`.
View 0 is the thing seen from the front, and the views run every 45° in the
direction the angle units run. Keep eight ids free per monster type when you
plan an area's texture budget. Eight types take 64 of the 255 ids.

## How many pages

`dmInit` already fetched the info block into `dmInfo`, and byte 10 is the
number of framebuffer pages. It is 3 in graphics mode and 1 in text mode,
where `PAGE_FLIP` is `UNSUPPORTED`.

```asm
	lda dmInfo+10		; GET_INFO byte 10
```

You don't choose pages yourself. `dmFlip` (a deferred `PAGE_FLIP`) hands you
a page the display is not scanning. Read the count only to confirm which
display mode you are in, for example after `TEXT_MODE`.

---

See also: [known-gaps.md](../api/known-gaps.md) for what is still not
covered, and [class2-raster-reference.md](../api/class2-raster-reference.md)
for the record layouts.
