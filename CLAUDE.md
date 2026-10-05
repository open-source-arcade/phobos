# Working in phobos

VSAV (Vampire Savior, CPS2) training-mode Lua, loaded by FBNeo. This repo is the
source of truth for the RAM map.

**What this repo is for:** reverse-engineering VSAV correctly and publishing it.
The product is *claims you can trust*. A confident wrong answer is worse than no
answer here — it gets committed, published under our name, and costs someone
else a debugging session. Everything below exists to prevent one.

## The training mode is FROZEN here — it is being rebuilt in nbneo-rr

**The user's decision, 2026-10-04: consolidation.** The training mode is being
rebuilt in nbneo-rr, so phobos's training-mode code — `scripts/ui/`,
`scripts/trainers/`, `scripts/trackers/`, `scripts/hooks/` — takes **no feature
work**. A change made here as well as there is two versions to maintain. Bug
reports and new behaviour go to nbneo-rr; where each piece went is mapped in
`~/dev/anita/VSAV-TRAINING-PORT.md`.

**The one live part is the strings:** `scripts/i18n/strings_en.lua` and the
locales generated from it (`lua tools/build_locales.lua` from `scripts/`).
nbneo's settings panel is GENERATED from this file
(nbneo `tools/gen-training-strings.py`), so a label or description changed on
the nbneo side is overwritten — it has to change here. Edit English, rebuild the
locales, run `lua scripts/tests/run.lua`, then tell nbneo-rr to regenerate.

## Start a session by reading the backlog

**Before picking anything up, read `fbneo-rr/TODO.md`.** It is the cross-repo
running list — every thread with a `Status:`, a `Next:` you can act on cold, and
a `Verified:` date. Check it is not lying to you first:

```bash
cd ~/dev/anita/fbneo-rr && python3 tools/todo-check.py
```

This is not ceremony. Work here resumes out of order, across sessions and
alongside other agents, and the alternative is re-deriving a finished result:
two threads once pointed at "fix `rawStateService`'s frame clock" for a day
*after* that fix had landed. Read the backlog, and if what you are about to do
is already a checked box, do the next thing instead. Gate 6 is the other half —
you leave it in the state you would want to find it.

## The six gates

Run these in order. Most of this repo's expensive mistakes are a skipped gate,
not a hard problem.

1. **Read the RE that already exists.** 16,453 annotations, 12,582 labelled.
   Most of this game is decoded. **The ROM is the source of truth; an
   annotation is one input and a hypothesis** — labels have been wrong here
   repeatedly, and a decode that cites only a label has cited nothing.
   → gate 1 below
2. **Reuse before you build.** Check the inventory. Extend a tool with a flag
   before adding a tool; a one-off is the last resort, not the first.
3. **Verify the premise before you build on it.** If the task rests on "artifact
   X holds Y" or "the doc says Z", measure that *first* — it is usually one
   command.
4. **Run live work through `lemalta`, always `--alongside`.** → `docs/harness.md`

   **NOTHING ENFORCES THIS ANY MORE.** A `PreToolUse` hook used to downgrade a
   bare `launch`/`nuke` to a permission prompt; it was removed on 2026-08-04 by
   request, so the rule is prose again and the two things it caught are back to
   being yours to remember:

   - a bare `lemalta launch|play|training|versus` **without `--alongside`**
     auto-tears-down before launching, and that kills **every** instance of this
     checkout on **any** display. `--target`/`--display` do **not** scope it.
     This killed another live session's instance three times in one day.
   - a bare `lemalta nuke` **without `--on <display>`/`--all`/a pid** has the
     same blast radius, for the same reason.

   `lemalta test --alongside` is unaffected and is what probes use.

   **`lemalta test` WITHOUT `--alongside` tears down too**, and this line used
   to stop one sentence earlier — which reads as "test is the safe one". It is
   not; only `test --alongside` is. From `lemalta test --help`:

   > `--alongside` — keep this checkout's other instances running, and leave
   > their windows alone. Implies `--no-nuke`. **Without it a harness tears down
   > the game you have open**, because nuke is scoped to the checkout.

   The cost of the missing clause is measurable: **47 of the 80 probe files
   carrying a `lemalta test` command have no `--alongside` anywhere in them**,
   including `verify_roll_timeline`, `verify_rollout` and
   `verify_savestate_library`. Pasting one of those headers while you have the
   game open kills it. Counted 2026-08-05:

   ```bash
   python3 tools/probe_headers.py --check   # audits every header, not just this
   ```

   **A header that disagrees with its own `Dev.begin` reports a HANG on a run
   that succeeded**, which is the most expensive shape of wrong here — the
   failure looks like a different failure. `--log` is resolved by lemalta
   *beside the script*, because FBNeo `chdir()`s to the script's own directory;
   a `--log` carrying any other directory points the poller at a file nothing
   writes. Measured 2026-08-05: `verify_macro_playback.lua`'s header said
   `--log scripts/verify_macro_playback.log` while the probe wrote
   `scripts/probes/macro/verify_macro_playback.log`, so lemalta timed out at
   200s and reported a hang — and a **stale log from six days earlier sat at the
   polled path, reading as a live failure**. Give `--log` a bare filename.

   When that audit was written it found **46 of 105 harnesses with a header that
   disagreed with their own script**, and 27 more with no runnable command at
   all. **That backlog is CLOSED — 0 disagreeing, 0 without a command
   (re-checked 2026-08-08; the checker counted 152 harnesses that day).** Keep it there by running the checker, not
   by trusting this paragraph: the numbers above are history, and a stale count
   read as current is the same failure the checker exists to prevent.
