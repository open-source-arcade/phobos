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
- **A side column is a FIXED 152px, and its row is one compact group.** Both
  halves of that came from a photograph and neither is a derivation. →
  "The column" below.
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

### The column

**`[MEASURED 2026-08-06]` The row used to be a `space-between` layout, and that
was the bug.** From `~/Documents/screencaps4claude/2026-08-06_12-03.png`, a
1041px window with the game rect at x=211..830:

| | |
|---|---|
| P1 direction glyph | x ≈ 10–20, hard against the **window** edge |
| P1 hold count | right-aligned ending x ≈ 209, hard against the **game** edge |
| between them | **~185px of empty black, on every row** |

P2 was the same thing mirrored. Every number in that layout was individually
correct, which is why only a photograph found it. The user's two complaints —
*"all that black space between direction input and text"* and *"the frame held
number is almost overlapping the edges of the screen"* — are **one cause**: the
count was not near the edge by accident, it was *anchored* to it, and the
margin's whole width was being spent as a gap.

The fix is that the three fields are now **one compact group of fixed width**,
placed as a unit:

```
| gutter |  dir  | gap |  buttons  | gap | count |   slack   |
|   6    |  26   |  6  |    70     |  6  |  26   |           |
         \--------------- group: 134 ---------------/
```

- **The button field is a fixed three slots, not "whatever is left over."** That
  substitution is what let the group stretch. It is a reserved column that is
  often empty — the way a table cell is — and the renderer draws a faint fill
  behind it so an empty cell reads as a cell rather than as a void.
- **One gutter value (6px)** between fields and at both ends, so the panel has
  one spacing unit rather than three that have to be kept equal by hand. The
  heading shares it, so the column has one left edge.
- **Nothing touches either edge.** The group is anchored to the window side with
  a gutter; the slack falls on the game side, giving the count more than its
  gutter of clearance from the play area.
- **Mirroring stays a reflection of every item**, and that is now correct rather
  than in spite of it: reflecting a *compact* group both moves it to the far
  edge and reverses the order within it, so P2 reads count-nearest-the-game and
  glyph-nearest-the-window. It was never the mirroring that was wrong.
- **The count is right-aligned in its slot** and M+ 1p's digits are tabular (all
  ten advance 8.000px, pinned and audited against the TTF), so `237`, `11` and
  `5` — all live in that screenshot — share a right edge instead of shuffling
  the column.

**The width is 152px and it is FIXED, not Auto.** `MarginLayout.FIXED_INPUT_COLUMN_PX`:

```
gutter 6 + group 134 + gutter 6 = 146, rounded up to the 8px UI grid = 152
```

Fixed rather than size-to-content because an Auto width follows its content,
and the content is the player's inputs — so the column, and therefore the game
rect, would resize while you play. It is **the same number in all three viewer
modes** for the same reason: `motion` needs less (no count column) and spends
the difference on a wider button field rather than a narrower margin.

The old derivation did not go to waste — **it became the floor.**
`default_input_margin_px()` still computes the width of the row that must not
wrap (146 full/timing, 114 motion) and a spec asserts the fixed width is at or
above it in every mode. A designed constant below its own floor would clip the
row it was chosen to hold, which is the one way "pick a nice number" goes
wrong. Auto is still a menu choice, at the end of the list.

**What happens when the fixed width does not fit** is now a case an Auto width
could not produce, and it is swept: a column that cannot have its minimum is
**dropped** with `reason = "no room"` and its space returned to the game; one
that fits only partly is **clamped**, flagged `clamped`, and the panel prints
"narrowed". It never resolves by overlapping — the game rect is computed from
what is left after the margins are reserved, so overlap is inexpressible.

### "Hug the screen" — what it turned out to mean

`[MEASURED]` **The margins were already flush; there was no gap to close.**
`##game_view` is positioned at the DockSpace central node's exact `Pos`/`Size`
with `WindowPadding` pushed to `(0,0)` (`vid_imguioverlay.cpp`
`VidImGuiDrawGameCentral`), so `GetContentRegionAvail()` *is* the node's full
size and the left region starts at x=0 in it. Nothing was floating and no
padding needed inventing.

The perceived gap was **inside the row**, not at the window edge — the
`space-between` layout above. So "hug the screen with a fixed size" was one ask,
not three: make the group compact, and the width becomes a design choice
because the content no longer spans the margin.

### The viewer's four modes

Named for the question each answers rather than for what it looks like. Of the
counts/idle pair, the fourth combination — no counts but keep the idle rows —
is not a question anyone asks and is not offered.

