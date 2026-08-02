# Working in phobos

A README for Claude. Every rule here exists because ignoring it cost real time
in this repo — the examples are actual mistakes, not hypotheticals.

## What this repo is

VSAV (Vampire Savior, CPS2) training-mode Lua, loaded by FBNeo. It is the source
of truth for the RAM map. Related checkouts, all under `~/dev/anita/`:

| repo | role |
|---|---|
| `phobos` | this repo — training scripts, dev harnesses, tooling |
| `fbneo-rr` | the emulator fork (C++). Another agent often works here |
| `lemalta` | the launcher/test runner (`lemalta test`, `launch`, `doctor`) |
| `vsav-knowledge` | published knowledge base; mirrors this repo's map |

Never hardcode paths between them. They have been renamed and regrouped more
than once, and every hardcoded path broke. `lemalta` resolves them by content
(`lemalta check-links` verifies).

## Before writing a probe, read the existing RE

`~/dev/anita/fbneo-rr/annotations/vsavj.json` holds **16,453 Ghidra
annotations** — 12,582 with labels. Much of this game is already reverse
engineered. Query it first:

```bash
python3 - <<'PY'
import json,re
d=json.load(open("annotations/vsavj.json"))
pat=re.compile(r"YOUR TOPIC", re.I)
for k,v in sorted(d.items()):
    if pat.search(v.get("label","")+" "+v.get("comment","")):
        print(k, v["label"], "|", v["comment"][:70])
PY
```

`scripts/state/breakpoint-catalog.lua` is 585 of these already indexed by
character; `tools/annotations_xref.py` diffs them against the RAM map.

**This is the single most expensive lesson from this repo.** Investigating the
character-select screen, four probes were written from scratch to rediscover the
cursor address, the ready-state, and how selection works. The annotations
already documented all of it — including `0xFF8842` "Start inputs at
Random-Select Counter", which explains a failure that was instead chased by
guessing buttons for hundreds of frames. One of the probe-derived conclusions
was also *wrong* and got committed as fact.

Empirical runs are for **confirming** known RE, not substituting for reading it.

### Querying it narrowly fails the same way as not querying it

Two later sessions *did* query the annotations and still reached a wrong
conclusion. Both failures are cheap to avoid:

**Search the topic, not the structure name you already have in mind.** A
search for sprite-*structure* labels returned six hedged `?_` names, and the
handoff doc concluded from that "the sprite structures are barely reverse
engineered — derive from `cps_obj_tap` instead". A broad
`anim|sprite|idle|walk|dash|attack|frame` search returns **439** entries,
including a `<XX>_anim_table` for all 15 characters and **110 individually
named Demitri animation blocks** — every normal, special, throw, super, taunt
and dash, with addresses and sizes. The data was named confidently all along;
only the sprite *plumbing* is hedged. Grep wide, then narrow.

**Check which character your capture is on before judging coverage.** The same
doc probed Morrigan, whose region has essentially no named blocks, and
generalised to "the annotations are thin". Coverage is very uneven — Demitri is
richly annotated, most characters are not. A capture of the wrong character
looks exactly like an absence of data. This is the same failure as
settle-and-hope one section down: measuring the wrong window and believing the
result.

## Anything novel goes in a doc, in the same change that found it

A finding that exists only in a chat transcript is lost. The rule is simple:
**if you learned something that was not already written down, write it down
before the task is "done"** — a new address, a corrected layout, a disproved
assumption, a tool that silently no-ops, a lead you did not have time to chase.

Two things this is not. It is not a changelog: record what a successor needs to
*act*, not what you did. And it is not a place for confidence you have not
earned — mark claims (`[ROM]` / `[MEASURED]` / `[OBSERVED]` / `[OPEN]`) so the
next person knows what to trust, and record **dead ends and negative results
too**, since an unrecorded dead end gets rediscovered at full price.

Say where the finding came from. A bare fact is much less useful than a fact
plus the command that produced it.

**This has already gone wrong here.** `LoadAnimationById` and the per-character
`anim_table` addresses were found, discussed, and left out of the handoff doc,
which is exactly the failure that doc exists to prevent. Audit your own writeup
against what you actually found before calling it done.

### Findings about the GAME go in the wiki, and amend what is stale there