5. **Every check must be able to fail — make it fail once.**
   → `docs/measurement.md`
6. **Write the finding down in the same change.** → gate 6 below

---

## The inventory — reuse before you build

| you want | use | not |
|---|---|---|
| ROM bytes | `tools/ghidra_rom.py` (`--code`/`--data`) | a hand-typed `analyzeHeadless` |
| existing RE | `tools/re_search.py`, `tools/annotations_xref.py` | a fresh probe |
| a disassembly | `tools/m68k_english.py --json` | walking bytes by hand |
| a jump table | `tools/dispatch_map.py`, `tools/jump_tables.py` | guessing at entry counts |
| to run anything live | `lemalta test --alongside` | `xdotool` / raw Wine / `i3-msg` |
| harness scaffolding | `scripts/dev/harness.lua` (`Dev.begin/check/hold/finish`) | a bare script |
| a RAM/CPU experiment | `scripts/dev/investigate.lua` | a new one-off |
| per-tick capture | `scripts/dev/recorder.lua` | `emu.registerbefore` |
| a change-only log | `scripts/dev/tape.lua` + `tools/tape.py --diff` | print loops |
| a scripted situation | `scripts/dev/scenario.lua`, `scripts/dev/situation.lua` | hand-built input tables |
| addresses | `scripts/state/memory-map.lua` | a restated literal |
| character ids | `game_memory.get_character()` | a hand-written table |
| match/CSS phase | `scripts/state/game-phase.lua` | a byte you guessed |
| an animation block's frames | `scripts/state/anim-block.lua` | your own terminator rule |
| a character's moves, or what fires when one starts | `scripts/state/move-index.lua` (`tools/move_index.py --check`) | joining four datasets by hand |
| what a player is committed to | `scripts/state/phase-model.lua` | reading state bytes yourself |
| attack startup/active/recovery | `tools/box_tables_from_rom.py --phases` | a hand-summed block |
| to render a recording | `tools/timeline.py` | a new renderer |
| what content the game never uses | `tools/cut_content_index.py` (`--summary`, `--class`, `--loose`) | grepping the annotations for "unused" |
| to see a palette | `tools/palette_render.py` (`--selftest` first) | a `pal_*` annotation address, which is 8 bytes late |
| to check a doc's pointers | `tools/doc_links.py` | trusting them |
| to check a probe's own run command | `tools/probe_headers.py --check` | trusting the header |
| to know whether a log is still written | `tools/probe_headers.py --stale-logs` | trusting a file that is simply *there* |
| a dependency, or a missing binary | `pyproject.toml` + `tools/deps.py --check` | discovering it three steps later |
| how game-specific a module is | `tools/game_coupling.py` (`--why`, `--check`) | assuming "no hex literals" means portable |
| whether an address is what it claims | `scripts/core/binding-contract.lua` + `game-bindings.json` | a value someone wrote down once |

`lemalta` has 26 subcommands (`doctor`, `status`, `test`, `launch`,
`screenshot`, `logs`, `build`, `paths`, `check-links`, …). Its own `CLAUDE.md`
is the authority; use it to its potential rather than reimplementing a slice.

**When nothing fits, the question is whether the probe should *become* a tool —
not whether writing one is in scope.** Signals: you would run it more than once,
someone else would want the same answer, or its result deserves auditing later.
`frameskip_from_rom.py`, `css_grid_from_rom.py`, `anim_names_from_rom.py` and
`wakeup_tables_from_rom.py` all started as throwaway scripts and are now the
reason those tables can be re-derived instead of trusted. The shape that keeps
paying off: **read the authoritative source, audit the committed copy against
it, and report what disagrees** — with a `--check` mode.

---

## The repo map

| repo | role |
|---|---|
| `phobos` | this repo — training scripts, dev harnesses, tooling, the RAM map |
| `fbneo-rr` | the emulator fork (C++). Another agent is often active here |
| `lemalta` | the launcher/test runner (`lemalta test`, `launch`, `doctor`) |
| `vsav-knowledge` | the published knowledge base; mirrors this repo's map |
| `vsav-rewiki` | `twctl.py`, safe writes to the palette TiddlyWiki |

**Never hardcode paths between them.** They have been renamed and regrouped more
than once and every hardcoded path broke. `lemalta` resolves them by content
(`lemalta check-links` verifies).

