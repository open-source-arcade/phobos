# Which probes are worth keeping, and which are spent

92 probes in `scripts/probes/`, 24 tools in `tools/`. Not all of them are worth
the same, and the difference is not age — it is **whether re-running one would
tell you anything**.

Audited 2026-08-02. The classification is mechanical (assertion count, harness
use, supersession) and then corrected by hand where the machine was wrong; both
the method and its one known false positive are recorded below so the next
person can redo it rather than trust it.

## The test that actually separates them

A probe is worth keeping if **re-running it can fail**. That needs two things:

1. `Dev.begin{require = ...}` — so a wrong rig aborts with a named cause instead
   of measuring the wrong character. Three runs once produced confident
   conclusions against a rig where the assumed character was never loaded.
2. Assertions — `Dev.check`, so the run has a verdict rather than a printout.

A probe with neither is not a check, it is a transcript of an afternoon.

## The counts

| class | n | meaning |
|---|---:|---|
| **regression** | 53 | harness + 3 or more assertions. Re-runnable, can fail. Keep. |
| **historical** | 29 | harness, 0-2 assertions. Answered a question that is now in a doc. Keep the doc; the probe is a citation. |
| **no harness** | 9 | cannot abort on a wrong rig. Trust nothing a re-run says without reading it first. |
| **superseded** | 1 | a `_v2` exists beside it. |

### The 53 are the asset

`verify_*` probes that assert a known answer are the reason a refactor is safe.
`verify_roll_timeline` (23 checks) caught nothing today but proved the 87-file
probe move and the savestate-resolver rewrite were sound, in one run. That is
what they are for — they earn their keep on the days you change something else.

### The 9 without a harness

```
anim/investigate_anim_tiles          engine/bp_prove_move
anim/investigate_sprite_load         engine/verify_impossible_gate
engine/bp_isolate                    hitbox/investigate_anim_hitbox
engine/bp_live_check                 savestate/verify_savestate_paths
wakeup/investigate_attacker_actionable
```

**`verify_savestate_paths` is a false positive** — it rolls its own `check()`
helper (10 call sites) rather than using `Dev.check`, so the scan could not see
it. It is a real check and stays. The classifier counts `Dev.check` specifically;
anything with a hand-rolled assertion helper will be misfiled the same way.

The other eight are genuinely unguarded. Two are worth noting rather than
deleting: `bp_*` are breakpoint-harness experiments from before the breakpoint
API settled, and `verify_impossible_gate` is named `verify_` while asserting
nothing at all — the most misleading combination in the tree, because the prefix
is a promise.

### Superseded

`moves/investigate_move_strength_received` has a `_v2` beside it. Only one such
pair exists; the tree is cleaner than expected on this axis.

## Tools are a different question

`tools/*.py` are judged by whether they can **audit** rather than just produce.
The ones that carry a `--check` re-derive their output from the ROM and diff it
against the committed copy, so a stale table fails a command instead of being
believed:

```
wakeup_tables_from_rom.py --check     verify_dasm.py --check
rewrite_annotations_hw.py --check     gen_memory_map.py --check   (vsav-knowledge)
rewrite_annotations_hw.py --verify    doc_links.py
roll_handlers_from_rom.py             (gated: must reproduce a hand-decoded case)
```

That is the shape worth copying. A tool that prints an answer once and is
deleted teaches nothing; a tool that re-derives and reports what disagrees is
the reason a table can be trusted a month later.

**Counter-example in the same tree:** `box_tables_from_rom._anim_phases` had no
check of any kind and returned `{}` for every character for weeks — see
`docs/measurement.md`. It had zero callers, which is the only reason that cost
nothing.

## What to do with this

- Deleting the historical 29 would be wrong. They are the citation behind
  findings in `docs/`, and `git log` alone does not say what a probe measured.
- The 8 genuinely unguarded ones should get `Dev.begin{require}` before anyone
  re-runs them and believes the output.
- `verify_impossible_gate` should either assert something or lose the `verify_`
  prefix. A name that promises a check is worse than no name. *(2026-08-06: it
  asserts something now — its two header greps are pinned by a spec that reads
  the probe. See "The six broken probes" below.)*

## The header sweep, 2026-08-06

`tools/probe_headers.py` went from **45 disagreeing / 26 with no command** to
**0 / 0** across 109 harnesses. Most of it was mechanical — 45 files gained a
missing `--alongside`, two `--log`s naming the wrong directory were made bare —
but four things came out of it that are not about headers at all.

**Six probes' only final assertion is `Dev.check(run, true, ...)`.** A constant.
They print `SUMMARY: 1 passed, 0 failed` whether the instrument armed or not,
which is precisely the shape gate 5 exists to catch, and it is worse than an
absent check because it reads as evidence:

```
blockstun/investigate_pushback_selector_direct   moves/investigate_move_properties_table
moves/investigate_move_properties_table_hit      moves/investigate_move_strength_received_v2
moves/investigate_mp_move_record                 engine/investigate_0182b4_ever_fires
```

Each header now says so and states the pass condition against the LOG BODY
instead. `investigate_0182b4_ever_fires` is the defensible one — zero firings is
its *result*, so it must not be an error — but the other five are defects.

**`make_pointblank_savestate.lua` cannot write its artefact.** *(Fixed
2026-08-06 — see "The six broken probes" below. Kept for the diagnosis.)* `DEST` is
`devtools.script_path() .. "../dev-scripts/savestates/…"`, which since the move
to `scripts/probes/<subject>/` resolves to `scripts/probes/dev-scripts/`, a
directory that does not exist; the store is at the checkout root, three levels
up. `ls dev-scripts/savestates/ | grep pointblank` returns nothing, so
`vsavj_p1_demitri_pointblank.fs` has never landed. The SOURCE side survives only
because `Dev.begin` routes it through `Harness.state_path`, which falls back to
the basename across every depth. The fix is to resolve `DEST` the same way.

**`drive_knockdown_for_panel.lua` emits its marker before its hold.** *(Fixed
2026-08-06 — see "The six broken probes" below. Kept for the diagnosis.)* It calls
`Dev.finish` (marker `PANEL_READY`) and *then* idles indefinitely — but
`lemalta test` tears the run down the moment the marker appears, so the state
the script exists to hold is killed while the run reports a clean pass. Its
header now leads with `lemalta launch --alongside --lua …`, which does not poll.
The other hold rigs (`playground_hold_knockdown`, `verify_defender_lanes`) emit
the marker last; this one should too.

**The checker was skipping ten files entirely, and two of them were broken.**
It matched `Dev.begin{}` only, but `scripts/dev/timeline.lua`'s `Timeline.run{}`
is a second entry point that passes log/marker straight through — so three
Timeline probes were never audited. `verify_impossible_gate.lua` carried the
wrong-directory `--log` **in a probe whose entire pass condition is two
`grep -q` against that path**, so the assertion could never fire; and
`investigate_move_advantage_sweep.lua` had no runnable command at all, only a
`--lua ...` fragment. Both fixed; the checker now matches both entry points and
derives Timeline's defaults from `name` (`timeline.lua:263-264`).

Note the two paths in `verify_impossible_gate`'s header are *deliberately
different*: `--log` is bare (lemalta resolves it beside the script), the `grep`
needs the full `scripts/probes/engine/…` path (your shell runs from the root).

**Stale logs sit at names no probe writes any more**, which is the same hazard
that made `verify_macro_playback` read as a live failure for six days:

```
engine/panel_knockdown.log              pre-dates the per-character slug; the
                                        probe now writes panel_knockdown-<slug>.log
wakeup/actionable_total-morriganroll-.log  and three siblings with the same
                                        malformed slug — all "0 passed, 2 failed,
                                        PRECONDITIONS FAILED", while the correctly
                                        named actionable_total-morrigan-roll.log
                                        from 15 minutes later reads 11 passed, 0 failed
```

They are gitignored evidence, so nothing removes them. Check a log's mtime and
its slug against the probe's current `Dev.begin{log=}` before believing it.

## The six broken probes, fixed 2026-08-06

The header sweep above deliberately changed no behaviour, so it left six probes
whose **code** was broken. All six are now fixed. **None of them has been run
since** — this session could not launch the emulator, so every expectation in
the six headers is structural and marked `[OPEN]`.

Four of the six were one defect wearing four costumes: **there was no write-side
equivalent of `Harness.state_path`.** Reading a savestate resolved from anywhere;
writing one did not, so each producer hand-built a relative path, and each of
those paths died when the probes moved into `scripts/probes/<subject>/`.

| probe | the defect | now |
|---|---|---|
| `engine/verify_impossible_gate` | pass condition is two `grep -q`; the second searched for `no distance is negative` while the gate emits `no distance is **ever** negative` | grep fixed; the line is built by `Timeline.timeout_line` and both grep strings are pinned by `timeline_spec` |
| `savestate/make_pointblank_savestate` | `DEST` → `scripts/probes/dev-scripts/`, absent | `Dev.save_path` + `Dev.save_state_file` |
| `css/css_make_savestate` | `Library.open{dir="."}`, plus `savestate.save("savestates/…")` | `Dev.library_dir` (as a function) + `Dev.save_state_file` |
| `css/css_savestate_verify` | `Library.open{dir="."}` | `Dev.library_dir` (as a function) |
| `savestate/capture_motion_savestate` | both of the above at once | both fixes |
| `engine/bp_variant` | requires Morrigan on P1, loads no savestate | `savestate = "morrigan"` |
| `wakeup/drive_knockdown_for_panel` | marker emitted *before* the hold | bounded hold first, `Dev.finish` last; `VSAV_HOLD_SECONDS` (0 = forever) |