`~/dev/anita/vsav-knowledge` is the community reverse-engineering wiki. Docs
in *this* repo are for how our tooling works; anything true about **Vampire
Savior itself** — an address, a data structure, a RAM field, a corrected
assumption — belongs in the wiki as well, in the same change that found it.

**FOUR artifacts there look like "the wiki" and they hold DIFFERENT content.**
Picking the wrong one publishes nothing, and that has now happened twice, in
two different directions:

| artifact | what it actually is | engine RE? |
|---|---|---|
| `site/out/` + `tools/build_site.py` | the **generated, published site** | **YES — this one** |
| `vsavwiki_tiddlywiki.html` | single-file TiddlyWiki, **PalMod/palette data** | no |
| `vsav-wiki-clean/*.md` | scraped Mizuumi mirror | no, editing does nothing |
| `wiki/*.json` | per-character framedata | no |

**Engine RE is published by editing `scripts/state/memory-map.lua` HERE,
committing here, then regenerating in vsav-knowledge:**

```bash
python3 tools/gen_memory_map.py     # memory-map.lua  -> data/memory-map.json
python3 tools/build_site.py         # data/*.json     -> site/out/
python3 tools/check_all.py          # must be 5/5
```

No HTML and no Markdown is ever hand-edited. **Commit in phobos first** — the
generator deletes what phobos does not yet have.

Both failures cost real work:

- **2026-08-01, wrote the mirror.** The jump-kinematics table at `0x0BDB7A`,
  the Anakaris outlier and the `+0x140` sub-state machine went into
  `vsav-wiki-clean/*.md` and were reported as "the wiki debt is cleared".
  Nothing was published.
- **2026-08-02, this file said the TiddlyWiki was the source of truth.** It is
  not, for engine work. Measured before correcting it: a full-text search of
  all 74 tiddlers for `Ground-Roll`, `Throw-Tech`, `0xFF84`, `Get-Hit`,
  `Hitbox`, `Player struct` and `Frame Data` returns **zero** hits. It is
  characters, stages, `sGame_PaletteDataset`, `ColMode formats`.

Practical rules:

- **Name the artifact and confirm the finding is in it** before claiming
  anything is published. Grep the built page, not your intent.
- For **palette / sprite / stage** knowledge the TiddlyWiki *is* right — use
  `~/dev/anita/vsav-rewiki/twctl.py` (private,
  `open-source-arcade/vsav-rewiki`). It routes writes through the official
  TiddlyWiki CLI, never writes in place, backs up first, and refuses to write
  if any tiddler would be lost. **Never hand-splice the HTML**: a malformed
  store corrupts it silently — it still opens, and tiddlers are just gone.
- `check_all.py` failing is a real signal, not background noise. On 2026-08-02
  its `gen_lua_api` failure was dismissed as another repo's churn; it was
  actually *our own* API surface (`spec.*`, `savestate.library*`) missing from
  the published reference — 23 → 28 modules, purely additive, zero removals.

**Amending what is already there is half the job, not a bonus.** The wiki
carried `0xbce7a | ? animations` for years; it is the master animation-table
pointer array, and we could name it because all sixteen of its entries matched
tables we had derived from the other direction. Look for the entry your finding
*corrects or completes* before adding a new one — an unnamed table you can now
name, a field documented without the sign convention that makes it usable.

**Check every address against the ROM before publishing it, not after.** Five
of the sixteen rows in that table were wrong on the first pass because they
were transcribed from notes rather than read from the image. Wrong addresses in
a shared wiki are worse than no addresses: they cost someone else a debugging
session, and they carry our name.

Two mechanical traps to respect when quoting addresses (both documented on the
page now): the program ROMs are byte-swapped per 16-bit word, and below
`0x100000` opcode and data views are different bytes entirely.

`open-source-arcade/vsav-knowledge` is **private as of 2026-08-02** (it was
public; one push carried 66 files of scraped Mizuumi assets, an ad script
among them, which is reason enough). Commit freely; **do not push without
asking** —
publishing to a shared repo is the user's call, not ours, whatever its
visibility. Its default branch is `master`, not `main`.

## A probe should either use existing tooling or become some

Before writing a one-off probe, look at `tools/` and `scripts/dev/` — the thing
you need often exists (`ghidra_rom.py` for ROM reads, `re_search.py` and
`annotations_xref.py` for existing RE, `investigate.lua` for RAM/CPU
experiments). Reach for those first.