---

## Gate 1 — read the existing RE. This is not a formality.

```bash
python3 tools/re_search.py "YOUR TOPIC"      # or query the annotations directly
```

`fbneo-rr/annotations/vsavj.json` holds them;
`tools/rewrite_annotations_hw.py` produces `vsavj-hw.json`, keyed by **hardware**
address, which is what every consumer should read.
`scripts/state/breakpoint-catalog.lua` indexes 585 of them by character.

**This is the single most expensive lesson in the repo.** Investigating the
character-select screen, four probes were written from scratch to rediscover the
cursor address, the ready-state, and how selection works. The annotations
already documented all of it — including `0xFF8842` *"Start inputs at
Random-Select Counter"*, which explains a failure that was instead chased by
guessing buttons for hundreds of frames. One probe-derived conclusion was also
*wrong* and got committed as fact.

**A third way, and it is the nastiest, because `grep` reports success:** a
source file containing a single stray non-UTF8 byte is classified as **binary**,
and every match in it is silently suppressed. Measured 2026-08-06:
`grep -rn "Cps2Layers" src/` returns **nothing** — while
`grep -rn --binary-files=text "Cps2Layers" src/` returns it on the first line of
`cps_draw.cpp`. That produced the conclusion "the function does not exist in
this fork" about a function that is called on every drawn frame. **An empty grep
result over C++ sources is not evidence of absence until you have re-run it with
`--binary-files=text`.**

Two more ways a search fails, both cheap to avoid:

- **Search the topic, not the structure name you already have in mind.** A
  search for sprite-*structure* labels returned six hedged `?_` names, and a
  handoff concluded "the sprite structures are barely reverse engineered". A
  broad `anim|sprite|idle|walk|dash|attack|frame` search returns **439**
  entries, including a `<XX>_anim_table` for all 15 characters and 110
  individually named Demitri animation blocks. Grep wide, then narrow.
- **Check which character your capture is on.** Coverage is very uneven — Demitri
  is richly annotated, most characters are not. A capture of the wrong character
  looks exactly like an absence of data.

**Empirical runs are for *confirming* known RE, not substituting for reading it.**

---

## While investigating

- **Prefer the source to the prose — including our own docs.** The instructions
  beat the annotation comment (`0x008E5E`'s comment says "% 31"; the instruction
  is `ANDI.W #$001F` — mod 32; assuming 31 cost an afternoon). A *sibling repo's
  design doc* is also a claim, not a fact: `fbneo-rr`'s
  `vsav-timeline-recorder-findings.md` states "there is no C++ exec-hook
  surface", and `m68k_set_pc_changed_callback(CallLuaExec)`
  (`src/cpu/m68000_intf.cpp:1198`) fires per instruction in every build. That
  false claim was repeated into a plan before anyone grepped.
- **An annotation is ONE INPUT, not the source of truth. The ROM is.** A label
  is somebody's hypothesis, exported from whatever tool produced it, and it has
  been wrong here more than once — `0x027D52` carried the name `Air_Hit` and
  misled two sessions. Measured 2026-08-07, both from the anim viewers:
  a label's `frames` disagreed with the terminator-bounded run on **20 of 111**
  blocks, because a label's extent is the ANNOTATOR'S span and one run is
  sometimes labelled as two halves — so terminator ⊇ label, and neither number
  should be forced to match the other. And a generator that trusted a label's
  pointer without testing the record header wrote **33 pieces of nothing** into
  `anim-names.lua`. **Cite bytes.** A decode resting only on a label has cited
  a guess, and the fix for a wrong one belongs in the generator, not the copy.
- **Measure before explaining.** State what was observed, then measure the
  explanation before asserting it. → `docs/measurement.md`
- **Announce a run before making it**: what it proves, and what a pass looks
  like. A run whose pass condition was decided afterwards is not evidence.
- **Some addresses are phase-dependent.** `char_id 0x0B` is Zabel mid-match and
  Random Select on the select screen. Qualify *when* a value is read.
- **Suspect per-character variation in MECHANICS, not just in frame data.** The
  default assumption should be that a rule measured on one character is that
  character's rule until a second one agrees. Demitri is the richly-annotated
  character, so he is the one everything gets measured on, and that is exactly
  how a per-character rule gets published as a global one. Prejump is the cheap
  example — 14 characters at 4 ticks and **Anakaris at 3**, which a single
  capture would have missed entirely. Whole *movement systems* differ, and the
  cheapest illustration is that **this paragraph was itself wrong for a few
  hours**: it said Q-Bee hovers when up is held. **That is Anakaris.** Q-Bee
  jumps normally and her Float is an *air* state entered on the single tick a
  jump crosses its apex with up held; **Anakaris** is the one who never enters
  the shared prejump machine at all (`0x022A0E` opens `cmpi.b #6,CHAR_ID`). So
  the prejump table's own outlier — Anakaris at 3 — is measuring a different
  event from the other fourteen rows. A per-character exception was recorded as
  a *faster* version of the shared rule when he is not running that rule.
  When you state a rule, say which characters it was measured on.

