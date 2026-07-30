# RE harness tooling: three features to build

**For a fresh agent.** Three features that would materially improve the
reverse-engineering loop here. Each is grounded in a specific real failure
from the per-move-properties investigation (`docs/move-record-handoff.md`,
`docs/move-record-notes.md`) — the "why" sections are history, not
hypotheticals.

Read `CLAUDE.md` first. These features mostly exist to make its hardest-won
rules **structural instead of advisory**.

**Status: none started.** They're independent; 1 and 2 compose (2 renders
what 1 declares). Together they address the stated want: *"I'd like to view
any actions you're running and help confirm orders of operations in your
test harnesses."*

## Read before designing — most of this already half-exists

A survey was done specifically so you don't reinvent working code:

| Thing | Where | Relevance |
|---|---|---|
| `Investigate.run{watch=...}` | `scripts/dev/investigate.lua` (200 ln) | **Already does most of Feature 2's recorder.** Per-tick `watch` columns, stable column order, change-only recording, `streams:emit(name..".change", row)`, asserts `changes > 1`. Has **no** input driving, reps, or rendering. |
| `correlate.py` | `tools/correlate.py` | **Already a general NDJSON reader**: `--tag`, `--where f=v`, `--at N --window W`, `--join a b`, **`--diff tag`**. Feature 2's diff should extend this, not duplicate it. |
| `Harness.PROGRAMS` / `new_driver` / `drive` | `scripts/dev/harness.lua` | An existing step-list input abstraction (`{frames, {roles}}`). **No probe uses it.** Feature 1 should absorb/extend it. |
| `PHASES = {{name, ticks, keys}}` | `scripts/investigate_char_tables.lua` | The closest existing thing to Feature 1's declarative shape. Frame-count only. |
| `Streams` | `scripts/dev/streams.lua` | `:emit(tag, data)`, deterministic JSON, one line/record. Files land beside the log as `<log minus .log>.ndjson`; **gitignored** (evidence, not artifacts). |
| `state_path` / `CHARACTER_IN_SLUG` | `scripts/dev/harness.lua` | Savestate resolution + `require.character` auto-derivation. Already committed, not pending. |
| `fake-emulator.lua` | `scripts/tests/` | Richer emulator stub than ad-hoc globals; used by `sync_probe_spec` etc. |

**Hard constraint, learned the expensive way:** do **not** monkey-patch
global `joypad.set`. It was tried (`scripts/hitbox_fingerprint.lua:51`, and
`CLAUDE.md` repeats it) — patching it before the stack loads breaks startup
outright and samples zero frames. Any input recorder must be **a wrapper the
probe calls**, never a global replacement.

---

## Feature 1 — Declarative phase timeline, with a dry run

### Why

~25 `investigate_*.lua` files copy-paste the same skeleton and then
hand-roll a phase machine. Three costs, all paid this session:

1. **Order of operations is only reviewable by reading Lua.** Checking
   "does it hold the button before testing for the hit?" means reading the
   whole subscribe callback.
2. **Nothing prevents a frame-count settle.** `CLAUDE.md` has an entire
   section ("Don't settle-and-hope; gate on state the game publishes")
   because this silently measured the wrong window twice. It's a rule you
   must remember, not one the harness enforces.
3. **Validating a sequence costs a ~200s emulator run.**
   `investigate_special_record_probe.lua`'s `623P` sequence couldn't be
   checked at all without launching the game; its first four runs failed for
   unrelated reasons, so the sequence went unvalidated for a long time.

### What to build

`scripts/dev/timeline.lua`, phases as data. The required feature set is the
**union of what the four existing probes actually do** — don't design for
less, they'll just keep hand-rolling:

1. **Two advance modes** — `until_ = fn` (state predicate, the default and
   strongly preferred) and an explicit, greppable `Dev.after_ticks(n)`
   escape hatch so frame-count settling is a visible deliberate choice.
   **`until_` and `timeout` both mandatory.**
2. **Input spec computed per tick, not static.** Must cover: static roles
   (`{"right"}`), facing-dependent (blockstun probe picks left/right from
   `p1_facing()`), pulsed (`4 ticks every 20`), and budget-gated
   (`count.total < 4`). Support both the role vocabulary (`lp`, `right`) and
   raw FBNeo names (`"P1 Up"`) — `investigate_char_tables.lua` uses the
   latter.
3. **Sub-timelines** — `investigate_special_record_probe.lua` nests a motion
   `SEQUENCE` inside one phase. `Harness.PROGRAMS`/`drive` is already this
   shape; absorb it.
