# Handoff: the live phase visualiser, and the reversal seam

State as of 2026-08-04. Everything below is committed on `main`; **two commits
may still be unpushed** (`8829335`, `c486db2`) — an SSH key expired mid-session,
retry `git push fgc main`.

Read §4 first if you are short of time. It is the part most likely to save you a
day, because it cost one.

---

## 1. What ships, and what it is verified against

```
scripts/state/anim-block.lua    pure block walk, read_byte injected
scripts/state/phase-model.lua   pure; role dispatch, lanes, actionable, advantage
scripts/state/phase-feed.lua    publishes per TICK, frameskip-shaded
scripts/ui/phase-strip.lua      the same stream, drawn over the game
```

Wired in `scripts/hooks/register-start.lua`, so `lemalta training --alongside`
brings all of it up. **Alt+L** opens the second window; find the tab by NAME —
the docks are rearrangeable, so no position is stable.

| claim | evidence |
|---|---|
| the `+0x00` frame-duration byte is right | **516 frames, all 15 characters, 0 wrong** (`verify_anim_dwell.lua`) |
| a `0x40` terminator is spent for duration **+1** | 88 of 88 loop-backs, cast-wide; mechanism visible (`ANIM_TIMER` counts `…1, 0`) |
| attack phases reach the panel per tick | 10 of 15 characters, 0 wrong on both boundaries (`verify_phase_lanes.lua`) |
| the defender's countdown | **20 walking ticks, 20 exact; 14 pinned, 0 claimed exact** (`verify_defender_lanes.lua`) |
| attacker's actionable == `block_end` | `IS_ATTACKING` run 12/12, 28/28, 36/36, delta 0 — **but see §4.3** |
| ROM tables vs published data | 10/10 Demitri anchors + 501 cross-character agreements (`--check-phases`) |

```bash
lua scripts/tests/run.lua                            # 636
python3 tools/box_tables_from_rom.py --check-phases
python3 tools/doc_links.py && python3 tools/deps.py --check
```

**Frame advantage exists** (`PhaseModel.advantage`) and is specced, but is **not
wired to the panel and never run live**. `moves-panel.lua:810` still prints
"NOT frame advantage", which is now false.

---

## 2. Open, in order of value

1. **Five characters fail `verify_phase_lanes`** — Aulbath 99/115, Anakaris
   27/79, Felicia 25/89, Jedah 20/95, Lei-Lei 17/98. Four chain **two animation
   blocks** in one attack (Aulbath `0x1DA89C → 0x1DAA20`); the model walks the
   block under the cursor and cannot see the second coming. **Felicia chains
   nothing and still fails**, so chaining is not the whole cause. Next step:
   `VSAV_LANE_DUMP=1` and see *where* in the run the delta starts.
2. **Wire frame advantage to the panel**, and retire `moves-panel.lua`'s
   `project()` — it has no curve-walk gate at all and never applied the
   blockstun/pushback overlap its own comment promises. One caller plus specs.
3. **Verify `freeze + #curve`** on the tick clock. It is the defender's pinned
   figure, offered NOT exact because Phase 31's log gives 19 where the truth was
   17 — and that log was on the doubled clock.
4. **`0x022478`** — see §3.
5. **Legibility in real play.** Colours and rows were judged from held frames
   (`playground_hold_attack.lua`, `VSAV_HOLD=1` on the defender probe). Nobody
   has read the strip mid-combo.

---

## 3. The reversal seam — what is real and what is a label

Chased as a candidate "is this player actionable" oracle. **It is not one**, and
the useful part of this section is how that was established.

**Verified, from instructions:**

- `0x024ADA` writes `ACTION_STATE = 0x02020400` and clears `+0x117`, `+0x118`,
  `+0x18E`, `+0x184`, `PUSHBLOCK_COUNTER`, `TECH_HIT_TIMER`. Reached once, by
  `bra.w` from `0x024A54` — block state 2, when the pushback curve reports done.
- `0x0290FE` compares `ACTION_STATE` against `0x02020400`, then `0x0200`, then
  excludes Status 2 ∈ {`0x0E`, `0x10`, `0x12`}.
- **`0x0290FE` has 0 direct callers** and appears **nowhere as an absolute
  longword** in either image view. Scan validated against a control
  (`0x027DE4`, 4 callers, including one read by hand).
- **`+0x174` (REVERSAL): 13 writes, 3 reads.**