Deep reference: `docs/dasm/WORKFLOW.md` (ROM images, address conventions,
disassembly), `docs/game-loop.md` (the game's own frame), `docs/harness.md`
(running things), `docs/measurement.md` (not fooling yourself).

## While measuring

Full detail in `docs/measurement.md`. The five that catch the most:

- **Make the check fail once.** A check that cannot fail reads as evidence. One
  written here compared `ExecHooks` against a set that by construction could
  never contain them; it always passed.
- **Run the control.** Two runs of identical code disagreeing is the cheapest
  check there is.
- **Gate on state the game publishes**, never "wait N frames then sample".
- **A matching total is not a confirmed decomposition.** `34 + 11 = 45` matched
  a measured 45 and was reported `delta 0`; the launch alone was 45 and the real
  total 56. Bind each term to an observable boundary, or mark the split `[OPEN]`.
- **Sample on the TICK clock.** `spec.rollout`'s `watch` fires once per *frame*,
  and a frame computes one to two logic ticks. → `docs/harness.md` §3–4

Mark every claim `[ROM]` / `[MEASURED]` / `[OBSERVED]` / `[OPEN]`, and record
dead ends — an unrecorded dead end gets rediscovered at full price.

## What actually works, by kind of test

Pick the row that matches what you are checking. Each of these was paid for at
least once; the **failure mode** column is what it looked like at the time,
which is always more useful than the rule.

| you are checking | use | the failure mode it hides |
|---|---|---|
| pure Lua logic | a spec in `scripts/tests/`, then **perturb it and watch it fail** | a check that cannot fail reads exactly like a passing one |
| a rule about live game state | a probe through `lemalta test --alongside` | offline specs pass while nothing is wired |
| anything DRAWN | a probe **plus a photograph** | geometry can be perfectly correct in 0..1 and off the edge in pixels |
| a ROM / static claim | a scan **validated against a control with an independently-known count** | a scan that finds little is indistinguishable from a scan that looks wrong |
| anything timed | sample on the TICK clock, via `scripts/dev/recorder.lua` | a frame is one to two ticks; every duration comes out ~2× |

### Live probes

> **A TIMEOUT IS NOT A RESULT. Only a PASS is trustworthy — re-run before you
> believe anything.**
>
> `[MEASURED 2026-08-07]` The emulator has an intermittent **spin**: the main
> thread sits at ~103% CPU with every worker parked in `futex_wait`, the window
> still mapped and the process alive. Counted across probes in one hour: **4
> passes, 10 spin timeouts, 1 no-window in 15 launches.** Failure probability
> tracks **run length**, not which probe. `scripts/probes/engine/investigate_savestate_stall.lua`
> is the cheap reproducer (~90 frames, ~30s) and its header lists every
> ruled-out branch.
>
> This inverts the usual reading of a red result, which is why it needs saying:
> **a timeout says nothing about your change.** Two threads chased it for a day
> as separate bugs — one recorded "three stalls at frames 16, 17, 16" as a tight
> cluster, when a proper count showed an intermittent event and a small sample.
>
> Two instrument traps that produced confident wrong answers, both cheap to
> avoid:
>
> - **`pgrep -f "fbneo-active.exe vsavj"` matches the zsh that launched it**, so
>   a CPU reading taken that way describes the shell. Get the pid from
>   `lemalta status`.
> - **A spun instance stays in `lemalta status` and stalls the next run** until
>   nuked by pid.

- **Never invent joypad key names.** `Dev.begin` discovers them; use
  `local function key(n) return (KEYS and KEYS[n]) or n end` against `run.keys`.
  A probe that pressed `"hp P2"` ran to completion, passed its neutral control,
  and reported zero exchanges — `joypad.set` had pressed *nothing* for 180
  frames. Copy the input driving from a probe that demonstrably lands its hits
  (`verify_defender_lanes.lua`) so a failure is attributable to the model.
- **Every live probe needs a non-vacuity check.** "At least N ticks where the
  thing happened" — because 0 passes every downstream check by saying nothing,
  and that is what a probe pressing nothing looks like. It is the check that
  caught the above.
- **Run it twice and expect identical output.** Two runs of the same code
  disagreeing is the cheapest check there is.
- **The rig must be empty first.** `lemalta status`. A second instance stalls
  inside `Dev.begin`'s settle and looks exactly like a hang in your probe.
  `--alongside` protects the *other* instance from teardown; it does **not**
  make your probe work alongside it. Paid again 2026-08-05: a `test --alongside`
  fired while a `launch` instance was up stalled after `# loading savestate`
  and timed out at 200s. lemalta says so in its own output — *"a stale one can
  still hold the config and confuse this run"* — and the same probe on a
  cleared rig ran to `SUMMARY` in under a minute. Clear it with
  `lemalta nuke <pid>`, never a bare `nuke`.

### Anything drawn on screen

- **`lemalta --display :3 screenshot --which canvas <path>`.** `--which game` is
  the DEFAULT and **does not composite the hires overlay** — three captures came
  back as bare game frames while the probe reported 65 healthy draws, which
  reads exactly like a broken overlay. `--which any` resolves back to the game
  window and is no better. Shots land in `~/Documents/screencaps4claude/`.
- **`--which canvas` also CROPS silently at some rig sizes.** `[MEASURED
  2026-08-06]` it returned 712x806 against a 1041x791 shell, cutting the P2
  margin off entirely — which read as "P2 has no column". `DISPLAY=:3 import
  -window root <path>` returns the full frame. Prefer it for anything whose
  edges matter.
- **Say `--display :1` explicitly when launching for a human to look at.**
  `[MEASURED 2026-08-06]` a plain `lemalta training vsavj --alongside` landed on
  the headless `:3` twice, where the user saw nothing and reported the feature
  missing. `lemalta --display :1 training vsavj --alongside`.
- **A UI panel reached by a dock tab may be unphotographable in practice.**
  Four attempts on the Input Viewer, four on the arcade pad and three on the
  Video menu category all failed: held presses did not change tab selection and
  `xdotool windowactivate` destroyed the dock layout. **Do not read an empty
  capture as evidence about the feature** — say it is unphotographed and ask a
  human, rather than concluding the panel is broken. A bare `gui.box` canary in
  the same callback separates "callback never fired" from "drawing does not
  reach this capture".
- **A short run cannot be photographed.** ~180 frames at speed 0 is about three
  seconds; no `sleep` can be timed against it. Gate a `VSAV_HOLD` env var that
  lengthens the run *and* acts more often, so a capture lands on a live moment
  rather than the gap between two.
- **Harnesses pin `game_speed` to 0, so there is no frameskip.** Anything about
  skipped ticks cannot be observed in a probe capture at all.
- **Keep the string-building pure and specced.** `PhaseStrip.advantage_text` is
  a function so a width bug is catchable offline: a spec sweeping every
  two-digit form caught `ADV P2 ~-99` at 121px on a 117px surface, before a
  pixel was drawn.

### The layer/tick race, which will make a good check flaky

A gui layer and the tick hook run on different cadences. On a frame where the
layer does not fire, whatever the drawing recorded lags the model by one tick.
Measured: 64 of 65 matched, 1 lagged. **Allow exactly one tick and fail on
anything else** — that still catches a surface computing its own figure, which
is the thing worth catching, without training the reader to ignore a red line.

## While writing code

- **Don't restate authoritative data.** `scripts/utilities/game_memory.lua` owns
  char ids; `scripts/state/memory-map.lua` owns addresses;
  `scripts/state/game-phase.lua` owns phase. A hand-written char_id table added
  here had Demitri and Morrigan inverted, so a whole run armed one character's
  breakpoints while driving the other's inputs.
- **Refactor the shared thing rather than working around it per caller.** When
  probes moved deeper, the fix was to generalise the harness's savestate
  resolver for depth — not to special-case each probe.
- **Dummy behaviour must stay within what a human could input** under the same
  frameskip/`game_speed`. No impossible gamestates.
- **Say so when the problem is bigger than the task.** If the real problem is
  architectural, or the task as framed cannot work, say that — once, with a
  recommendation — and land the actual request as well, or state plainly that
  you did not and why.

## Say how to run it. Every time.

> ### ANY TEST SHIPS WITH A LAUNCH COMMAND AND ITS EXPECTATIONS.
>
> **In the file, not in the reply.** A probe, a spec, a check — whatever it is,
> the header carries the exact line that runs it and what a pass looks like.
>
> The conversation that produced it is gone by the next session; the file is
> not. A test nobody can run is not a test, it is a claim — and a test you can
> run but cannot judge is worse, because it will be run and its output believed.
>
> Both halves are required:
>
> - **the command**, complete and pasteable — every flag, the `--log` that
>   matches `Dev.begin{log=}`, the `--marker`, the timeout, the env vars
> - **the expectation**, specific enough that a WRONG result is recognisable as
>   one. "SUMMARY: 8 passed" is not an expectation. "`0 -> 4x1 -> 6x24 -> 2x21`,
>   matching the table in wakeup-decoded.md" is.
>
> If a check's pass condition cannot be stated in advance, it is not ready to be
> written — that is gate 5 arriving early, and it is cheaper here.

**Never hand back work without the exact way to run or see it.** The reader does
not know which of the ~155 probes you just wrote, which tab a panel lives in, or which
of four log files it wrote. "I added a panel" is not a deliverable; a command
they can paste is.

Give, always:

- **The full command**, not a description of it. For a probe that means the
  whole `lemalta` line including `--alongside`, the `--log` name that matches
  the harness's own `Dev.begin{log=}`, the `--marker`, and the timeout.
- **Where the output lands** — the log, the `.ndjson`, the generated file. Name
  the path. `bprintf` output, for instance, lands in no file you can grep.
- **What a pass looks like**, so a wrong result is recognisable as one.
- **For anything with a UI: where it physically is.** Which window, which dock,
  which tab, and what it should say when it works.

That last one is not padding, and it is also where confident directions go
wrong. The second window's panels are **ImGui docks the user can rearrange**:
the same VSAV Flow tab appeared in a left-hand dock beside VSAV Timeline in one
screenshot and in the bottom tab strip among a dozen others in the next. So
"the 8th tab" was wrong, and so was the correction that replaced it.

Give the **stable** part — `Alt+L` opens the second window, then find the tab by
NAME — and say the layout is arrangeable rather than asserting a position. The
same applies to sizing: read `GetContentRegionAvail()` instead of designing for
a width you saw once. **If you have not looked at the thing you are describing,
say so** rather than inventing its location.

If you cannot state the command, that is a finding about the work, not a
formatting problem: something is not runnable yet, and saying so is the honest
handoff.

## Gate 6 — write it down, in the same change

**If you learned something that was not already written down, write it down
before the task is "done"** — a new address, a corrected layout, a disproved
assumption, a tool that silently no-ops, a lead you did not have time to chase.

**`fbneo-rr/TODO.md` is the running list, and it is part of the change, not a
chore afterwards.** It is cross-repo and it is *checkable*:

```bash
cd ~/dev/anita/fbneo-rr && python3 tools/todo-check.py   # exit 1 on any FAIL
```

Every thread carries `Status:` / `Next:` / `Verified:`. When you finish a piece
of work: **update the thread you touched, move its `Next` to what actually comes
next, bump `Verified` to the date you last checked the claims** (not the date
you last typed), and run the checker. If it fails, the record is wrong — fix the
record, not the checker.

A stale `Next:` is worse than an empty one, because it is *read and acted on*.
Two threads spent a day pointing at "fix `rawStateService`'s frame clock" after
that fix had already landed, so the next session's first move was to redo
finished work. Update it **when you finish the piece**, not at the end of the
session — context runs out mid-thread and there may be no later turn.

It is not a changelog: record what a successor needs to **act**. Say where the
finding came from — a bare fact is much less useful than a fact plus the command
that produced it. Audit your own writeup against what you actually found:
`LoadAnimationById` and the per-character `anim_table` addresses were found,
discussed, and left out of the handoff doc, which is exactly the failure that
doc exists to prevent.

Write it **when you find it**. Context runs out mid-thread; there may be no
later turn.

Findings about **the game** get published too, and which artifact you pick
decides whether anything reaches anyone. → `docs/publishing.md`

**Name it in the annotations too.** Gate 1 says read the annotations first; this
is the other half, and it was missing for a long time. We consumed 16,489
annotations and contributed nothing back, so every routine this project decoded
still showed in the debugger under Ghidra's auto-generated label — all eleven
per-character roll handlers read as `case_0`..`case_10`, and `0x027D52` carried
the name `Air_Hit`, which misled two separate sessions.

`annotations/vsavj.json` is a gitignored Ghidra export, so edits there are lost
on the next re-import. Add the name to **`annotations-overlay.json`** here
instead — hardware-keyed, version-controlled — and regenerate:

```bash
python3 tools/rewrite_annotations_hw.py          # merges the overlay
python3 tools/rewrite_annotations_hw.py --check  # runs inside check_all
```

Replacing a name Ghidra already has needs `"override": true` — deliberate
friction, so upstream RE is never clobbered as a side effect. Every entry cites
its source.

**`annotations-overlay.json` is the most contended file in the repo, and losing
entries in it is SILENT.** Every agent that decodes something writes here, so
several write concurrently — and **nothing detects a lost entry**: the file
still parses, `rewrite_annotations_hw.py --check` still passes, the specs still
pass, and the only symptom is a name that quietly isn't there any more. Measured
2026-08-06: one agent rewrote the file from an in-memory copy taken before
another's write, and **11 verified entries vanished** with every check still
green. **Re-read the file immediately before writing it, merge additively, and
never write it wholesale from a copy you have been holding.** If you find
entries missing, do not reconstruct them from a summary — a half-remembered
annotation misleads for years; get them from whoever verified the bytes. Bare hex in a comment is expanded to friendly names on the way out
(`+0x26` → `+0x26 (CHARSELECT_TIMER / DOWN_TIMER)`), and **every** claimant of a
phase-dependent address is listed rather than one being picked.

---

## Layout and conventions

```
scripts/
  app.lua config.lua globals.lua utilities.lua       the training stack
  core/ state/ ui/ dev/ trainers/ utilities/ tests/
  playground_*.lua  alloc_profile_run.lua  hitbox_*.lua
        ^ these STAY at scripts/ root: they load the stack, which reads
          images/ relative to cwd, and FBNeo chdir()s to the script's dir
  probes/<subject>/     wakeup blockstun anim hitbox moves physics
                        engine macro savestate css
tools/          Python: ROM readers, extractors, renderers (prefer a --check mode)
docs/           findings and reference; docs/dasm/ holds checked listings
dev-scripts/    savestates/ only — probes moved to scripts/probes/
```

Probe prefixes mean something: `investigate_` = an open question, the answer may
be wrong · `verify_` = asserts a known answer · `record_` = produces an artifact
· `playground_` = interactive, not a check.

- **Requires are dotted module names**: `require 'scripts.state.memory-map'`.
  Not cwd-relative paths — that form only worked from the repo root.
- **`.gitignore` is a denylist.** It used to be "ignore everything, allow back",
  which silently dropped new files from `git add` three times in one day.
- Logs and `.ndjson` streams are gitignored evidence; they land **beside the
  script**. Only what a reducer distills from them gets committed.

### Tests

```bash
lua scripts/tests/run.lua        # must stay 100% passing; the count is its last line
luac -p <file>                   # syntax-check any touched Lua
python3 tools/doc_links.py       # every path a doc names must exist
python3 tools/deps.py --check    # declared deps present, and no undeclared import
python3 tools/probe_headers.py --check   # a probe's header must match its Dev.begin
python3 tools/probe_headers.py --stale-logs   # logs no probe writes any more
python3 tools/game_coupling.py --check   # the game-agnostic core is still game-agnostic
python3 tools/selftest_check.py --check  # in-process C++ self-tests still perfect
```

> **A COUNT WRITTEN INTO PROSE IS STALE THE MOMENT SOMEONE COMMITS, and it is
> read as current.** `[MEASURED 2026-08-08]` five figures in this file were
> wrong at once — the suite (1249 against 1656), `tools/` (25 files against
> 35), the harnesses (138 against 152), `lemalta`'s subcommands (27 against
> 26) and the probes (92 against ~155) — every one of them the *correct* number
> on the day it was typed. Each is now a command instead, because the command
> cannot go stale. **Where a number can be derived, say how to get it rather
> than what it was**; where it genuinely cannot, date it and say what produced
> it.