**`savestate.save` reports success on a write that never happened**, and that is
why four probes stayed broken while looking healthy. Its Lua binding calls
`BurnStateSave` and returns 0 unconditionally, and it never raises — so
`Dev.check(run, pcall(savestate.save, p), "saved …")`, which three of them wrote
verbatim, **cannot fail**. `Harness.save_state_file` replaces it: it `os.remove`s
the destination, saves, then re-opens the file and reads the `FB1 ` header back.
The pre-delete is not tidiness — stock Lua 5.1 has no `mtime`, so freshness has
to be *arranged*, or a stale blob from July reads exactly like today's capture.

**`Library.open{dir=}` now accepts a resolver function**, and probes must pass
one. A savestate producer straddles both of FBNeo's working directories — it
opens the manifest at load time (cwd = the script's directory) and writes it from
a callback (cwd = the checkout root) — so a relative `dir` resolved once is
correct for exactly half the run.

### Which old numbers survive

- **`css_make_savestate` (45/0), `css_savestate_verify` (60/0) and
  `capture_motion` (3/0), all 2026-07-27: still good.** They predate the move, so
  `dir = "."` and `"savestates/"` genuinely *were* `dev-scripts/` when they ran.
  The 15 blobs, the 22620-byte midjump fixture and the 16-entry manifest are on
  disk with that date, which is the durable evidence. Nothing could have run
  correctly between the move and this fix, and no log from that window exists.
- **`bp_variant` (0 passed, 1 failed, 2026-07-26): a record of an *abort*, not a
  result.** It stopped at frame 0 on the precondition, so it contains no hit
  counts and no verdict. Its central question has still never been asked; treat
  the first post-fix run as new.
- **`make_pointblank_savestate`: nothing to re-judge.** `vsavj_p1_demitri_pointblank.fs`
  has never existed (`find . -name '*pointblank*'` returns only the script), and
  nothing in the checkout references it, so no probe is quietly running on a
  substitute. It should be catalogued in the manifest once a run produces it —
  the probe does not do that yet. `[OPEN]`
### One fixture has five consumers, and the new pre-delete puts it at risk

`vsavj_p1_morrigan_midjump.fs` — `capture_motion_savestate`'s output — is loaded
by `scripts/hitbox_sync_run.lua`, `scripts/hitbox_fingerprint.lua`,
`scripts/dev/investigate.lua`, `probes/hitbox/investigate_anim_hitbox.lua` and
`probes/anim/investigate_sprite_load.lua`.

**None of them was ever affected**, because the 22620-byte blob was written
2026-07-27, before the move that broke its producer, and has sat on disk since.
That is the good version of this story: the producer was silently writing
nothing while every consumer kept working off the pre-existing file, so nothing
measured the wrong thing.

**It is now the fragile version.** `Harness.save_state_file` deletes the
destination before saving, so a failed `capture_motion_savestate` run leaves
those five with no fixture at all. That is the deliberate trade — a loud absence
over a stale blob nobody can date — but re-run `capture_motion_savestate` before
you need them, not after, and check its check-3 line.

- **`verify_impossible_gate` and `drive_knockdown_for_panel`: no committed log.**
  Any remembered `2 passed, 0 failed` from the latter's `test` form came from the
  broken ordering and says nothing about the hold. The former's header also
  claimed `SUMMARY: 0 passed, 1 failed`; the real figure is **2 passed, 1 failed**
  (Timeline runs three end-of-run checks and only "every rep completed" is meant
  to fail). Read the failing line, not the count.

**The checker itself was accusing seven correct headers.** Probes that name
their log after the character (`log = "rollout_oracle-" .. slug .. ".log"`) had
the literal prefix read as the whole filename, so the correct
`--log rollout_oracle-felicia.log` was flagged as the hang-causing mismatch —
and the "fix" that invites (`--log rollout_oracle-`) would have *created* that
hang. `probe_headers.py` now parses the concatenation into a pattern, and scopes
`--log`/`--marker` to `test` commands only, since `launch` has neither flag
(`lemalta.py:7431-2`). Verified still discriminating: `oracle-felicia.log`,
`rollout_oracle-felicia.txt` and a bare `rollout_oracle-` are all still caught.