4. **Repetition** — reps over a list (`STRENGTHS`), with reset hook,
   savestate reload, per-rep clock origin, per-rep timeout producing a
   `timed_out = true` row, and mid-rep early abort (the `WHIFFED` path).
5. **Latch semantics + one-tick lag** — "record `t` the first time P holds";
   `prev`/`old` lag (three of four probes need it; the `box_id` bug was
   precisely a lag bug).
6. **Terminal reduction** — `results` array, formatted log table (currently
   hand-formatted per probe with `string.format("%-8s %7s …")`), one
   `streams:emit("<name>.result", {results=results})`, and completeness
   `Dev.check`s.
7. **Own the boilerplate** — `frameskip.registerStart()`, subscribe,
   `run.frame` increment, and `run.marker_emitted` (currently an *ad-hoc
   latch invented by caller scripts*, not initialized in `harness.lua`).

**`DRY_RUN=1` prints the plan and exits — no emulator.** This is the core
value:

```
$ DRY_RUN=1 lua scripts/investigate_move_advantage_sweep.lua
timeline: 3 phases x 3 reps (lp, mp, hp)
  1. settle          hold —              until after_ticks(10)     timeout 60
  2. close_distance  hold P1:right       until |p1.x-p2.x| <= 36   timeout 300
  3. attack          hold P1:<str> (4tk) until p2.hurt 0->1        timeout 200
```

Render `until_` legibly — accept an optional `desc` per phase, or capture
predicate source. A human should confirm ordering in seconds.

On timeout, fail naming the phase **and its gate's current value**: *"phase
`close_distance` timed out after 300 ticks; |dx| was 84, needed <= 36"* is
the message that saves the next session.