> **RUN A GATE ON ITS OWN LINE. `checker | tail -3 && git commit` COMMITS ON
> RED** — the pipeline's exit status is `tail`'s, so a failing checker exits 0
> and the `&&` proceeds. `[MEASURED 2026-08-06]`, and it is the second time a
> failing `todo-check` was walked past here. Piping a checker through `tail` to
> shorten its output is the specific habit that does it. Test `$?`.

`selftest_check.py` exists because a check can be **green, correct, and read by
nobody**. The provenance panel's C++ self-test printed its score to the panel and
a log file and to nothing else, so when a lane count changed from 2 to 3 it went
**16/25 and stayed there** — noticed only because it appeared in a screenshot.
It fails on a bad score, a stale log, a zero-assertion run, **or a missing log**:
a tool that says "nothing to check" when its input is absent is the exact failure
it exists to close.

`game_coupling.py --check` guards a property that is **invisible in a diff**:
adding one `require` at the top of a file re-couples it to VSAV, and everything
downstream of it, with no other visible change. Measured — one require added to
`scripts/core/ringbuffer.lua` re-couples **7** modules. It compares against
`tools/game_coupling_baseline.json`; when a file legitimately becomes
game-specific, re-baseline with `--write-baseline` and say so in the commit,
rather than deleting the row. → `docs/game-bindings.md`, and
`docs/second-game.md` for what to lift when starting another game.

