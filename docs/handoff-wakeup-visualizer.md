# Handoff: the tick-native wakeup visualizer

State as of 2026-08-02. Everything below is committed, pushed and green:
phobos `main`, fbneo-rr `master` (observable rollouts merged, `83d3453d4`),
488 tests passing, `verify_dasm --check` OK, `wakeup_tables_from_rom --check` OK,
`tools/doc_links.py` OK.

**Read this first if you are picking the work up.** Sections 1-3 are what
exists and why; section 4 is what to do next, in order of value; section 5 is
the list of things that are still wrong or unknown, which is the part most
likely to save you a day.

---

## 1. What this is for

The goal was to *see* wakeup state — knockdown to actionable — as a timeline.
A panel already existed (`fbneo-rr/src/intf/video/win32/vsav_timeline_panel.cpp`,
Alt+L) and it was wrong in three structural ways: it sampled once per
`RunFrame` and so lost ~21 of 85 logic ticks at turbo; its model described the
BLOCK machine (`MOVE_SUBSTATE 2`, the pushback curve) and had no concept of a
knockdown or a roll; and its clock came unstuck on rewind.

So this is a rebuild of capture and model, with the panel to be fed later.

**The rule that shapes everything: the tick is the unit of time.** VSAV computes
one to two logic ticks inside one emulated frame. Anything sampled per frame is
structurally blind to the ticks that are computed and never drawn, and those
ticks are most of what a wakeup timeline is made of.

---

## 2. The pieces, in dependency order

| file | what it is |
|---|---|
| `fbneo-rr` `spec_rollout.{h,cpp}`, `lua_memory.cpp`, `lua_debug.cpp`, `lua_spec.cpp`, `lua_fba.cpp` | **observable rollouts** — `spec.rollout{hooks = true}` + `emu.in_rollout()` |
| `scripts/state/observers.lua` | declarative watch registry, resolved against `memory-map.lua` |
| `scripts/state/wakeup-rom.lua` | GENERATED ROM constants (`tools/wakeup_tables_from_rom.py`) |
| `scripts/state/wakeup-model.lua` | pure state → concurrent lanes + an actionable claim |
| `scripts/dev/recorder.lua` | per-TICK capture, two drivers (rollout / live) |
| `tools/timeline.py` | renders a recording: terminal strip or standalone HTML |
| `tools/roll_handlers_from_rom.py` | extracts all 11 per-character roll handlers, gated |