When nothing fits, **the question is whether the probe should be a tool, not
whether writing one is in scope.** The signals are: you would run it more than
once, someone else would want the same answer, or its result deserves auditing
later. `frameskip_from_rom.py`, `css_grid_from_rom.py` and
`anim_names_from_rom.py` all started as throwaway scripts and are now the
reason those tables can be re-derived instead of trusted.

The shape that keeps paying off: **read the authoritative source, audit the
committed copy against it, and report what disagrees** — rather than a script
that prints an answer once and is deleted. Extend an existing tool with a flag
before adding a new one.

## Say so when the problem is bigger than the task

If the real problem is architectural, or the task as framed cannot work, **say
that** — clearly, once, with a recommendation — instead of quietly delivering
the narrow thing. Proposing a new tool, a refactor, or a different approach
entirely is welcome and expected, including when nobody asked.

Two conditions. Land the actual request as well, or state plainly that you did
not and why; a design opinion is not a substitute for the work. And keep the
proposal proportionate — a paragraph naming the problem, the suggested fix, and
its cost beats a document nobody asked for.

## Use the test harness, and let it fail fast

Harnesses live in `dev-scripts/`, run via lemalta:

```bash
lemalta test --lua /home/nbee/dev/anita/phobos/dev-scripts/foo.lua \
  --log foo.log --marker FOO_DONE --timeout 200
```

Headless by default (`--target desktop` to watch). Waiting for a window is the
default — without it `pBurnDraw` is never set and objtap-style captures silently
return zero. On timeout, lemalta collects evidence (screenshot, window titles,
logs) into `logs/evidence/`.

Always start a harness with `scripts/dev/harness.lua`:

```lua
local run = Dev.begin{
  log = "foo.log", marker = "FOO_DONE",
  savestate = "savestates/whatever.fs",       -- optional: load it first
  require = { character = {[1] = "MO"}, in_match = true, inputs = true },
}
if not run then return end        -- aborted; SUMMARY + marker already written
```

Preconditions abort with a parseable `SUMMARY:` line, so lemalta fails in
seconds naming the cause instead of timing out after minutes. Three runs once
produced confident conclusions against a rig where the assumed character was
never loaded and no input ever landed; that is what `require` prevents.

Use `Dev.check(run, cond, "description")` for assertions and `Dev.finish(run)`
at the end.

## Verify that a check can actually fail

A check that cannot fail is worse than no check, because it reads as evidence.
A cross-check written here compared `ExecHooks` against only the *generated*
subset, which by construction could never contain them — it always passed and
proved nothing. Before trusting a new check, make it fail on purpose once.

## Don't restate authoritative data

`scripts/utilities/game_memory.lua` owns the char_id table.
`scripts/state/memory-map.lua` owns addresses. `scripts/state/game-phase.lua`
owns match/CSS phase.

A hand-written char_id table was added here rather than calling
`get_character()`; it had Demitri and Morrigan inverted, so a whole run armed
one character's breakpoints while driving the other's inputs. If you need a
mapping that exists, import it.

`memory-map.lua` is authoritative and `vsav-knowledge` mirrors it — **commit
here before regenerating the KB**, or its generator will delete what this repo
doesn't yet have.

## Measure before explaining

Two wrong diagnoses in one session, both from over-explaining a single
observation:

- "ImGui has zero device-lost handling" — from grepping one file. The reset path
  was fully handled; the real gap was a device *replacement*.
- "the character-select cursor changes on its own" — a theory invented to fit one
  odd read. Measured directly: 0 changes across 720 frames.

State what was observed, then measure the explanation before asserting it.

## Other agents work in these repos

Check `git status` before committing — you may find changes that are not yours,
interleaved in the same files. A worktree was force-removed here once, taking
uncommitted work with it. Commit your own work promptly; don't sweep up someone
else's.

`fbneo-rr` in particular is frequently active. Coordinate before editing.

## Tests

```bash
lua scripts/tests/run.lua        # must stay 100% passing
luac -p <file>                   # syntax check any touched Lua
```

Register new specs in `scripts/tests/run.lua`.