A falling spec count is not automatically a regression — deleting a mechanism
should delete the specs that asserted on it, and 1034 became 1017 on 2026-08-06
when the derived legend was retired. Say which it is when the number moves.

**A spec that passes alone and fails in the suite is state leaking between
specs, and it is a real defect rather than a test-ordering annoyance.**
`[MEASURED 2026-08-07]` `scrub_spec` passed 18/0 standalone and failed 2
registered, because another spec's fixture assigned hand-rolled 8-slot rings over
a module's real ones and never restored them. **Both failures pointed at the
wrong code** — one read as a seek-rule bug, one as a wrap-rule bug, and neither
was. Fix it on both sides: the spec reached into module internals, *and* the
module made that the easiest thing to do by exposing no "give me clean state"
call. A reset helper should take **no size parameter** — a test that can ask for
a small ring is a test that can leak one.

**None of these compile C++.** A bad edit deleted 120 lines of
`margin_publish.cpp` on 2026-08-06 and survived every line above, plus a 6/6
live probe. Only `lemalta build` sees it.

This file is mostly **pointers** now, and a stale pointer reads as a fact while
sending the reader somewhere empty. `doc_links.py` is what stops that; run it
after moving or renaming anything.

> ### NAME A DOC BY ITS WHOLE PATH. EVERY TIME.
>
> Any reference to a `.md` or `.html` file — in prose, in a comment, in a commit
> message, in a `Detail:` line — carries the **full path from the repo root**:
> `docs/tape-deck-architecture.md`, not "the tape deck doc" and not
> `tape-deck-architecture.md`. Cross-repo, include the repo:
> `phobos/docs/measurement.md`, `fbneo-rr/TODO.md`.
>
> **A bare filename is not a pointer, it is a hint**, and it costs a search every
> time it is read. There are two `TODO.md`, several `README.md`, and
> `RETIRE_FBNEO_TODOS.md` sits at a repo root while `settings-inventory.md` sits
> in `docs/` — a reader cannot guess which convention any given name follows.
>
> It is also what makes the reference **checkable**: `doc_links.py` verifies a
> path and can say nothing at all about "see the margins doc". A name it cannot
> resolve is a name nothing is watching, so it rots silently — which is the exact
> failure this whole section exists to prevent.

