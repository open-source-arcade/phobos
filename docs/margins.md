# The margins around the game

The training HUD no longer paints on the play area. The shell composites the
game as a texture inside its central dock node, so there is room *around* it,
and that room is now four configurable margin regions: input history down the
left and right, bands top and bottom for the legend and anything else a script
publishes.

Status: **built, spec-covered offline, photographed once, [OPEN] live.** The
2026-08-06 screenshot (`~/Documents/screencaps4claude/2026-08-06_10-32.png`) is
the only thing here that has been seen working: input columns with arrow glyphs
and frame counts down both sides, `P1`/`P2` headers, real proportional text. It
is also what drove the changes recorded below. Nothing is `[MEASURED]` — every
session on this has been asked not to launch the emulator. See "What is still
open" at the bottom.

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
- **A side column is sized for the row that must not wrap, not for the widest
  row that exists.** It used to ask for 198px + air = **206px** — a direction
  icon, ALL SIX buttons and the hold count on one line, about a sixth of a
  1286px window per side, with the game visibly squeezed between them. Six
  simultaneous buttons is not an input anyone makes; it is the widest row the
  layout must *survive*, and surviving it is what row wrapping is for. So the
  ask is the direction icon, **three** buttons and the count:

      26 + 3 x (22 + 2) + 2 + 26 + 2 x 4 edge = 134px   (106px with no count)

  `MarginLayout.INPUT_INLINE_BUTTONS` is the one judgement in that line and is
  stated as a number with a reason so it can be argued with. Two specs pin both
  halves: the Auto width fits **exactly** three buttons inline (the width rule
  and the packing rule are independent sources that have to agree), and all six
  pressed at the Auto width wrap, drop nothing and overlap nothing.
- Floors: `min_game_w` 320, `min_game_h` 200, and **the two are coupled through
  the aspect** — a horizontal reserve budgeted only against `min_game_w` took a
  384x224 game to 320x186 and sailed past the height floor. Each budget
  respects both (`need_w = max(min_game_w, min_game_h * aspect)`).
- **No room degrades by disappearing.** A side that cannot have its minimum is
  dropped entirely and reports `reason` — `"no room"` or `"no room (game
  locked)"`, which are different facts. A thickness that was honoured only
  partly sets `clamped`, and the panel prints "narrowed".

## Configurable, and what deliberately is not

Configurable, and split between **two owners that write disjoint keys**:

| what | owner | where |
|---|---|---|
| **layout** — which panel is in which region, each margin's thickness, each panel on/off, whether the game may shrink | the **training menu**, "Margins" category | `MarginLayout.MENU_ITEMS` → `training_settings.json` → `margin.publishconfig` |
| **the viewer** — what a row of inputs CONTAINS: the mode, how many entries are shown, how long they are kept | the shell's **Input Viewer** tab (Alt+L, find it by name) | `g_input*` in `input_history_data.h`, read straight by the renderer |

Neither writes the other's keys, so they cannot drift. Lua *reads* the viewer
mode back through `margin.layout().viewer_mode` only to size an Auto-thickness
column, and never sets it. A spec asserts that no `MENU_ITEMS` entry names a
viewer setting and that a viewer key in the settings file changes nothing.

Every list starts at "Default" and **an entirely absent options table resolves
to the feature working** (P1 left, P2 right, legend bottom).

### The viewer's three modes

Named for the question each answers rather than for what it looks like. The
fourth combination of the two underlying facts — no counts but keep the idle
rows — is not a question anyone asks and is not offered.

| mode | counts | keeps idle rows | Auto column | the question |
|---|---|---|---|---|
| **full** (default) | yes | yes | 134px | what happened, and for how long |
| **motion** | no | no | 106px | did my motion come out |
| **timing** | yes | no | 134px | how tight was that link |

Rejected on purpose, each for a reason rather than for scope:

- **which players are shown** — already expressible as layout
  (`margin_inputs_p1` = "off"). A second way to say it is a second writer.
- **newest at top vs bottom** — a margin column is fixed-height and does not
  scroll, so the newest entry is the one that must not be able to fall off.
  Bottom-first is not a preference here, it is wrong.
