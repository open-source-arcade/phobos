# captures/ — pictures a run produced

**The images here are evidence, not artifacts.** They are gitignored for the
same reason `*.log` and `*.ndjson` are: a raw stream is what a run emitted, and
only what a *reducer* distills from it gets committed. The distilled result of a
capture belongs in the probe's own header, as a `[MEASURED]` line.

The **directories** are tracked (via `.gitkeep`); their **contents** are not.
That is deliberate — Lua cannot `mkdir`, so a probe writing here needs the
folder to already exist. See "Why the tree is committed empty" below.

## The layout mirrors `scripts/probes/`

```
captures/
  anim/  blockstun/  css/  engine/  hitbox/
  macro/ moves/      physics/ savestate/ wakeup/
  manual/
```

One directory per probe subject, named identically to `scripts/probes/<subject>/`,
so a capture is findable from the probe that made it and vice versa without a
lookup table. `manual/` is the exception: shots taken by hand rather than by a
probe.

**Why not one flat folder.** There is already one — `~/Documents/screencaps4claude/`,
which `lemalta screenshot` writes to and which currently holds 103 files with no
grouping. Finding "the hitbox capture from the sync investigation" in there means
knowing its date. Grouping by subject is the cheapest thing that stops that, and
it costs nothing because the taxonomy already exists.

**Why not beside the probe.** FBNeo `chdir()`s to the script's directory, so
that is where a relative path lands by default — which is how
`verify_composited_readback`'s 3.3 MB BMP ended up in `scripts/probes/engine/`.
Scattering binaries through a source tree is how an untracked file gets swept
into someone else's commit, which `.gitignore` already warns about two lines
above the rule that now covers them.

## Writing here from a probe

Use `Harness.capture_path(name, subject)` — never a hand-built relative path.

```lua
local Dev = require 'scripts.dev.harness'
local path = Dev.capture_path("readback.bmp", "engine")
gui.savescreenshot(path)
```

Override the root with `VSAV_CAPTURE_DIR` for a one-off run.

## `fbneo-rr/captures` MUST be a symlink to this directory

```
fbneo-rr/captures -> ../phobos/captures      # exactly like fbneo-rr/scripts
```

**Without it, every capture silently fails to resolve.** This is not a
convenience; it is load-bearing, and the reason is worth understanding because
it is the lexical-`..` hazard this workspace has been bitten by before —
measured here [MEASURED 2026-08-05] by
`scripts/probes/engine/investigate_capture_cwd.lua`:

`fbneo-rr/scripts` is a symlink to `phobos/scripts`, so the emulator's cwd is
`fbneo-rr/scripts/probes/<subject>/` *through the symlink*. Writes land at the
real path — the OS follows it. But **Wine resolves `..` lexically**, so from
that cwd:

| spelling | resolves lexically to | result |
|---|---|---|
| `../../../scripts/dev/harness.lua` | `fbneo-rr/scripts/…` → follows symlink | **readable** |
| `../../../captures/README.md` | `fbneo-rr/captures/…` | **not readable**, without the symlink |

Same depth, opposite answers — which is exactly what made this confusing, and
exactly why the marker probe is anchored on a file rather than on a counted
depth.

Two corrections to what was believed before that run, both worth having:

- **`../` chains DO work under Wine.** `harness.lua`'s two-cwd note says "every
  `../`-prefixed spelling fails there"; the sweep shows they resolve fine. What
  fails is a `..` that climbs *out of a symlinked tree*.
- **Load-time and callback-time cwd were IDENTICAL** in that run — both the
  probe's own directory. The two-cwd note describes them as different. It may
  still be true for other entry points; it was not true here, and a resolver
  built on the difference would have been built on sand.

## Why the tree is committed empty

A probe cannot create its own directory: Lua has no `mkdir`, and `os.execute`
under Wine is a different filesystem namespace from the one the harness reasons
about. So the directories must exist before the run, which means they must be in
git, which means `.gitkeep`.

If you add a probe subject under `scripts/probes/`, add the matching directory
here in the same change — otherwise the first capture from it silently fails to
open, and `gui.savescreenshot` reports "could not write", which reads like a
permissions problem rather than a missing folder.