**Stub `memory` per test, not at require time.** Every spec is required before
any test body runs, so a require-time assignment is clobbered by whichever spec
loads last — and clobbers others in turn. This broke twice.

## Conventions

- Requires are dotted module names: `require 'scripts.state.memory-map'`. Not
  cwd-relative paths — that form only worked from the repo root and is why a
  `scripts` symlink used to be needed.
- `.gitignore` is a **denylist**. It used to be "ignore everything, allow back",
  which silently dropped new files from `git add` three times in one day. Keep
  it a denylist.
- Dummy behaviour must stay within what a human could actually input under the
  same frameskip/`game_speed` settings. No impossible gamestates.
- Some addresses are phase-dependent — the same bytes mean different things on
  the select screen and mid-match (char_id `0x0B` is Zabel in one context and
  Random Select in another). Qualify *when* a value is read before naming it.

## Loading the training stack from a harness

`scripts/vsav_training_master_script.lua` is an ENTRY POINT, not a
library. Three separate things bite, and all three present identically
as a silent hang:

1. `require` **never returns** -- it ends in `while true do ... end`.
   Everything after the require is dead code. Require
   `scripts.app` instead, which does the same wiring and RETURNS; call
   `app.run()` last, or `app.step()` to drive frames yourself.
2. The stack reads assets **relative to cwd**, and FBNeo chdirs to the
   script's own directory. `inputHistory.lua` does
   `gd.createFromPng("images/1_dir.png")`, which only resolves from
   `scripts/`. A harness in `dev-scripts/` dies with "attempt to index a
   nil value".
3. Loading **yields**, so it cannot be wrapped in `pcall` -- "attempt to
   yield across C-call boundary", before the stack ever loads.

`emu.registerbefore/after` REPLACE rather than chain. Registering after
the app loads silently drops the app's own hooks; intercept the
registration function before requiring the app instead.

The stack's controller also overwrites `joypad.set` later in the frame,
so a probe that loads the stack cannot drive input. Patching global
`joypad.set` to merge inputs breaks startup outright. Drive input in a
harness that does NOT load the stack (like the savestate sweep), and
hand state over via a savestate.

## Sample on the TICK clock, not the frame clock

VSAV computes logic on an internal frameskip cadence: at "turbo 3" one
tick in four is computed and **never displayed**. Anything hooked to
`emu.registerbefore` is structurally blind to those ticks -- a state
that exists only inside one is invisible, deterministically, on a known
schedule (`scripts/state/frameskip.lua` can predict exactly which).

`scripts/core/frameskip-service.lua` publishes a per-TICK stream via an
exec hook at the frameskip routine's return, and
`scripts/dev/investigate.lua` defaults to it. Note the service registers
its hook in ITS `registerStart`, which only runs during a full app boot
-- a lightweight harness must start it explicitly or the stream never
fires and the run times out with no samples and no error.

Beware which denominator a rate has. At turbo 3 the per-TICK skip rate
is 0.250 but a probe sampling once per DRAWN frame sees 0.333. Comparing
one against the other sent a whole investigation hunting a decoding bug
that did not exist.

## Hook rates are an emulator property, and it has now flipped TWICE

**Current state (measured 2026-07-31 against fbneo-rr `43a942246`): every exec
hook fires `1.000x` per logical tick.** Do not dedupe against run-ahead.

The history is the lesson, because this repo has now been wrong in *both*
directions and committed each one as fact.

**Wrong once:** the frameskip hook sat on `0x008E6A`, a bare shared `rts` with
four converging paths, which looks exactly like the cause of a measured ~2x
rate. It is not -- `0x8E6A` fires 1.000 times per tick, and `docs/game-loop.md`
had already recorded that. The theory was written without reconciling against
it.

**Wrong twice:** the real cause was run-ahead -- `run.cpp` steps each displayed
frame twice and throws the second away, and both steps used to reach Lua. True
at the time, and written into three files as a standing fact. It is now **fixed
in the emulator**: `74377fd75` gates every Lua hook on `!SpecIsResim()`, so
speculative steps never reach a script. The workaround outlived the bug, and a
dedupe keyed on `emu.framecount()` was left silently **dropping a real tick**
every time one displayed frame advanced the logic clock twice (0.909/tick at
turbo).

`nVidRunahead` is also **2** now, not the `1` those files claimed.

