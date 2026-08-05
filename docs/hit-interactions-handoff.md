# Hit interactions / game-loop investigation: where this stands

Handoff for whoever continues this. The user's stated goal is broad: **all
the interactions involved with getting hit** — hitboxes, block-stun,
recovery, per-move properties, the works. This doc is the map of what's
solid, what's open, and where to look. Read `docs/game-loop.md` in full
before doing anything else — this doc summarizes it and points at what's
new/next, but `game-loop.md` is the primary source and carries the actual
evidence.

Claims marked `[ROM]` (decoded from instructions, not in doubt), `[MEASURED]`
(observed live, reproducible), `[ANNOTATION]` (unverified Ghidra label),
`[OPEN]` (a question).

---

## Read these first, in order

1. **`docs/game-loop.md`** — the primary source of truth. Sections 1 and 8
   matter most for hit interactions specifically:
   - §1 ("The scheduler scan loop, the dispatch table, and the TRAP family")
     — the cooperative-kernel/scheduler mechanics underlying everything else.
   - §8 ("Step 3 — the player update, and where moves are checked") — this is
     where hit/block/recovery actually lives: `HandleSpecialAttempt`, the
     Status1 dispatch, the real hit/block-registration site, and the
     per-move properties table. This section has grown the most this
     session and is where the open work concentrates.
   - §9 ("Step 12 — collision") — the AABB hit-test itself, and where in the
     13-step tick it runs relative to everything else.
2. **`docs/game-loop-pseudocode.md`** (draft PR, not yet merged:
   https://github.com/open-source-arcade/phobos/pull/1) — a C-like
   pseudocode rendering of everything `[ROM]`-decoded in `game-loop.md`,
   one function per routine. Useful as a faster-to-scan companion, but
   `game-loop.md` is authoritative if they ever disagree — this is a reading
   aid, not a second source of claims.
3. **`docs/savestate-api-handoff.md`** — a blocking infrastructure problem
   hit while trying to build a determinism check for the open items below.
   Short version: `savestate.save` is confirmed working (root cause of an
   earlier "reported success, no file" mystery found and fixed), but
   `lemalta test --lua` currently isn't executing ANY script at all in this
   agent's invocations specifically — unresolved, blocks any further live
   testing until it's sorted out. Read that doc before assuming live
   testing is available.

## What's solid (confirmed `[ROM]` and/or `[MEASURED]`)

- **The scheduler**: 16 TCBs at `0xFF025C`, round-robin scanned at
  `0x0011A4`. TRAP #3/#4/kill-task are the complete, confirmed set of paths
  into the scheduler-return trampoline `0x0011FA` (100% accounted for live,
  11397/11397 in a 240-tick capture). TRAP #4 dominates traffic (~45/tick)
  but is one single task (TCB 15) cheaply yielding, not a general mechanism.
- **The 13-step in-match tick** (`0x0093DA`) is fully enumerated: round/HUD,
  6 object-list drivers, players, input history, stage/camera, collision,
  sprite list — in that exact order, with the hit-stop gate (`0xFF8137`)
  covering only players (step 3) and collision (step 12), nothing else.
- **Block-stun recovery lags the timer hitting zero.** The block-stun timer
  reaching 0 does NOT mean the defender can act — measured via real hits
  (not synthetic RAM pokes): light 20 ticks, medium 30, heavy 38 ticks AFTER
  the timer reads 0, for Demitri defending against Morrigan's LP/MP/HP.
  **The timer's own duration (28 ticks) does not change across strengths**
  — all the strength-scaling lives in this post-timer gap, which the
  obvious assumption gets backwards.
- **The real hit/block-registration site is `0x0182D8`**, not the
  Status1-dispatch chain (`0x026144`) that was originally suspected — that
  chain only *reads* the flag afterward, confirmed by a 217-event exec-hook
  capture with zero hits on `0x026144` while the flag still flipped. Uses
  register A1 for the defender (not A6, unlike everything else traced) —
  genuinely different subsystem.
- **The per-move properties table**: `attacker_base+0x8C` → per-character
  base pointer, `(current animation's +0x0A byte) << 5` → 32-byte record.
  Same table `scripts/state/cps2-hitboxes.lua` already reads for hitbox
  visualization. Field `+0x1C` matches the measured recovery gap almost
  exactly for Demitri's LP (20/20) and MP (30/30), close for HP (40 vs
  measured 38). **Confirmed against real ROM bytes**, not inferred.
- **Collision** (`0x017F0C`, step 12): a pure AABB overlap test
  (`0x019172`), attack box vs. up to three hurt boxes (head/body/foot) via
  cached ids at `defender+0x94..0x97`. Position in the frame matters: a hit
  detected on tick N is reacted to on tick N+1.

## Open items — the real next steps