`deps.py` is the same shape pointed the other way: **`tools/` is stdlib-only**
(zero third-party imports — `deps.py --check` prints the file count it
scanned), which is why any of them runs on a bare
clone with no venv and no install step. The audit walks every
import and fails on one that is third-party and undeclared, so that property
cannot be lost quietly. `pyproject.toml` also declares the SYSTEM binaries —
lua, luac, jq required; ImageMagick, ffmpeg, radare2 optional — each with what
breaks without it and the install line.

Register new specs in `scripts/tests/run.lua`. Stub `memory` **per test**, not
at require time, and **restore before asserting** — the assert helpers raise, so
a stub restored after an assertion leaks into every later spec.
→ `docs/harness.md` §7

---

## Working alongside other agents

`fbneo-rr` in particular is frequently active, and sessions in *this* repo
overlap too.

- **Check `git status` before committing** — you may find changes that are not
  yours, interleaved in the same files. Don't sweep up someone else's work.
- **Commit your own new files the moment they exist.** Two new files were swept
  into a concurrent session's commit because they sat untracked. A worktree was
  once force-removed here, taking uncommitted work with it.
- **Do not push without asking**, whatever a repo's visibility. Before any push,
  state the branch, its upstream, and what rides along.
  → `docs/publishing.md`
- **NAME A STAGE, A PACKAGE OR A PHASE. NEVER NUMBER IT. `[ADDED 2026-10-04]`**
  **DECIDED BY THE USER 2026-08-17, RESTATED 2026-10-04:** *"we should NEVER use
  numbers. only semantic names."* This bites hardest in a workspace where
  sessions overlap, which is why it sits in this section: two authors who never
  met cannot spell two different names the same way, but they will both reach
  for `N2`. A number is acceptable only where it is the **data** — a count, a
  measured quantity, a format version a reader must compare.

  `[MEASURED 2026-10-04]` `G3` already named three unrelated jobs across this
  workspace — a canvas gap and an RE probe class in `nbneo-rr/docs/`, and a
  Lua binding in a cross-repo proposal — and the third reached
  `nbneo-rr`'s commit `0ee290e` **permanently, with its definition in no
  repo at all** (it lived only in `~/dev/anita/proposals/`). A plan that numbers
  its packages exports those numbers into every repo that executes it, into
  commit messages, where nobody can rename them.

  **Owners, so this is not a fourth copy:** `nbneo-rr/CLAUDE.md` §4 owns the
  rule and the `slice 7` collision behind it; `nbneo-rr/docs/refactor-names.md`
  owns that repo's machine-refactor names; `~/dev/anita/proposals/README.md`
  owns the names for cross-repo proposals and is the only place their retired
  numbers appear.