| mode | counts | keeps idle rows | Auto column | the question |
|---|---|---|---|---|
| **full** (default) | yes | yes | 152px | what happened, and for how long |
| **motion** | no | no | 152px | did my motion come out |
| **timing** | yes | no | 152px | how tight was that link |
| **layout** | yes | no | 152px | which button IS that |

The width is the same in all four on purpose — see "The column" above. The
first three differ in what a row *contains*, never in how much room the margin
takes.

`layout` is the one that differs in what the COLUMN draws rather than what a
row contains, which is why it is a mode and not a third flag. It puts the
classic arcade panel at the top of the column — LP MP HP over LK MK HK, the
stick beside it — lit for what is held right now, and then carries on with
`timing`'s rows underneath. It does not replace the history; a column tall
enough for twenty rows has room for both.

Two things about it are load-bearing:

- **The stick sits BESIDE the cluster, not above it.** Beside costs `26 + 6` of
  width, of which the fixed column has exactly enough (`26 + 6 + 104 = 136`
  against 140 of inner width); above would spend a third of the block's height
  on one glyph and leave the cluster's slack unused. It is also what a cabinet
  looks like.
- **Lit is a tint, not a layout.** All six cells are drawn always, in the same
  places always, and pressing one changes its alpha, its cell fill and its
  border. A cluster that drew only what was held would be a different picture
  every frame and could not be learned, which is the entire point of it.

The geometry is `MarginLayout.pad_cluster()` (pure, specced) and the drawing is
`DrawInputPad` in `margin_panels.cpp`. **No probe covers the C++ side**:
`margin.layout().viewer_mode` is read-only from Lua by design, so nothing can
select the mode — it was verified by clicking the radio and photographing.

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

`scripts/tests/margin_layout_spec.lua` — **54 cases**, already registered in
`scripts/tests/run.lua`. The whole suite:

```bash
lua scripts/tests/run.lua        # 1017 passed, 0 failed
```

The two load-bearing assertions are `no_overlap()` (no shown region touches the
game or another region) and `violations()` (no two items in an input row share
an x range). The config sweep runs `no_overlap` over **7776 configurations x 14
window sizes** — every placement combination the menu can produce, **six**
thickness sets (both the fixed Default and Auto, which resolve through
different branches), both shrink modes, and all three viewer modes — with a
non-vacuity assertion on the cross-product size, because a sweep that silently
checked nothing passes every assertion in it. The viewer mode and the thickness
choice are *inside* the cross product rather than checked beside it. The fixed
default is the case that matters most here: it is a constant, so it can be
wider than the window, and the drop/clamp path is exactly what the sweep is
for.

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
button; the idle filter reversing row order; the `shown` cap applied one row
late; and the sweep no longer crossing the viewer mode, which the non-vacuity
assertion catches.

Seven more for the fixed width and the compact group (2026-08-06). Four on the
width: the fixed number set below its own floor; the direction icon packed at
x=0 instead of its column; a wrapped line restarting under the direction icon;
and Default silently resolving to Auto. Three on the group, and the first of
them **reproduces the photographed bug exactly** — the button field going back
to "whatever is left over", which restores the `space-between` layout and is
caught by "the row is ONE COMPACT GROUP"; the count anchored to the inner edge
with no gutter; and the count left-aligned in its slot, so a 3-digit hold
shuffles the column.

That the space-between case is now a *failing* test is the point of writing it:
the original was invisible to every numeric check in the file and took a
photograph to find.

`[MEASURED 2026-08-06]` One perturbation did **not** fail, and recording it is
cheaper than a successor re-deriving it: replacing `viewer_mode()`'s type guard
with a bare `VIEWER_MODES[v]` lookup leaves the suite at 990 passed. The guard
is redundant today — the table is a 1..3 sequence, so every junk value the spec
throws at it already misses. It is kept only to stop a future named key
(`VIEWER_MODES.full = ...`) becoming reachable as a string, and no spec can
currently tell the two implementations apart.

## The legend lives in the bottom band, and it is PERMANENT

`scripts/ui/phase-strip.lua` hands the whole key to the margin band every draw:

```lua
Margin.set_legend(PhaseStrip.legend_entries())
```

`legend_entries()` returns a constant — all 16 entries, built once at load, in
one canonical order, coloured from the same `COL` table the bars are drawn
from. `margin_panels.cpp`'s `DrawBand` lays them out as wrapping chips.

**It used to be derived from what was on screen, and the argument for that was
wrong on every number.** The comment read: *"a full legend does not fit — the
overlay surface the headless rig reports is 131px wide and 76 tall, one row is
11px, and fourteen rows is more than twice the height of the whole strip
area."* But 131x76 is the **headless fixture**; a real training window reports
~1136x662. And 11 was the character **advance**, not a row height — the real
line box is 26. (Conflating those two is the whole of the legend-overlap bug.)
The legend is also not on the overlay at all any more.