### Files
`scripts/dev/timeline.lua` (new), exported via `harness.lua`;
`scripts/tests/timeline_spec.lua` (new, **register by hand** in
`scripts/tests/run.lua`'s `specs` array); migrate **one** probe as proof —
`investigate_move_advantage_sweep.lua`, the most-used and most-phased.

### Acceptance
- `DRY_RUN=1` prints the ordered plan, exits 0, launches nothing.
- Migrated probe reproduces committed numbers: **Demitri LP startup=8
  atkrecov=18 hitstun=30 advantage=+12** (`move-record-notes.md`). A real
  regression test — use it.
- An impossible gate fails with phase name + gate value. **Make it fail on
  purpose once** (`CLAUDE.md`: "Verify that a check can actually fail").

---

## Feature 2 — Action tape: record inputs, render a timeline

### Why

**Already proven in ad-hoc form.** The `box_id` capture bug took three
attempts while reasoning blind about per-tick behavior. A crude trace
(`MOVE_ADV_TRACE=1`, still in `investigate_move_advantage_sweep.lua`) solved
it immediately — it showed `box_id` going `0x00 → 0x01` on the *exact* tick
`p2.hurt` flipped, which both explained the bug and proved the fix. Make
that throwaway a facility.

And: **nothing anywhere records what buttons a probe pressed.** 36 bare
`pcall(joypad.set, set)` call sites, zero recording. Drive a motion input
and there is no artifact showing whether the buttons went down in the
intended order. (`ui/inputHistory.lua` records the *human's* inputs at frame
cadence — it cannot see probe-driven input and is the wrong clock.)

### What to build

**a. Record — extend `investigate.lua`, don't reinvent.** It already has
per-tick `watch` columns with change-only recording and streams emission.
What it lacks is input. Add an input-recording wrapper (a function probes
call *instead of* `joypad.set` — **not** a monkey-patch, see the hard
constraint above) that records the pressed set per tick into the same row.

**b. Render — `tools/tape.py`:**

```
tick  phase           P1 input   p1.attacking  p2.hurt  p1.box_id
  33  attack          HP         1             0        00
  38  attack          —          1             1        01   <- p2.hurt 0->1
  49  observe         —          0             1        --
```

**c. Diff — extend `tools/correlate.py`, which already has `--diff`.** Two
runs of identical code disagreeing is per `CLAUDE.md` the cheapest possible
check, and is how a hitbox "regression" was caught as frameskip phase noise.
Make it one command.

### Constraints
- **Tick clock, not frame clock.** Probes sample the frameskip TICK stream
  (`frameskip.get_current_frame_frameskip_data():subscribe`). The tape must
  use tick indices from that same stream or it will silently mis-align with
  the probe's own numbers (`CLAUDE.md`: "Sample on the TICK clock").
- Change-only recording is already `investigate.lua`'s behavior; keep it, or
  a 600-tick run emits 600 rows.
- `.ndjson` is gitignored — tapes are evidence, not artifacts.

### Acceptance
- A tape from the migrated probe shows `box_id 0x00 → 0x01` on the tick
  `p2.hurt` flips — documented in `move-record-notes.md`, a known-good
  target to reproduce.
- `--diff` reports nothing for two identical runs; reports differences for an
  intentionally altered one.

---

## Feature 3 — Table-bounds and provenance guard

### Why — this is the current load-bearing blocker for the RE itself

Per-move records live in per-character tables **whose extent is unknown**.
Damage already done:

- A survey of "936 records" was used to claim `+0x0C`/`+0x0D`/`+0x19` are
  separable fields. Half of it was then **retracted**: divergence climbs
  6% → 16% → 32% → 35% with box id, consistent with reading past each
  table's end.
- The retraction is *itself* unsafe: verified specials also live at high ids
  (Demon Cradle is box id `0x25`). **"Past the table end" and "a non-normal
  move" are currently indistinguishable**, and both the claim and the
  retraction depend on separating them.
- Also unresolved by this: whether ES-ness is encoded as a strength byte
  (`+0x0C` is only `0/1/2` at low ids, but the `04/05/06` values live
  exactly where real ES/EX records would).

**One bounding attempt already failed — don't repeat it.** `+0x10 == 1`
holds for all 13 confirmed-valid records, but non-conforming records are
*interleaved* with conforming ones well inside the plausible range (Morrigan
ids `0x0D`–`0x0F`, `0x13`). Not a terminator. Recorded as a negative result
in `move-record-notes.md`.

### What to build

**a. Determine each table's extent.** Untried signals:
- The other four box tables live in the same per-character block, and for
  both characters checked the attack table is the **highest-addressed** of
  the five — so the next character's block start is an upper bound. Tighten
  from there.
- A count/terminator near the directory (`0x0BD97A + CHAR_ID*4`; see
  `tools/box_tables_from_rom.py` for the decoded `loadPlayerBoxes`).
- Cross-reference against box ids ever observed live.

**b. Expose:** `python3 tools/box_tables_from_rom.py --bounds`

```
Demitri   attack 0x093EF4   extent 0x26 records   (bound: next block @0x095B54)
```

**c. Guard reads** — out-of-bounds dumps must say so, not return
plausible-looking bytes:

```
$ python3 tools/ghidra_rom.py 0x094FF4 --record
WARNING: 0x094FF4 is Demitri box id 0x58, PAST the verified extent (0x26).
```

**d. Provenance** — emitted records carry character (**verified**, not
assumed), box id, table address, in-bounds status, and ROM-vs-live source.

### Files
`tools/box_tables_from_rom.py` (add `--bounds`; it already derives all 16
tables and has a `--verify` mode to imitate); `tools/ghidra_rom.py`
(`--record` gains the warning).

### Acceptance
- `--bounds` reports an extent for all 16 characters **with the evidence for
  each bound**, not just a number.
- Re-running the `+0x0C`/`+0x0D`/`+0x19` survey restricted to in-bounds
  records **restores or definitively kills** the separability claim. Either
  outcome is a result — write it up in `move-record-notes.md` regardless.
- The guard fires on a deliberately out-of-bounds address. Make it fail on
  purpose once.

---

## Cross-cutting

- `lua scripts/tests/run.lua` must stay 100% passing (**324** currently).
  New specs must be **hand-added** to the `specs` array in `run.lua`.
- `luac -p <file>` any touched Lua.
- **Stub `memory` per test, not at require time** — every spec is required
  before any test body runs, so require-time stubbing silently clobbers
  other specs. `harness_spec.lua` is the playbook: per-test `stub()`,
  `io.open` stubbed by *mode* (`"rb"` = `state_path` probe, else logger
  sink), `stub_load(ret)` covering `true` / `false,err` / no-return,
  assertions against the concatenated log blob.
- Harness runs: `lemalta test --lua … --log … --marker … --timeout …`.
  Note `lemalta test` tears down running FBNeo instances with **no
  `--alongside` guard** — check `lemalta status` first if a session is up.
- Findings about **VSAV itself** (not our tooling) also belong in
  `~/dev/anita/vsav-knowledge` per `CLAUDE.md`. Commit there freely;
  **do not push without asking.**
