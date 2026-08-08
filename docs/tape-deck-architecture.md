# The tape deck, and the services under it

What the deck is, what it stands on, and which of those things are load-bearing.
Written 2026-08-08, after the deck, the scrub seam and the machine-jump policy
all landed in one night. Every claim here is cited; where something is not yet
measured it says so.

**Read this before changing anything in `scripts/ui/transport.lua`.** Most of the
deck's constraints are not visible in its own file — they come from what the
emulator exposes and from two stores that answer different questions.

---

## 1. The one-paragraph version

The deck is a small floating ImGui plate that drives a *rewind ring* (machine
states, one per frame) and a *macro store* (inputs, one row per frame), joined on
the frame number. Everything it can do is a primitive the emulator already
exposed; the deck's own job is deciding **what is safe to offer** and **saying
what actually happened**. The hard parts are not the buttons — they are that the
two stores use different clocks, that a rewind is a different kind of event from
a savestate load, and that nothing may write the pad.

---

## 2. The layers

The discipline throughout: **a pure model decides, a thin adapter binds it to the
emulator, a surface draws it.** That split is why a rule can be checked offline —
`docs/measurement.md`'s whole argument — and it is the reason the suite can catch
a width bug before a pixel exists.

```
  surfaces        transport.lua (the deck)   scrub-click.lua   the band
                          |                        |             |
  adapters        puppet.lua        scrub-live.lua      machine-jump.lua
                          |                        |             |
  pure models     macro-take.lua    scrub.lua    margin-layout.lua  phase-model.lua
                          |                        |             |
  services        macro.*    rewind.*    emu.*    imgui.*    margin.*    config.emulation
                                   (C++ Lua bindings, fbneo-rr)
```

Sizes, so the shape is honest — this is a small system, not a framework:

| module | lines | role |
|---|---|---|
| `scripts/ui/transport.lua` | 1253 | the deck: keys, lamps, layout, all its own decisions |
| `scripts/core/machine-jump.lua` | 410 | what a machine jump COSTS |
| `scripts/state/macro-take.lua` | 370 | the take model and the frame join — game-agnostic |
| `scripts/hooks/machine-jump-policy.lua` | 229 | which consumer learns about which jump |
| `scripts/state/scrub-live.lua` | 231 | scrub bound to the real ring |
| `scripts/dev/puppet.lua` | 202 | the record driver |
| `scripts/state/scrub.lua` | 198 | landable / near / gone / unknown — pure |

---

## 3. The services it stands on

All of these are C++ Lua bindings in `fbneo-rr`. The deck consumes them; it owns
none of them.

### `rewind.*` — the STATE store

Whole machine snapshots, **one per frame**, roughly 900 of them ≈ 15 seconds,
RAM-resident, FIFO. It was armed in every build and phobos called it zero times
until this work.

`configureseconds` · `count` · `depth` · `current` · `oldest` · `newest` ·
`has(frame)` · `seek(frame)` · `seeknearest(frame)` · `step(delta)` ·
`secondsheld` · `secondscapacity` · `statesize` · `bytesused` · `bytescapacity`

**There is no replay in this surface.** Every binding is state. `seek` restores a
snapshot and the game runs **live** from that instant — which is why the deck's
rewind key is named REVIEW rather than REPLAY (§7).

### `macro.*` — the INPUT store

38 bindings. One row per frame, keyed to `base_frame()`.

`get_row(i)` · `set_row(i, t)` · `row_count` · `duplicate_row` · `delete_row` ·
`record` · `record_frames(n)` · `record_limit` · `record_remaining` · `stop` ·
`play(loop)` · `seek(row)` · `save(path)` · `load(path)` · `new` · `clear` ·
`trim_beginning` · `trim_end` · `capture_last_frames(n)` · `is_recording` ·
`is_playing` · `base_frame` · `frame` · `anchor_diff` · `timing_key` ·
`live_timing_key` · `timing_mismatch` · `set_open(from, to, player, on)` · …

Two of these exist specifically to catch a take being wrong about the machine it
is loaded onto, and both are worth using rather than trusting a row count:

- **`anchor_diff()`** — compares the stored anchor's bytes against a snapshot of
  the live machine.
- **`timing_mismatch()`** — the take was recorded under a different timing regime
  than the machine is in now.

### `emu.*`, `config.emulation`

`emu.framestep()` (added 2026-08-08), `emu.frameadvance()`, `emu.frame_confirmed()`.

`config.emulation.paused` and `.pausereasons` — **the pause arbiter's own six
reason bits** (`fbneo-rr/src/burner/win32/burner_win32.h:279-284`). The deck's
`HELD` lamp reads them so it can say *who* paused, not merely *that* something
did. A paused emulator with nothing on screen explaining it reads as a hang.

### `margin.*` — geometry, and the read-back principle