- **how many entries** — that is the `shown` slider, which already existed and
  now bounds the margin too. It did not before: the tab honoured it and the
  margin ignored it, so one setting meant two different things.
- **icons vs text** — a real axis and the biggest width saving available, but it
  needs a second row renderer in C++ and a second width rule in Lua. `[OPEN]`,
  deliberately unbuilt.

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

`scripts/tests/margin_layout_spec.lua` — **46 cases**, already registered in
`scripts/tests/run.lua`. The whole suite:

```bash
lua scripts/tests/run.lua        # 990 passed, 0 failed
```

The two load-bearing assertions are `no_overlap()` (no shown region touches the
game or another region) and `violations()` (no two items in an input row share
an x range). The config sweep runs `no_overlap` over **5184 configurations x 14
window sizes** — every placement combination the menu can produce, four
thickness sets, both shrink modes, **and all three viewer modes** — with a
non-vacuity assertion on the cross-product size, because a sweep that silently
checked nothing passes every assertion in it. The viewer mode is *inside* the
cross product rather than checked beside it: it changes what an Auto column
asks for, so it is a config axis in the same sense the other three are.

`MarginLayout.EPS` (1e-6 px) exists because a margin and the game are *meant*
to share an edge and floating point disagrees with itself about where that edge
is: the sweep found a band 5.7e-14 px inside the game. A spec asserts the
tolerance still catches a one-pixel intrusion.

Ten perturbations were confirmed to fail when the module was written: a region
claiming 10px more than exists (8 failures), the aspect coupling dropped, a
below-floor side drawn anyway, an off-by-a-width mirror, chips that never wrap,
a count reserve under three digits, a same-region conflict picking a winner,
"never shrink" budgeting like "may shrink", the overlap tolerance widened to
2px, and an illegal config choice trusted instead of clamped.

Six more were confirmed to fail for the narrower default and the viewer modes
(2026-08-06): the width rule losing its icon gaps, so the packer fits two
buttons where three were budgeted; `motion` still reserving the count slot it
does not draw; the count item emitted in every mode, which puts a glyph under a
button at 106px; the idle filter reversing row order; the `shown` cap applied
one row late; and the sweep no longer crossing the viewer mode, which the
non-vacuity assertion catches.

`[MEASURED 2026-08-06]` One perturbation did **not** fail, and recording it is
cheaper than a successor re-deriving it: replacing `viewer_mode()`'s type guard
with a bare `VIEWER_MODES[v]` lookup leaves the suite at 990 passed. The guard
is redundant today — the table is a 1..3 sequence, so every junk value the spec
throws at it already misses. It is kept only to stop a future named key
(`VIEWER_MODES.full = ...`) becoming reachable as a string, and no spec can
currently tell the two implementations apart.

## The legend lives in the bottom band

`scripts/ui/phase-strip.lua` still COMPUTES the legend — `legend_rows`,
`legend_hold` and `legend_held_rows` are unchanged, and still run on the draw
cadence, because they are about what is on screen right now. What it no longer
does is draw it. It hands the rows over:

```lua
local Margin = require 'scripts.ui.margin'
-- ... where the held rows are resolved, once per draw:
Margin.set_legend(PhaseStrip.legend_held_rows(LEGEND_HELD))
```

and `scripts/ui/margin.lua` publishes them into whichever region the config put
the legend in (`bottom` by default), where `margin_panels.cpp`'s `DrawBand`
lays them out as wrapping chips.

**The constraint changed completely, and that is the point of the move.** On the
overlay the key had to be small because it was covering the thing it explained,
and it was still too big: six stacked rows at the real 26px line height is 174px
of a 662px surface, a quarter of the screen spent on a key. Wrapped into a band
it costs the play area nothing, so it is laid out to be READ — the shell's own
M+ 1p at 18px, as many rows as the band has, and the overflow counted and drawn
as `+N` rather than silently dropped.

Passing `{}` is meaningful and different from never calling: it means "the
legend is empty right now", which the band draws differently from "no
publisher".

`scripts/hooks/register-start.lua` drives it:

```lua
margin.attach(function() return globals.config.options end)
```

