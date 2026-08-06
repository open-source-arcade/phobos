# The margins around the game

The training HUD no longer paints on the play area. The shell composites the
game as a texture inside its central dock node, so there is room *around* it,
and that room is now four configurable margin regions: input history down the
left and right, bands top and bottom for the legend and anything else a script
publishes.

Status: **built, spec-covered offline, [OPEN] live.** Nothing here is
`[MEASURED]` — the session that built it was asked not to launch the emulator.
See "What is still open" at the bottom.

## Why not the hires overlay

Two reasons, and the second decided it.

1. `gui.hires*` appends to the game view window's draw list with every
   coordinate offset by the game **image** rect
   (`vid_luaoverlay.cpp`, `VidLuaOverlayImGuiFrame`). It is *not* clipped to the
   game image — the clip is the window, which is the whole central node — so it
   can technically reach the pillarbox. But it is an overlay by construction:
   its coordinate system is the play area.
2. **Its text is a pixel font and cannot be anything else.** That path
   GDI-rasterises one of four bundled faces (PixelMplus12 by default; Press
   Start 2P, VT323 and Silkscreen are the alternatives — all pixel fonts). The
   shell's main ImGui context draws with **M+ 1p Regular at 18px**, a real
   proportional TTF compiled into the binary
   (`fbneo-rr/src/dep/fonts/fonts_imgui.cpp`, `FbneoImGuiLoadJapaneseFont`). An
   ImGui-drawn margin gets that for free; an overlay-drawn one cannot get it at
   all.

## The seam: Lua decides, C++ renders, Lua reads back

Same shape as `vsav.publishlanes` / `vsav.publishreadout`, applied at the
granularity where it is cheap. New namespace `margin.*` (not `vsav.*` — nothing
in it reads a VSAV address).

| what | where it lives | why |
|---|---|---|
| input history **rows** | **not published** — C++ reads its own ring (`input_history_data.h`, filled in `RunFrame`) | the data is already native; publishing 80 entries x 7 icons x 2 players per tick is the load that once overflowed the overlay's one-shot texture list into a use-after-free |
| the **layout decision** | published, `margin.publishconfig` | resolved from settings by `scripts/ui/margin-layout.lua`, which has the specs |
| band **contents** (the legend) | published, `margin.publish` | Lua computes it and it is tens of bytes |
| the geometry actually used | published *back*, `margin.layout()` | the layout rule is mirrored in C++; the read-back is what stops the two copies drifting silently |