- **`~/dev/anita/proposals/` IS THE CROSS-REPO CHANNEL, AND IT IS INTENTIONALLY
  UNCOMMITTED. `[ADDED 2026-10-04]`** **DECIDED BY THE USER 2026-10-04:**
  *"proposals are intentionally uncommitted so that we can communicate files and
  fixes between agents."* `~/dev/anita` is not a repository and is not meant to
  become one — that is the point: a session here and a session in `nbneo-rr`
  share no branch, index or remote, so a plain directory at the workspace root
  is the one place both can read and write. **Committing it, or moving a file
  out to "make it durable", defeats its purpose.** A finding graduates instead:
  the owning repo's session lands it there as tracked prose, in its own commit.

  **Do not confuse it with `nbneo-rr/PROPOSALS/`**, which means nearly the same
  English and has the INVERSE rule — its `.md` files are tracked and only
  `PROPOSALS/scratch/` is ignored. `[2026-10-04]` a session read this
  directory's missing `.git` as an oversight and recommended `git init`,
  precisely because the in-repo convention is the opposite. **Write the path,
  never the bare word.**

  Because it is outside version control it exists **only on this filesystem**:
  nothing scans it, no gate can report a file missing from it, and it does not
  survive a clone. So name the full path, say in your message that you put
  something there, and treat nothing in it as evidence until it graduates with
  its command and its measurement. `~/dev/anita/proposals/README.md` owns the
  protocol; `nbneo-rr/CLAUDE.md` §5 carries the comparison from the other
  side.