Ranked roughly by how directly they serve "all the interactions involved
with getting hit":

1. **Generalize the per-move properties table beyond Demitri's LP/MP/HP.**
   **IN PROGRESS, BLOCKED** — see `docs/move-record-notes.md` for the full
   working log. Correction to this item's original framing: box ids for
   normals are NOT available via `char-moves.lua`/`anim-index.lua` (verified
   false — neither file catalogues them; they're only obtainable live).
   What's actually been done: full 32-byte dumps + live-measured on-hit
   advantage (not wiki) for all six of Demitri's normals. Two headline
   results: (a) `+0x1C` (the earlier session's "recovery gap constant") is
   now DISCONFIRMED — instrumented its only read site (`0x0182B4`) and it
   never fires on an isolated hit, only during renda chains; (b)
   `+0x0C/0x0D/0x11/0x12/0x14/0x19/0x1C` are byte-identical between the
   punch and kick of the same strength tier (LP≡LK, MP≡MK, HP≡HK) — proven
   to be pure strength-tier lookups, not per-move data, meaning no normal
   move from any character can ever individually identify them; that needs
   a special/command move eventually. `+0x09` (white_damage) is the
   strongest surviving field ID, 5/6 exact wiki matches. **Blocked on
   testing a second character**: `savestate.load()` silently fails to
   switch character (confirmed 3x independently) — see
   `docs/savestate-api-handoff.md`'s "Mystery 3". Do not extrapolate
   Demitri's numbers to other characters/moves — still true, more strongly
   evidenced now.
1b. **The post-curve gap: two candidates EXCLUDED from ROM.**
   `[ROM] 2026-08-04`, off-emulator. The gap between the pushback curve ending
   and the defender being actionable is MEASURED at 20 / 30 / 38 ticks for
   light / medium / heavy against Demitri, and its encoding is unknown.

   **`MOVE_SUBSTATE 2`'s machine does not contain it.** Gate 1 turned up an
   inviting annotation on `0x024A22 BlockRecovery_LandedDispatch` — *"4 phases:
   0 advance, 2 pushback curve, 4 recovery complete, **6 countdown on +0x26**"*
   — a countdown sitting immediately after the curve, which is exactly the
   shape wanted. Reading the instructions refutes it:

   ```
   state 2   0x024A3A  bsr 0x27DE4          the pushback curve
                       beq  -> 0x024A58     curve NOT done
                       addq #2, LANDED_STATE ; bra 0x024ADA
                                            curve done -> state 4 -> COMPLETES
   ```

   So when the curve finishes, block recovery completes on that same tick.
   There is no gap in this machine.

   **And state 6 is the pushblock path, not a strength-scaled wait.** It is
   entered only from the curve-not-done branch, gated on `+0x184`, and arms a
   **fixed** `+0x26 = 10` beside `GUARD_CANCEL_MOVE_VALUE_ALT = 0x14`,
   `+0x182 = 8` and a `MatchRating_Delta1_B` call; its exit clears
   `PUSHBLOCK_COUNTER`. A fixed 10 cannot produce 20/30/38.

   **Where to look next, located but not read:** the Status 1 == 0x02 handler
   `0x0237C6` (`Status1_2`), which dispatches on `ACTION_SUB_STATE` (`+0x006`)
   through a **PC-relative** table at `0x0237D6` — code view, per the
   addressing-mode rule. Three entries by the first-target bound:

   ```
   [0] status2 0 -> 0x0237DC
   [1] status2 2 -> 0x0247F2   (into MoveSubstate_Dispatch)
   [2] status2 4 -> 0x025FBA
   ```

   **Two discrepancies a successor must not paper over.**
   `memory-map.lua` describes this dispatch as *"a denser 14-entry table at
   `0x022614`"*; the instruction reads `0x0237D6` and the first-target bound
   gives 3. And a live capture during a knockdown showed `+0x006 = 10`, which
   a 3-entry table cannot index — so either the bound is wrong here, or that
   value was read under a different Status 1. Settle which before building on
   either.

   **This is where ROM alone runs out.** Which of the three cases holds the
   wait cannot be chosen without knowing the gap's *shape*, and three numbers
   from one character cannot distinguish "per-strength constant" from
   "per-character × strength". That is Task 4.1 of
   `docs/superpowers/plans/2026-08-04-attack-phase-leads.md`, and it needs the
   emulator.

2. **Identify `+0x0C` and `+0x19`** in the per-move record. They scale
   together in lockstep (0/1/2 across Demitri's LP/MP/HP) but aren't
   individually identified. Leading candidate: hitstop vs. hitstun held as
   separate fields. Cross-reference against `cps2-hitboxes.lua`'s existing
   field layout for this same table — it may already have partial answers.
3. **The HP discrepancy (38 measured vs. 40 in the ROM record) — noise or
   real?** An attempted determinism check (replay identical scripted input
   5× from an identical snapshot, confirm byte-identical results) is what
   surfaced the savestate-API problems in `docs/savestate-api-handoff.md`.
   Once that's unblocked, `savestate.hash()` (a CRC-32 "determinism oracle,"
   zero callers anywhere in phobos currently) is probably the right
   mechanism — hash before/after identical replays, compare, no file I/O.
4. **"Renda"** (the light-attack rapid-chain mechanic, per the user) —
   identified as the likely purpose of the `+0x15E`-gated accumulation path
   at `0x0182B4` (shares the generic per-object decrement routine at
   `0x02246E` with `INVULN_TIMER`, `THROW_INVULN_TIMER`, and several other
   fields — "many timers" turned out to mostly be one shared routine).
   Deprioritized this session in favor of the per-move table. Real per-move
   renda values already exist in `vsav-knowledge`'s wiki framedata
   (`demitri.json` has a `renda` field, populated only for 5LP/5LK) if
   picked back up — cross-check against those rather than starting cold.
5. **Which of the two top-level loops (`MainGameLoop` vs. `0x005050`) owns
   a live match** — `game-loop.md` §13 item 1. Confirmed live that at least
   two TCBs (index 3, index 4) both sleep-until-woken once per tick during
   real gameplay, so it's not one loop idle while the other runs, but which
   TCB is which loop is still unresolved. A concrete next step is specified
   in `game-loop.md` itself (reading forward from the saved USP past the
   wrapper's pushed registers to recover the real caller address).
6. Smaller open ends, all in `game-loop.md` §13: `0x091564`'s single object
   at `0xFF8180`, `0x00D254`'s internal six `BSR`s, and `0x002A9C`'s
   triple-redundant counter — none identified yet, none blocking the hit-
   interaction work above.

## Hard-earned lessons worth not re-learning

- **A jump-table target is a claim to verify by reading the table's actual
  bytes** (`dump_data()`, never `dump()`, for anything below `0x100000`) —
  not something to infer from disassembling backward from a nearby known
  address. This session had one expensive instance of getting this wrong
  (`0x0270DC` was assumed to be a per-character dispatch target based on
  disassembling backward from the recovery-write site; it wasn't — 40
  unrelated `BSR` sites, a generic shared helper).
- **Write-hook pc/value timing is not always what it looks like.** Both
  `memory.registerwrite` + `cpu.getregister("pc")` and `cpu.setbreak(...,
  "write", ...)` can report values one instruction removed from what you'd
  naively expect. Cross-check against a fresh disassembly of the reported
  address before trusting it names the real instruction.
- **"Many timers" is usually one shared routine.** `0x02246E` alone services
  eight differently-named fields via the same decrement-if-nonzero pattern.
  Check that ladder first before assuming a newly-found "timer" has bespoke
  logic.
- **A check that cannot fail reads exactly like a passing one** — the
  `savestate.save` mystery (see `docs/savestate-api-handoff.md`) was
  ultimately a Lua binding that structurally cannot report failure back to
  the caller, so `pcall` returning `true` proved nothing.
- Per the user, explicitly: **do not extrapolate the per-move properties
  table's field values, or field `0x0C`/`0x19`'s identity, from Demitri to
  other characters** without testing each individually.

## Investigation scripts (`phobos/scripts/`, prefixed `investigate_*`)

All committed. Most directly reusable for continuing the open items above:

- `investigate_blockstun_recovery_sweep.lua` — the strength-sweep (light/
  medium/heavy) that produced the 20/30/38-tick gap measurements. Extend by
  looping over more characters/savestates.
- `investigate_mp_move_record.lua` — reads a move's box id and dumps its
  32-byte record; has a `STRENGTH_ROLE` local you edit per run. Natural
  starting point for item 1 above.
- `investigate_move_properties_table_hit.lua`, `investigate_0182b4_ever_fires.lua`
  — the A3/renda investigation (item 4 above).
- `scripts/dev/blockstun_recovery_break.lua` — an interactive, toggleable
  breakpoint at `0x027138` (the real recovery-complete write) for hand
  verification during normal play. Load directly through FBNeo's own Lua
  script loader, not `lemalta test`.

## Where findings about the game itself belong

Per this repo's own `CLAUDE.md`: facts about Vampire Savior itself (not
phobos's tooling) belong in the `vsav-knowledge` wiki too, in the same
change that finds them — not just in this repo's docs. This was missed
once this session (caught and fixed after the fact: the `0x164` field, the
`0x0182D8` site, and the per-move-record table are now also in
`vsav-knowledge`'s `Vampire_Savior_Reverse_Engineering.md`, pushed to
`origin/master`). Check that page before adding a new entry — an existing
row may just need amending rather than a fresh one.