The airtight test is one line: hook `0x008E10`, the `addq.b #1, 0x81(a5)` that
increments the counter, and compare hits to the counter's own delta. No claim
about addresses survives that. `scripts/probes/engine/investigate_exec_hook_rate.lua` does it
at three game speeds, two addresses, both hook APIs.

**A 1.000 rate does NOT by itself mean the gate works.** "Run-ahead absent" and
"run-ahead gated" produce the identical number, and an earlier version of that
probe asserted the former from exactly this reading. To separate them you need
`emu.resim_steps()` to have *moved* while `emu.is_resim()` never read true
inside a hook -- `scripts/probes/engine/investigate_runahead_engaged.lua` measures both
(+458 resim steps over 240 frames, 0 in-hook resim observations).

Practical rules:

- **Re-measure the rate before trusting any of this.** It has changed under
  this repo twice without notice, from another repo, mid-session.
- Verify at game speed 0 **and** a turbo setting. Speed 0 reads a clean 1.003
  whether or not turbo ticks are being dropped, so the regime harnesses pin by
  default is the one regime that cannot expose the bug.
- Deduplicate on `LOGICAL_FRAME_COUNTER` moving *forward*. Never on
  `emu.framecount()`: at turbo one displayed frame legitimately computes two
  logic ticks and the second is real.
- A hook used as "did this EVER fire" was always safe -- zero stays zero.

## Don't settle-and-hope; gate on state the game publishes

Twice in one session a probe used "wait N frames, then sample" and
silently measured the wrong window: a 60-frame settle outlasted the
~40-frame jump it was meant to capture, and a match-start sample sat
inside the round-start freeze so nothing animated. Both produced clean,
confident, meaningless output.

Gate on something the game says: `scripts/state/game-phase.lua` for
match/CSS phase, `0x12D` ("In-Match, No Active Battle Indicator") for
the round-start freeze, then add a margin.

## Make the instrument prove it could have failed

A measurement that cannot detect the thing it is for reads exactly like
a clean result. Two habits that caught real problems today:

* **Run the control.** Two runs of IDENTICAL code disagreeing is the
  cheapest possible check. A hitbox fingerprint "regression" turned out
  to be pure frameskip phase noise, and only the control found it.