**The `+0x174` ratio is the finding.** A flag meaning "this player may act"
would be read everywhere — input handling, every special gate. This one is set
at thirteen state-completions and consumed at three sites, two of them
per-character move code (`0x0416EE`, `0x041800`). **One shared-engine reader
remains: `0x022478`.** Same shape as `+0x23`, and the same rule applies — *the
consuming state decides the meaning*. So "reversal frame" most likely means what
it literally says: the window for a **reversal input**, not general actionability.

**`[ANNOTATION]`, not established** — these are investigatory Ghidra labels and
two of them literally read *"Write Reversal R-Frame. When?"*:

- that the ~15 "Write Reversal R-Frame" sites are one uniform mechanism
- that `0x0290FE` means "can act"
- that `0x0290FE` is **dead**. Zero absolute references is not proof: a
  PC-relative jump table stores *offsets*, and neither scan shape can see one.
- that `0x02020400` is the actionable moment. `wakeup-decoded.md` §11 already
  records a mashing player acting **2–3 ticks after** it, never before.

**Next step:** read `0x022478`. It is offline, it is one routine, and it decides
what `+0x174` is for.

---

## 4. What went wrong, four times, and it was the same thing

Written at length because the pattern repeated within one session and the
individual mistakes are less useful than the shape.

**The shape: taking an inherited artifact at face value instead of asking what
it actually measures or says.**

### 4.1 A stale summary beat the working log

`hit-interactions-handoff.md` presented a 20/30/38-tick "post-curve gap" as
measured fact. `move-record-notes.md` **Phase 30** had already deleted it —
*"the defender becomes actionable exactly when the pushback curve is exhausted…
four phases of looking for one found nothing"* — and the figure came off a
stream firing ~1.937× per logic tick.

Cost: most of a day, including a ROM hunt that excluded two candidate mechanisms
for a quantity that does not exist. It also shipped: `phase-model.lua` drew a
`then a gap` lane and therefore **withheld a defender countdown it already
held**.

**Rule: when a handoff and the working log disagree, the log wins.** The handoff
is a summary and summaries go stale. This is now written into that handoff.

### 4.2 The commit log answers "has this been done?"

`39d740b` (*"Attack recovery found: it was never a move-record field"*) had
already solved attacker recovery and named its two blockers. **Both were removed
earlier the same day without realising they were the named blockers** — the
`+0x01` terminator rule, and re-keying `_anim_windows` by block address, which
is literally Phase 21's own recommended fix.

**Rule: `git log --grep` before investigating. `re_search.py` covers
annotations, not intent.**

### 4.3 An inherited instrument answered a different question

`investigate_attacker_actionable.lua` used *"hold UP, watch `AIR_STATE` flip"* as
ground truth. That measures **when a jump comes out** = actionable + prejump.
Prejump is per-character (4 for 14 of 15, 3 for Anakaris) — so three runs went
into subtracting a confound instead of replacing the instrument.

Worse: **Anakaris floats.** Holding up does not flip `AIR_STATE` the way it does
for anyone else, so his numbers measured his float. Discarded, not explained.

`IS_ATTACKING` clearing has no such confound and gave delta 0 immediately.
**But that is a weaker result than it looks** — `IS_ATTACKING` and `block_end`
are both driven by the animation cursor, so agreement is partly structural. The
strongest available test is a **double-tap**: press the same normal twice, and
measure input-edge to input-edge. Its confound is input latency, which is
already measured per rep as `started`. That has not been run.

### 4.4 A check that measured itself

The bit-7 census scored every multi-box window and reported **153 of 154
"against"** — which reads as decisive refutation. Bit 7 is on 9% of records, so
151 of those windows contained no bit-7 box at all: *the hypothesis says nothing
about them*. Only **3** windows in the whole roster can test it.

**Rule: before believing a lopsided result, ask how many cases could have gone
the other way.**

### 4.5 Two smaller ones, same family

- **`git add -A scripts/`** swept another session's uncommitted
  `training_settings.json` into an unrelated commit. Undone in `bd68ac7`. Stage
  by name.
- **A scan that finds nothing needs a control.** The caller scan got one; the
  first `+0x174` scan did not, reported 0 writes, and was wrong — for
  `move.b #imm,(d16,An)` the displacement is at `i+4`, not `i+2`.

### 4.6 One rig fact worth more than it looks

**A second FBNeo instance on another display blocks every headless run.** It
stalls inside `Dev.begin`'s settle with `wined3d_swapchain_resize_buffers
Something's still holding back buffer 0`, and looks exactly like a hang in your
probe. Cost three runs before `lemalta status` named it. Never run two.