**Deriving it cost a mechanism.** A derived key *blinks* as phases come and go,
so it needed a 240-draw hold to stop rows popping in and out. A permanent key
cannot blink, so `LEGEND_HOLD`, `legend_hold`, `legend_held_rows` and the hold
bookkeeping were deleted with it — along with `legend_layout` and
`PhaseStrip.LEGEND` (the overlay chip geometry, flagged dead when the renderer
moved) and the derived branch of `legend_rows`. **About 20 specs went with
them**: they asserted on mechanisms that no longer exist, and a spec passing
against a deleted feature is worse than no spec. Five replaced them, plus one
that asserts the retired names are *gone* rather than merely unused.

**`[MEASURED 2026-08-06]` It is small enough, and that is photographed rather
than predicted.** `2026-08-06_12-03.png` shows all 16 chips in a **single row**
across a 1041px window — `startup … skipped` — and the user's verdict was "the
legend looks chill". The arithmetic in `MarginLayout.chips` is deliberately
conservative (it charges every character the widest digit advance, 8.0px), so
it predicts 1138px for one row where reality fits in ~1005px. The over-estimate
errs toward wrapping early, which is visible and harmless.

**The band did not grow.** The publisher stopped asking for a title line —
`margin.publish{ title = "" }` — which was costing a full line box plus padding
(26px). A key that lists every phase by name does not need a heading saying it
is about phases. Even in the wrapped two-row case the band stays inside
`MarginLayout.DEFAULT_BAND_PX` (52px), which matters because the band's height
comes out of the game's.

Switching it off is still the menu's job (`margin_legend` = "off"); permanent
means *not derived*, not *not disableable*.

`scripts/hooks/register-start.lua` drives the publication:

```lua
marginModule.attach(function() return globals.config.options end)
```

per LOGIC TICK, riding the frameskip service for the same reason `phase-feed`
does — the Lua hook table holds one function per address, so a second
`registerexec` on `MAIN_LOOP_POST_DISPATCH` would replace the service everything
else depends on. `register-exit.lua` calls `marginModule.detach()`; going quiet
**is** the restore, because the shell expires a publication after 8 ticks and
falls back to its own built-in arrangement.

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

## The mirror is checked at both levels

`scripts/probes/engine/verify_margin_geometry.lua` now answers two questions in
one run, and **both are `[MEASURED 2026-08-06]`: SUMMARY 13 passed, 0 failed.**

| | what it compares | result |
|---|---|---|
| check 1 | `ComputeLayout` vs `MarginLayout.compute` — the region rects | 0 regions disagreeing by >0.5px |
| check 2 | `DrawInputRow` vs `MarginLayout.columns` — the row's three fields | 0 drawn fields disagreeing by >0.5px |

Check 2 is new and it closes the gap this doc recorded: check 1 passed 6/6
while the row inside those regions was `space-between` with ~185px of black in
it. Region geometry was perfect throughout — the bug was one level down, where
nothing was looking.

**What makes it a check rather than a tautology.** Every x it compares is the
literal float handed to an ImGui draw call, captured *at the call site*
(`margin_panels.cpp`, the `probe->` writes; `MarginRowGrid` in
`margin_publish.h`), published through the existing `MarginGeometry` channel.
Nothing recomputes the grid for publication. The Lua side then *predicts* what
should have been drawn from `columns()` plus the mirror rule and compares — two
languages, two code paths, so the comparison can actually fail.

**It does fail, on purpose.** `GUTTER_PX` was changed 6 → 8 in the C++ alone
and the probe went red naming both columns, with the mirrored one moving −2
where the unmirrored moved +2 — a reflected gutter, which is what proves the P2
path is genuinely covered and not merely visited:

```
FAIL row grid: 6 drawn fields disagreeing with columns() by more than 0.5px
  left.dir_x:   drawn   8.00 vs columns()   6.00 (mirrored=false)
  right.dir_x:  drawn 118.00 vs columns() 120.00 (mirrored=true)
```

**One viewer mode, and that is a real limit.** `viewer_mode` is read-only from
Lua by design — the Input Viewer panel is its only writer — so the probe checks
the mode being drawn (`full`), names it in the output, and does not pretend to
cover the other two. Adding a Lua setter to make the probe prettier would break
the property the design rests on. The offline sweep covers all three on the Lua
side; **what nothing covers is the C++ renderer in `motion` or `timing`** — set
the mode in the Input Viewer tab and run again to check one of those.

### Two hazards found on the way, both worth keeping