`margin.layout()` returns **what the shell actually drew**, not what Lua asked
for: per region `want` / `reason` / `clamped`, and for the tape `track_x`,
`track_w`, `centre_x`, `tape_y`, plus the origin.

This is how the deck positions itself against the tape without a widget, and how
probes check drawn-against-intended instead of recomputing and agreeing with
themselves forever.

> **The coordinate trap, paid for once.** `track_x` / `track_w` / `centre_x` are
> **absolute**; `tape_y` is **relative to `origin_y`**. Read as absolute, every
> hit-test lands above the band — indistinguishable from "the click is not being
> read". `scripts/ui/scrub-click.lua`'s header carries the full note.

### `imgui.*` — and its hard ceiling

`register` · `Begin` / `End` · `Text` · `TextColored` · `Button` · `Checkbox` ·
`Selectable` · `SliderFloat` / `SliderInt` · `InputText` · `SameLine` ·
`Separator` · `Spacing` · `SetNextWindowPos` / `SetNextWindowSize` · `Image` ·
`GetMousePos` · `IsMouseClicked` / `IsMouseDown` / `IsMouseReleased`

**22 functions, and not one is an `ImDrawList` primitive.** There is no
`PushStyleColor`, and `imgui_Begin` takes no window-flags argument. So from Lua
the deck can draw text and buttons and nothing else — which is why its key faces
are ASCII and why it is a titled, draggable window rather than chrome.

`GetMousePos`/`IsMouseClicked` are gated by `imgui_require_in_render`, so the
only place a pointer can be read is inside an `imgui.register` callback — the
same ImGui frame and context the margin panels draw in. That shared origin is
what makes hit-testing against the published track rect valid at all.

> `GetMousePos`'s own luadoc says "same coordinate space as `gui.hires*`". That
> is **right about scale and wrong about origin** — every `gui.hires*` draw adds
> the game image's rect origin. `[OPEN]`, recorded against `lua_imgui.cpp`.

---

## 4. The two stores answer different questions

This is the single most important thing to understand before extending the deck.

| | rewind ring | macro store | timeline recording |
|---|---|---|---|
| holds | whole machine states | inputs | 25 bytes/side of observed state |
| cadence | one per **frame** | one row per **frame** | one per **game tick** |
| depth | ~900 ≈ 15 s | a take | 18,000 ≈ 5 min |
| can move the machine | **yes** | no | **no** |
| portable to another game | yes | yes | **no** — see §8 |

*"Can the machine go here"* is the ring's question and only the ring's. *"What was
pressed"* is the macro's. *"What was true here"* is the recording's, 20× further
back. **Neither of the latter two can move anything**, which is why a playhead
addresses the ring and nothing else (`phobos 0e89d94`).

### Frames are not ticks

One frame is **one to two logic ticks** above `game_speed` 0. This is the source
of more defects in this area than anything else:

- It is why `scrub.lua` has a **`near`** state at all — the ring is frame-granular
  while the tape is tick-granular, so at `game_speed` 8 about one cell in four has
  no state behind it, and at 14/15 about one in two.
- It is why **"macro row `r` is ring index `base + r`" is FALSE.** That was true
  until `fbneo-rr 5b72e0994` ("sample the game's tick, not the emulated frame",
  2026-08-02) and is false above speed 0, where the ring gains one to two samples
  per frame while a macro gains one row. **It tested clean everywhere because
  every harness pins `game_speed` 0** — the one setting where the two agree.

**Join on the frame NUMBER, never an index.** `macro-take.lua` implements it:

```
base_cframe = emu.frame_confirmed() - (macro.frame() - macro.base_frame())
row r       = every sample whose frame == base_cframe + r
```

Not the edge frame itself: which row the edge lands on depends where in the frame
you stand, and `macro.base_frame()`'s own doc says so.

Also `[MEASURED]`: **macro arming is deferred with 2–4 frames of non-constant
latency**, because `MacroRequestRecordBounded` takes an anchor savestate that must
happen between frames.

---

## 5. `scrub.lua` — the model that says no

Four states per tick, decided **before** any click:

| state | meaning |
|---|---|
| `landable` | the ring holds this exact tick; you land where you pointed |
| `near` | the ring holds the frame but this is a later tick in it — you land early, **by a known amount** |
| `gone` | aged out of the ring; nothing to seek to |
| `unknown` | no frame stamp; we cannot say |

`unknown` and `gone` are deliberately distinct. Collapsing them turns "I don't
know" into a claim, which is the failure the module exists to prevent — and it is
why `Margin.SCRUB_CODE` reserves `0 = unknown`, the value an unwritten byte
already holds.

`rewind.seeknearest` used bare **always succeeds and never tells you it moved
you**. `Scrub.plan` exists so a caller can say *"landed 2 ticks early"* instead.