Probes: `verify_recorder_ticks.lua` (coverage), `record_wakeup.lua` (the
artifact), `record_animation_roll.lua` (the second roll kind),
`verify_roll_timeline.lua` (yesterday's live roll measurement).

Specs: `observers_spec`, `wakeup_model_spec`, `recorder_spec`, all registered
in `scripts/tests/run.lua`.

### 2a. Observable rollouts — the enabling change

A rollout already did "copy the whole machine and simulate" (`SpecSaveTo` →
step → `SpecLoadFrom`), but every Lua hook was gated on `!SpecIsResim()` and a
rollout steps with `SPEC_RESIM`. That flag was answering two questions at once:
*"the script already reacted to this tick"* (run-ahead — a real reason to hide
execution) and *"this step is not on the confirmed timeline"* (a rollout — not a
reason; the script asked for these frames).

The fix is `fbneo-rr/docs/rollout-hook-visibility.md` option B: a depth counter, and
**exactly two** gate sites now reading `!SpecIsResim() || SpecRolloutObservable()`.
Rewind capture and the confirmed-frame counter stay suppressed. Default stays
silent.

Two things ship with it and must not be separated from it:

* **`emu.in_rollout()`** — without it a script counting hook firings silently
  includes rollout firings. That is the 2.000× error this project already
  retracted published durations over, in a new costume.
* **Forced `SPEC_LUA_OBSERVER`** for the rollout's duration, so a hook that
  MUTATES is refused by name rather than quietly undone by `SpecLoadFrom`.
  Consequence you will hit: **`Dev.hold()` is refused inside a rollout** (it
  re-pins game speed). Hold outside, never in the tick callback.

Acceptance: `fbneo-rr/dev-scripts/spec_observable_rollout.lua`, 14/14. It was
made to fail against the pre-change binary (0 passed, 1 failed).

### 2b. The measurement that justifies the whole thing

`scripts/probes/engine/verify_recorder_ticks.lua`:

```
speed 0   60 ticks over 60 steps, counter span 60   -> 60/60
turbo     80 ticks over 60 steps, counter span 80   -> 80/80   (1.333 ticks/frame)
```

The C++ recorder scores 64 for 85 in that same regime. **Speed 0 cannot fail
this check** — one frame is one tick — and speed 0 is what `Dev.begin` pins by
default, so always run the turbo leg.

---

## 3. What is known about the game

Full detail in `docs/wakeup-decoded.md` §11-12 and `docs/dasm/roll.asm`, which
carries byte-verified listings plus line-by-line annotation.

### The chain

```
MOVE_SUBSTATE 4    knockdown       0x024B24   8 phases on LANDED_STATE
MOVE_SUBSTATE 10   downed/getup    0x024E5C   dispatches PER CHARACTER
<character>        roll handler    0x0BD47A[char_id]   4 phases
```

Two silent handoffs worth knowing: `0x027D52` (Ghidra calls it `Air_Hit`) is
what sets `MOVE_SUBSTATE = 10`, and its `move.l` writes four bytes whose last
one **is** `LANDED_STATE` — so the next machine enters at phase 0, not the 8 it
was left at.

### Verified timings, Demitri 2HK on Morrigan

```
no roll   36 ticks to actionable  = 10 down + 1 dispatch + 25 getup
roll      55 ticks                =  9 down + 2 dispatch + 24 slide + 20 recovery
```

Live-measured (`verify_roll_timeline.lua`, 23 checks), and the model reproduces
both from ROM tables without being told the answer.

### TWO roll implementations

```
kind = timer      0x039112 (Morrigan), 0x04DB5A (char 14)
                  phase 4 arms +0x26 = 24, phase 6 counts down. FIXED slide.
kind = animation  0x024EA4, shared by ids 4, 6, 9, 10, 11, 15
                  phase 4 arms nothing; phase 6 does X_POS += X_VELOCITY and
                  exits when ANIM_NEW_FLAG goes negative. Slide = ANIMATION.
```

**Measured: Zabel slides 20 ticks against Morrigan's 24.** Slide length is
per-character; no single constant covers the cast. Id 11 in that group is
Random Select — a select-screen slot, not a fighter — so the shared handler
serves five real characters: Zabel, Anakaris, Aulbath, Sasquatch, Jedah.

---

## 4. What to do next, in order of value

1. **One capture of Aulbath's roll, to settle the slide for four characters.**
   ~~Sum Zabel's block offline~~ — **done**, see `wakeup-decoded.md` §14. His
   block `0x16E37A` sums to exactly the measured 20, and the mechanism is now
   known: frame flag `0x80` is the sign bit `ANIM_NEW_FLAG` goes negative on,
   and it stops the slide without spending its own frame.

   It did **not** generalise. Zabel's block has one segment, so "one cycle" and
   "run to the `0x80`" are the same number for him and differ for everyone else
   (24 vs 27–90). H1 (one cycle) gives a uniform **24** — exactly the literal
   Morrigan's timer hardcodes, which is a good story and not a measurement.
   **Run Aulbath**: 24 vs 90 cannot be mistaken for sampling noise. The probe
   is parameterised — `VSAV_ROLL_CHAR=aulbath` — and gates on the LOADED
   character matching the requested one, so an env var that does not survive
   Wine fails by name instead of silently re-confirming Zabel.
   Do **not** pick Jedah (24 vs 27 — three ticks, inside known frame-boundary
   artefact range) and do not pick Anakaris (unique anti-pursuit wakeup; his
   block is three `0x40` segments, so he is the likeliest exception, not a
   representative).
2. **Unblock the remaining nine handlers.** Two failure reasons, both real:
   `phase 4 arms 0 timers and phase 6 does not integrate` (4 handlers — likely a
   THIRD kind, decode one to find out) and `table too short` (4 handlers, whose
   dispatch tables yield fewer than four in-range targets).
3. **Resolve the airborne launch integration** (§5 below).
4. **Feed the C++ panel from the Lua model** and correct its `MOVE_SUBSTATE 10`
   label, which still says "air-hit reaction" and is the DOWNED state.
5. **A per-tick C++ recorder for LIVE play.** Observable rollouts do nothing for
   live capture, and the panel still loses ticks at turbo. This is ~5 lines —
   see §5's note on `CallLuaExec`.

---

## 5. Wrong, unknown, or easy to get wrong

**The airborne "delta 0" was a false confirmation.** `docs/wakeup-decoded.md` §9
reported launch 34 + bounce 11 = 45 against a measured 45. The per-tick
recording shows two arcs of **45 and 11** separated by 7 ticks of ground
contact. The bounce is right; the launch is not; the real total is 56. The old
probe measured only the first `AIR_STATE` run, and `34 + 11` coincidentally
equalled that run's true length. **The model now claims no airborne length.**
`[OPEN]` why the launch integrates to 34 — the bounce integrating correctly says
the integrator and record layout are both fine, so suspect the launch record
index or a velocity overwritten after `0x28386` loads it.

**`0x02020400`'s meaning is unsettled.** Measurably the actionable moment (a
mashing player acts 2-3 ticks after it, never before); `memory-map.lua` calls it
"hit". Key on the measured transition, and note the ambiguity.

