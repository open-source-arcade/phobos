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