A related invariant, `[MEASURED 2026-08-08]`: **the tick you are on is not
rewindable.** `RewindCapture` runs at the top of `RunFrame`, before `SpecStep`, so
while a frame is being drawn the ring does not yet hold it and the newest cell
classifies `gone` — correctly. A coverage count taken *after* the loop sees it
captured and says `landable`. Both are right about their own instant; three specs
pin this so the permanent `gone` pixel at the playhead is not "fixed" into a lie.

---

## 6. The machine-jump seam

`rewind.seek` originally fired **no callback at all**, while a savestate load ran
`SavestateHooks.registerLoad` and reset **thirteen** things. A scrub does the same
violence to the timeline and told none of them.

Firing `registerload` on a seek was not the fix — it also closes the menu,
re-enables both players and reloads config. A seek is *"the timeline broke"*; a
load is *"a foreign state arrived"*. Same invalidation, different consequences.

So a jump carries **three facts about what survived it**
(`scripts/core/machine-jump.lua:112`):

| | `history_survives` | `anchors_survive` | `session_survives` |
|---|---|---|---|
| savestate load | no | no | no |
| **rewind seek** | **yes** | no | **yes** |

**A reason must declare all three before it can be announced; an undeclared reason
raises.** That is deliberate: a reason *string* plus a switch in ten files means an
eleventh reason silently skips whoever did not learn about it, with nothing going
red.

`scripts/hooks/machine-jump-policy.lua` is the whole policy on one screen —
twelve-odd consumers, each subscribing to the fact it depends on. Registration
order is dispatch order.

> `rewind.registerseek(fn)` is deliberately **not** hung on `RewindSeek()`:
> `RewindInspect`/`RewindScan` call that up to `count` times and restore, so a
> callback there would announce hundreds of jumps across a window that ends where
> it began. It fires from the five seek bindings, only when the machine moved.

---

## 7. What the deck refuses to do, and why

**It does not replay inputs.** `scripts/hooks/register-before.lua:132` makes
MacroLua playback mutually exclusive with every dummy trainer by `if`/`else`, and
a third writer of the pad cannot be expressed there. That is the `input
arbitration` thread, deliberately **not started**, deferring to
`.planning/ROADMAP.md`'s 8 evidence-first phases — because running both plans
produces two arbiters.

The consequence is a naming decision, not a missing feature: the rewind key is
**REVIEW**, the cassette deck's own word, with a permanent line reading *"rewinds
and runs LIVE — you drive; recorded inputs are NOT replayed"*. A spec case rejects
any un-negated "replay" in that wording. **A button labelled "replay" that
silently produces a different outcome is the worst kind of lie for a training
tool.**

**It pauses instead.** Pause-on-scrub (`ScrubLive.pause_after_seek`, through
`GameLoop.requestPause()`) satisfies "the player shouldn't be able to input new
inputs at first" *by construction* rather than by mechanism — a paused game accepts
none — and it needs no arbiter. Resume is the emulator's own pause key; no eighth
hotkey was added.

---

## 8. Known gaps

- **The observed-state recorder is not portable.** `vsav_timeline_record.cpp:102`
  gates on a hardcoded allowlist of seven VSAV romset names, and its sample is 25
  bytes a side of VSAV RAM. The macro half and the frame join *are* general
  (`macro-take.lua` is in the agnostic baseline). **So Puppet cannot yet be the
  general utility it is meant to be** — a Puppet on `vsav.record*` would claim
  general and only work for VSAV, discovered by whoever tries the second game.
  The order is recorded in `fbneo-rr/TODO.md`: extract a driver-neutral
  `TakeRecorder` (ring, frame+tick stamping, dedupe, save/load guard — none of it
  VSAV-specific), then a per-game sample descriptor and tick source, then the
  coordinator, then the surface.
- **The deck cannot draw chrome** (§3). "Cute retro" ultimately wants a C++ deck
  drawn like `margin_panels.cpp`'s `DrawBand`.
- **`[OPEN]` nothing on screen says why the machine paused after a scrub** beyond
  the `HELD` lamp's reason bits.
- **`[OPEN]` "replays inputs incorrectly"**, reported live and not yet explained.
  Two unmeasured candidates: `emu.framecount()` does not go back on a seek, and
  MacroLua is not told a jump happened — and cannot be, because
  `stop_macro_playback` is reachable only through the table `registerBefore()`
  returns.

---

## 9. If you are extending it

1. **Put the decision in a pure module** and let the deck call it. Anything that
   can only be checked by running the emulator will not be checked.
2. **Ask which store your question belongs to** (§4). If the answer is "both",
   join on the frame number.
3. **Make absence distinguishable from a claim.** `unknown` ≠ `gone`; an empty take
   ≠ a missing binding; a check that passes on an empty table checks nothing.
4. **Say what you did.** The band prints `narrowed` when clamped and names the
   sides when dropped; the deck's `HELD` lamp names who paused; `Scrub.plan`
   returns how many ticks early it will land. Silence is the defect this whole
   subsystem keeps being fixed for.
5. **Perturb every check once.** A check that cannot fail reads exactly like a
   passing one.
