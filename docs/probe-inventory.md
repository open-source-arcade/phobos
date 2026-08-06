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
  prefix. A name that promises a check is worse than no name.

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

**`make_pointblank_savestate.lua` cannot write its artefact.** `DEST` is
`devtools.script_path() .. "../dev-scripts/savestates/…"`, which since the move
to `scripts/probes/<subject>/` resolves to `scripts/probes/dev-scripts/`, a
directory that does not exist; the store is at the checkout root, three levels
up. `ls dev-scripts/savestates/ | grep pointblank` returns nothing, so
`vsavj_p1_demitri_pointblank.fs` has never landed. The SOURCE side survives only
because `Dev.begin` routes it through `Harness.state_path`, which falls back to
the basename across every depth. The fix is to resolve `DEST` the same way.

**`drive_knockdown_for_panel.lua` emits its marker before its hold.** It calls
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

**The checker itself was accusing seven correct headers.** Probes that name
their log after the character (`log = "rollout_oracle-" .. slug .. ".log"`) had
the literal prefix read as the whole filename, so the correct
`--log rollout_oracle-felicia.log` was flagged as the hang-causing mismatch —
and the "fix" that invites (`--log rollout_oracle-`) would have *created* that
hang. `probe_headers.py` now parses the concatenation into a pattern, and scopes
`--log`/`--marker` to `test` commands only, since `launch` has neither flag
(`lemalta.py:7431-2`). Verified still discriminating: `oracle-felicia.log`,
`rollout_oracle-felicia.txt` and a bare `rollout_oracle-` are all still caught.