**`[RETRACTED 2026-08-06]` "The incremental build produces a mixed-layout
binary" was WRONG, and how it was got wrong is the useful part.** This doc
briefly claimed that changing `margin_publish.h` left ~26 stale objects built
against the old `MarginGeometry`, and prescribed a `find obj -path
"*burner/lua/*" -delete` purge.

None of it was true. The "~26 TUs" came from `grep -l margin_publish.h` over
`src/`, which matched **a comment** in `lua_engine_internal.h` — the file
mentions the header in prose and does not include it. The prescribed purge was
therefore wrong in both directions at once: it deleted 26 objects that never
depended on the header, and missed `input_history_panel.o`, which does (it
includes `margin_publish.h` directly and is not under `burner/lua`).

The build was right the whole time. Measured by touching the header and reading
what `make` schedules — the `.d` files are the authority, not a grep:

```
$ touch src/burner/margin_publish.h && lemalta build
Compiling burner/lua/lua_margin.cpp
Compiling burner/margin_publish.cpp
Compiling intf/video/win32/vid_imguioverlay.cpp
Compiling intf/video/win32/input_history_panel.cpp
Compiling intf/video/win32/margin_panels.cpp
```

Exactly the five real dependents, which is exactly what
`grep -rl margin_publish obj --include='*.d'` lists. No purge is needed. If you
ever do want to force one, that grep is the exhaustive form — but the honest
finding here is that **an empty `grep` result and a matching `grep` result are
both claims until you check what they matched.**

**`[MEASURED]` The probe's overlap check used a double-precision tolerance on
single-precision numbers.** As committed it failed 1/6 on a 1041px window with
`right overlaps the game: region 757.07,0.00 … vs game 283.93,0.00 473.14x…` —
and 283.93 + 473.14 *is* 757.07. `MarginGeometry` publishes float; one float32
ulp near 757 is ~9e-5, while `MarginLayout.EPS` is 1e-6. A shared edge read as
an intrusion. The overlap test now uses the same half-pixel tolerance the rest
of the probe reasons in, and measures penetration *depth* so the message can
distinguish "overlaps" from "overlaps by 0.4px".

## What is still open

- **`[OPEN]` the C++ renderer has only been checked in the `full` viewer mode.**
  `motion` and `timing` change what a row contains, and no probe has seen either
  drawn. The Lua module's side of them is swept offline.
- **`[OPEN]` the emulation sometimes halts mid-run, and it is NOT a flake.**
  An earlier revision of this doc and of the probe header called it one and
  said to retry; that was wrong, and a recorded "just retry it" trains the next
  reader to retry through a real defect. Bisected 2026-08-06:

  | evidence | finding |
  |---|---|
  | per-frame trace | the log ends at `# frame 16/90 sampled, advancing` — it stalls **inside `emu.frameadvance()`**, after that frame's sampling completed |
  | timeout evidence | five live windows, screenshot of a normal match with both margins drawing; two stalls gave pixel-identical shots. The ImGui shell keeps presenting the last frame — **emulation stopped, presentation did not** |
  | timings | flat: 5/10/20/30/40/60 frames all finish in 3–4s wall. Not a growing curve, so not accumulation |
  | monotonicity | none: 45 frames stalled, 60 passed. So not a frame-count threshold, and no knee to find |
  | where | both traced stalls were **early** — frame 16 of 90, frame 17 of 40. Not what a uniform per-frame hazard looks like; ~frames 15–20 is where to look. Not deterministic there: 20/30/40/60/90-frame runs all pass through that window repeatedly |
  | rate | 1 stall in 11 runs at 90 here, 1 in 2 at 40; 3 consecutive at 90 on another machine. Rig-dependent, and too small a sample to rank frame counts |

  It is **below the probe**: a control run of the committed probe against the
  committed build stalled identically. The comparison code is not implicated.
  The probe now advances only `MIN_SAMPLES + 10` frames — justified purely
  because every frame past the sample floor buys no evidence (the layout is
  static, so each frame's comparison is identical), **not** as a fix for the
  stall, which a 40-frame run meets just as readily. What does help is that it
  now logs one line per frame, so the log alone says whether it stalled in the
  emulator or failed a check:

  ```
  # frame 17/40 sampled, advancing     <- last line, no SUMMARY = emulation halted
  ```

  **The cause has been characterised, not found**, and it is outside phobos.
- **`[OPEN]` the compact group has never been photographed.** The button-field
  fill, the new gutters and the 152px width are verified by arithmetic against
  the drawing, not by eye.
- **`[OPEN]` the `fbneo-rr` checkout's generated Lua API reference needs
  regenerating** for the `margin.*` entries — now including `rows` and
  `viewer_mode` on `margin.layout()`. It is built from the `@luadoc` comments,
  which are written; the generator was not run.