* **Assert the input varied.** `investigate.lua` fails a run with only
  one distinct state; the sync probe fails when a one-frame shift would
  be undetectable; `sprite-map` refuses a palette that never changes
  (a static HUD is a perfect constant function of the animation and
  would otherwise join the character's sprite group).

## Some API gotchas that fail silently

* `memory.getregister` wants a CPU-qualified name: `"m68000.d0"`, not
  `"d0"`. Bare names return nil, so a hook looks like it captured no CPU
  state rather than like the question was malformed.
* `imgui.TextColored` takes **0-255** components in this binding, not
  ImGui's native floats. Floats render near-black.
* `imgui.Checkbox` returns **(changed, new_value)**. Keeping the first
  return makes every toggle snap back the following frame.
* `lemalta --target` / `--lua` are TOP-LEVEL options: they precede the
  subcommand (`lemalta --target desktop test ...`).
* `lemalta --log` does NOT tell the script where to write. The harness writes
  to the name hardcoded in its own `Dev.begin{log = ...}`; `--log` only says
  which file lemalta *polls* for the marker. Pass a different name and lemalta
  watches an empty file until it times out, collects evidence, and reports a
  hang -- while the script ran fine and wrote its results elsewhere. Two runs
  were diagnosed as flakes on this before the empty log gave it away. If a run
  times out with a **zero-byte** log, check this before anything else.
* `lemalta status` already exists (live FBNeo instances) -- it is not a
  free name for a cross-repo version command.

## Reading the ROM

Use `tools/ghidra_rom.py`, not a hand-typed `analyzeHeadless` line. It
resolves the install and project by content (the way lemalta resolves
its siblings), and caches dumps by range -- 5.7s to 0.03s on a repeat.

It deliberately refuses to guess between projects: this machine holds
both `vsavj.gpr` and `revsav.gpr`, and picking alphabetically reads a
DIFFERENT program image where addresses still resolve and bytes still
look plausible.

And prefer the instructions over the annotation prose when they
disagree. `0x008E5E`'s comment says "% 31"; the instruction is
`ANDI.W #$001F` -- mod 32. Assuming 31 gave 8/31 = 0.258 for a rate that
is really 8/32 = 0.250, and cost an afternoon.

### There is no single merged ROM image -- there are TWO, and they disagree

The eight program ROMs in `fbneo-rr/roms/vsavj.zip` merge into one 4 MB
image, but *which* 4 MB image depends on what you are reading, and picking
the wrong one returns confident garbage rather than an error. Both cached
under `.ghidra-cache/`:

| image | built by | correct for |
|---|---|---|
| `program-image-true.bin` | mbdcps2 decryption | **code** -- disassembly, instruction fetches |
| `program-image-data.bin` | concat + word byte-swap | **data** -- tables read by the running game |

Two separate corrections are involved, and they are independent:

1. **Byte order.** Concatenate `vm3j.03d` … `vm3j.10b` in that order (8 x
   0x80000) and every 16-bit word is byte-swapped against the 68000's
   big-endian view. `0xBCE7A` reads `11 00 2C 2C` where the address is
   `0x112C2C`. `data_image()` in `tools/anim_names_from_rom.py` builds and
   caches this.
2. **Encryption, below `0x100000` only.** CPS2 decryption applies to
   *instruction fetches*; data reads see the raw ROM. **1,044,428 of
   1,048,576 bytes differ** between the two views there. From `0x100002`
   up they are byte-identical -- only the single word AT `0x100000` differs,
   2 of 3,145,728 bytes, the boundary itself. That is why the animation data
   reads fine either way, and why this stayed invisible until the character
   data tables at `0xBCE7A` were read and came back as noise.

   Measured, not assumed: an earlier draft of this said "identical above
   `0x100000`" and a spot check found the boundary word. State the range you
   actually compared.

**The tool now refuses to guess.** `dump()` raises `AmbiguousView` for any
read below `0x100000` that does not say `view="code"` or `view="data"`; the
CLI takes `--code` / `--data`. Above `0x100000` the views agree and no flag is
needed. This replaced a documented hazard that "the tool has no way to warn
you" about -- the wrong view returns plausible bytes, so it was silently wrong
rather than an error, which is how the `0xBCE7A` tables came back as noise.

Practical rule: **the disassembler's view is the wrong view for a data
table below `0x100000`.** The tables at `0xBCE7A`/`0xBCEFA`/`0xBCF7A`/
`0xBCFFA`/`0xBD07A` all live there.

There is also a THIRD image-space gotcha, unrelated to either: the Ghidra
image is *shifted* against the hardware above `0x15C000` -- `+0x00` below
`0x15C000`, `+0x1C` to `0x1CBE00`, `+0xF4` beyond. Twelve characters'
animation data read 28 or 244 bytes short before this was found, and a
subagent's report of `+0xF4` was dismissed because the three addresses
spot-checked against it all happened to fall in agreeing regions.

**The annotations are keyed by Ghidra address, but that is a one-time fact
to fix, not a standing dependency.** `fbneo-rr/annotations/vsavj.json`
(16,453 entries) is Ghidra-keyed, so a naive lookup by a real address finds
nothing across two-thirds of the ROM. `ghidra_rom.true_addr()`/
`ghidra_addr()` exist to correct that -- but calling them on every lookup,
forever, would wrongly make Ghidra a permanent runtime dependency of every
future tool. It was only ever the tool the *original* annotation effort
happened to use.

`tools/rewrite_annotations_hw.py` rewrites the whole file through
`true_addr()` **once**: every consumer after that reads hardware addresses
directly, no shift logic, no Ghidra involved. Verified on the real file
before trusting it, not assumed: 0 collisions (the shift is injective per
range), 0 round-trip mismatches on all 16,453 keys, and -- the check that
actually matters -- 0 of the 599 entries whose label/comment *text*
contains a hex-looking number fall inside a shifted range, so no prose goes
stale either. 4,416 of 16,453 entries actually move; `AN_anim_table` is one
of them, Ghidra `0x18AF7A` -> hardware `0x18AF96`.

Output is a sibling file, `vsavj-hw.json`, next to the source. `annotations/`
is gitignored in `fbneo-rr` (generated, large, regenerable -- same as
`vsavj.json` itself), so this stays local and is regenerated with
`tools/rewrite_annotations_hw.py`, not committed.