**Do not trust these two labels.** Ghidra's `Air_Hit` at `0x027D52` misled two
sessions — it is the handoff to the downed state. And `MOVE_SUBSTATE 10` is the
DOWNED state, not "airborne hit"; corrected in `memory-map.lua`, still wrong in
the C++ panel.

**Only 2 of 11 roll handlers are decoded.** `wakeup-model.lua` rule 4 makes an
undecoded handler withhold its total while still projecting the down-time
(which comes from a shared table and is legitimately known). Keep that
property; it is tested, and the test was made to fail.

**The findings doc's claim that "there is no C++ exec-hook surface" is wrong.**
`m68k_set_pc_changed_callback(CallLuaExec)` (`src/cpu/m68000_intf.cpp:1198`)
already routes execution into the bridge on every instruction in every build,
and `CallLuaExec` (`:1063`) is a three-line function — a natural seam. A C++
consumer must self-gate on `SpecIsResim()` (the core knows nothing about
speculation) and dedupe on the tick counter moving forward, not on
`SpecConfirmedFrame()`.

**Two ROM-reading traps that produced clean, wrong data here.**
`struct.unpack('>i')` is already signed — running it through a sign-extend
helper as well flipped every negative acceleration and made every launch "land"
on tick 1, producing a plausible table. And the view rule below.

**Which ROM view, decided by addressing mode, not by judgement:**

```
lea 0x28ca0(pc),a0 ; move.b (a0,d0.w),...   -> read through A0 = DATA view
move.b 0x298f6(pc,d0.w),...                 -> PC-relative    = CODE view
```

The 68000 issues PC-relative reads in *program* space, so a table indexed off
the PC reads decrypted bytes. Both forms appear in this one feature. CLAUDE.md's
blanket "tables below `0x100000` are data" is right only for the first form.

---

## 6. Running things

```bash
lua scripts/tests/run.lua                        # 486, must stay green
python3 tools/verify_dasm.py --check             # byte columns vs ROM
python3 tools/wakeup_tables_from_rom.py --check  # generated tables vs ROM
python3 tools/roll_handlers_from_rom.py          # all 11 handlers + gate

lemalta test --alongside --lua scripts/probes/engine/verify_recorder_ticks.lua \
  --log recorder_ticks.log --marker RECORDER_DONE --timeout 250

python3 tools/timeline.py scripts/probes/wakeup/record_wakeup.ndjson
python3 tools/timeline.py scripts/probes/wakeup/record_wakeup.ndjson --html out.html
```

`--log` names the file lemalta POLLS; the script writes whatever its own
`Dev.begin{log=...}` says. A zero-byte log on timeout means they disagree.

Streams land beside the SCRIPT (FBNeo chdirs there), e.g.
`scripts/probes/wakeup/record_wakeup.ndjson` (gitignored — copy it out to keep it).

**Observable rollouts are on fbneo-rr `master`** as of 2026-08-02 (`83d3453d4`),
so a current build has them. If `spec.rollout{hooks = true}` seems to sample
once per frame, your binary predates the merge — `lemalta build` (~16s with
ccache).