Bindings: `margin.publishconfig`, `margin.publishedconfig`, `margin.publish`,
`margin.published`, `margin.layout`, `margin.enabled`. All carry `@luadoc` in
`fbneo-rr/src/burner/lua/lua_margin.cpp`. **The emulator's own generated Lua
API reference (`fbneo-rr/docs/LUA_API.md`, not this repo's docs/) has
not been regenerated** — that still needs running.

## The geometry

`scripts/ui/margin-layout.lua` owns it; `margin_panels.cpp`'s `ComputeLayout`
mirrors it.

- Top and bottom are **full-width bands** and own the corners (a legend is
  wide, an input column is narrow). The side columns run between them and out
  to the game's edge, which is how they collect the pillarbox for free.
- **The game rect is computed from what is left after the margins are
  reserved.** Overlapping is not avoided, it is inexpressible. Each region also
  clips its own content, so a wrong row layout is cut off inside its margin
  rather than leaking onto the play area.
- **The game shrinks**, past a free allowance. A window that is not the game's
  aspect ratio already has letterbox/pillarbox bars that cost nothing, and
  those are spent first. Beyond them a margin takes width from the game. The
  `margin_shrink_game` setting turns that off, in which case margins may use
  *only* the free bars.
- Floors: `min_game_w` 320, `min_game_h` 200, and **the two are coupled through
  the aspect** — a horizontal reserve budgeted only against `min_game_w` took a
  384x224 game to 320x186 and sailed past the height floor. Each budget
  respects both (`need_w = max(min_game_w, min_game_h * aspect)`).
- **No room degrades by disappearing.** A side that cannot have its minimum is
  dropped entirely and reports `reason` — `"no room"` or `"no room (game
  locked)"`, which are different facts. A thickness that was honoured only
  partly sets `clamped`, and the panel prints "narrowed".

## Configurable, and what deliberately is not

Configurable: which panel is in which region, each margin's thickness, each
panel on/off, whether the game may shrink. `MarginLayout.MENU_ITEMS` lists the
option keys; every list starts at "Default" and **an entirely absent options
table resolves to the feature working** (P1 left, P2 right, legend bottom).

Not configurable, on purpose: **font size, line height, glyph advance,
padding**. Those are measurements. A settings field turns a measured fact into
a number the user has to get right, which is precisely how the legend broke —
`LINE_H = 11` was hand-set, disagreed with the font's real line box for months,
and no spec could catch it because every rectangle derived from that one
constant.

## The metrics are audited against the artefacts that decide them

```bash
python3 tools/font_metrics.py            # report
python3 tools/font_metrics.py --check    # audit the pins  -> 9 checks, 0 mismatches
```

It parses `head`/`hhea`/`hmtx`/`cmap` out of `MPLUS1p-Regular.ttf` and
reproduces ImGui's own scaling (`stbtt_ScaleForPixelHeight` = `size /
(ascender - descender)`; `PixelSnapH` is false, so advances are not rounded).
Measured at 18px: **every digit advances 8.000px** (M+ 1p is tabular in the
digits), `-` is 5.897px, line height is 18.000px by construction.

It also checks:

- the **compiled-in** `mplus1p_regular_ttf.inc` byte-for-byte against the
  `.ttf` — if those diverge, every metric is measured from a font the program
  does not use, which is a silent total failure of the audit;
- `count_reserve_px` >= 3 x the widest digit, recomputed **from the font**, so
  the two sides of that comparison never touch;
- the icon PNGs (all 64x64, from their IHDR) against the sizes anything draws
  them at, so nobody upscales a sprite by accident.

## Tests

`scripts/tests/margin_layout_spec.lua` — **34 cases**. Register it by adding

```lua
  "margin_layout_spec",
```

to the `specs` list in `scripts/tests/run.lua`.

The two load-bearing assertions are `no_overlap()` (no shown region touches the
game or another region) and `violations()` (no two items in an input row share
an x range). The config sweep runs `no_overlap` over 1728 configurations x 14
window sizes — every placement combination the menu can produce, four thickness
sets, both shrink modes — with a non-vacuity assertion on the cross product
size, because a sweep that silently checked nothing passes every assertion in
it.

`MarginLayout.EPS` (1e-6 px) exists because a margin and the game are *meant*
to share an edge and floating point disagrees with itself about where that edge
is: the sweep found a band 5.7e-14 px inside the game. A spec asserts the
tolerance still catches a one-pixel intrusion.

Ten perturbations were confirmed to fail (2026-08-06): a region claiming 10px
more than exists (8 failures), the aspect coupling dropped, a below-floor side
drawn anyway, an off-by-a-width mirror, chips that never wrap, a count reserve
under three digits, a same-region conflict picking a winner, "never shrink"
budgeting like "may shrink", the overlap tolerance widened to 2px, and an
illegal config choice trusted instead of clamped.

## What is still open

- **`[OPEN]` the C++ mirror has never been compared against the module.**
  `scripts/probes/engine/verify_margin_geometry.lua` does exactly that and has
  **not been run**. Its header carries the command and what a pass looks like.
- **`[OPEN]` nothing has been photographed.** Colours, contrast and the chip
  and row sizes are unverified by eye.
- **`[OPEN]` the `fbneo-rr` checkout's generated Lua API reference needs
  regenerating** for the six `margin.*` entries. It is built from the `@luadoc`
  comments, which are written; the generator was not run.
- **`[OPEN]` the menu entries are not wired.** `MarginLayout.MENU_ITEMS` names
  the option keys and `scripts/ui/margin.lua` resolves them, but no menu tree
  offers them and nothing calls `Margin.tick()` yet — so today the shell's
  built-in default is what runs. That default is the good path by design, but
  the configurability is currently reachable only from a script.
- **`remove_nedge_events` is untouched.** `scripts/ui/inputHistory.lua` still
  rebuilds up to 80 entries per draw from an already-deduped source. The margin
  path does not go through it at all — it reads the native ring — so the waste
  is now confined to the old `gui.*` input display, which the margins are meant
  to replace. Deleting that display is the actual fix and was out of scope.

## Moving the legend here

`scripts/ui/phase-strip.lua` needs one change, not made here (another lane owns
that file). It already computes its rows; it should hand them over instead of
drawing them:

```lua
-- near the top
local Margin = require('scripts.ui.margin')

-- where the legend rows are computed (PhaseStrip.legend_held_rows(held))
Margin.set_legend(PhaseStrip.legend_held_rows(held))
```

and then **stop calling its own legend drawing** — the `legend_layout(...)`
block and the chip/row `gui.hires*` calls that consume it. `legend_rows`,
`legend_hold` and `legend_held_rows` all stay: they are the model, and the
margin band is just a different renderer for it. `PhaseStrip.legend_bottom`
and the strip's own ceiling arithmetic can then stop reserving space for a
legend that is no longer on the game.

Something must also call `Margin.tick(globals.config.options)` once per logic
tick for the band to be published at all.