per LOGIC TICK, riding the frameskip service for the same reason `phase-feed`
does — the Lua hook table holds one function per address, so a second
`registerexec` on `MAIN_LOOP_POST_DISPATCH` would replace the service everything
else depends on. `scripts/hooks/register-exit.lua` calls `margin.detach()`;
going quiet **is** the restore, because the shell expires a publication after 8
ticks and falls back to its own built-in arrangement, which is the same one.

`[OPEN]` `PhaseStrip.legend_layout` and `PhaseStrip.LEGEND` are now DEAD — they
were the overlay renderer's chip geometry and nothing calls them. They are left
in place because ~8 cases in `scripts/tests/phase_strip_spec.lua` assert against
them, and deleting a specced pure function is a separate, larger edit than
moving a renderer. Delete the function and its specs together, or wire it to
something.

## The old Lua input overlay is gone

The old `ui/inputHistory.lua` was deleted on 2026-08-06 (see `git log`). It did
two unrelated jobs, and only one of them was replaced:

- the **display** — a scrolling input log painted along the bottom of the game
  through `gui.*` — is what the margin columns replace, and is gone outright.
  With it went `remove_nedge_events` (which rebuilt up to 80 entries per draw
  from an already-deduped source, and was logged as waste to fix), the 13
  `gd.createFromPng` loads at require time, and the `inp_history_scroll`,
  `show_scrolling_input` and `skip_nedge_displays` settings with their menu
  entries and their strings in all four locales.
- the **capture** — a deduped per-player input stream — had a live consumer that
  has nothing to do with any display: `scripts/state/rawStateService.lua`
  subscribes to it for the console input log. It moved to
  `scripts/state/input-stream.lua`, which is why it is in `state/` and not
  `ui/`. The 80-entry ring went with the renderer; the dedup only ever compared
  against the newest entry.

**This is not VSAV's own native training-mode input display.** That is the
game's built-in scrolling readout, it is a separate thing, and there is still RE
to mine from it. Nothing here touches it.

`[MEASURED 2026-08-06]` Deleting the file broke five `app_spec` cases that had
nothing to do with it, and the reason is worth keeping: the old
`input_history_spec.lua` preloaded a `gd` stub so `inputHistory.lua`'s
module-scope `require "gd"` would resolve, then cleared `package.preload` but
**not** `package.loaded`. Every later spec silently ran on the leftover, and
`scripts/legacy/vsavscriptv2.lua` also does `require "gd"`. `gd` is now owned as
a module by `scripts/tests/fake-emulator.lua` and torn down in its `restore()`,
so no spec depends on the order specs happen to load in.

## What is still open

- **`[OPEN]` the C++ was NOT BUILT.** This session was asked not to run
  `lemalta` (a training instance was live), so `lemalta build` has not been run
  and **nothing in `fbneo-rr` here has been compiled**. Six files changed:
  `input_history_data.{h,cpp}`, `input_history_panel.{h,cpp}`,
  `margin_panels.cpp`, `margin_publish.{h,cpp}`, `lua_margin.cpp`,
  `vid_secondwindow.cpp`. Build before believing any of it:

  ```bash
  lemalta build
  ```
- **`[OPEN]` the C++ mirror has never been compared against the module.**
  `scripts/probes/engine/verify_margin_geometry.lua` does exactly that and has
  **not been run**. Its header carries the command and what a pass looks like.
  It compares the LAYOUT RULE, which this change did not touch — only what Lua
  *asks for* moved — so it should still pass, and that is a prediction rather
  than a measurement.
- **`[OPEN]` the legend has never been seen in the band.** The 2026-08-06
  screenshot predates the move; it shows the legend still on the game. Chip
  colours, contrast and whether the band's Auto height is right are unverified
  by eye.
- **`[OPEN]` the Input Viewer tab has never been seen at all.** It was rewritten
  from a list into a config panel and not once opened. The live sample row, the
  radio buttons and the "margins are off" warning are all unphotographed.
- **`[OPEN]` the `fbneo-rr` checkout's generated Lua API reference needs
  regenerating** for the `margin.*` entries — now including `viewer_mode` on
  `margin.layout()`. It is built from the `@luadoc` comments, which are written;
  the generator was not run.
