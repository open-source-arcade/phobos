# phobos

Vampire Savior (CPS2) from the inside: a training mode, a map of the game's memory, and the tools and notes used to
work them out.

**You must supply your own ROM!**

## Just want to play?

Get the training mode from **[VSAV_Training](https://github.com/NBeing/VSAV_Training)**, which has the install steps
for Windows, Linux and macOS and a video guide. It runs on Fightcade 2.

This repo is where that training mode was developed further and where the research lives. Its training-mode code is
now frozen: new features go into a rebuilt version that is not public yet.

## What is here

| Where | What |
|---|---|
| `scripts/state/memory-map.lua` | **the memory map**: what each address in the game's RAM means, and how we know |
| `docs/` | how the game works, one topic per file |
| `docs/dasm/` | checked disassembly listings |
| `scripts/` | the training mode, in Lua |
| `scripts/probes/` | scripts that measure the running game |
| `tools/` | Python tools that read the ROM, search the notes and draw timelines |
| `annotations-overlay.json` | names and comments for routines in the ROM |

Good places to start:

- `docs/game-loop.md`: what the game does each frame
- `docs/animation-pipeline-decoded.md`: from an animation to the sprites on screen
- `docs/wakeup-decoded.md`: knockdowns, rolls and getting up
- `docs/attack-phases-decoded.md`: startup, active and recovery

Two pages open straight in a browser once downloaded: `docs/vsav-sprites.html` (sprites) and
`docs/wakeup-timeline.html` (wakeup timings).

Claims are tagged with where they came from: `[ROM]` read from the game's code, `[MEASURED]` measured in a running
game, `[OBSERVED]` seen, `[OPEN]` not settled.

## Using the tools

The Python tools need Python 3.11 or newer and no extra packages. Searching the notes works from a plain clone:

```bash
python3 tools/re_search.py "down timer"    # search every source for a topic
python3 tools/re_search.py --addr FF8439   # everything known about one address
```

It says so when a source is missing: some of them, and the emulator and launcher the probes run on, are in repos that
are not public. Tools that read the ROM need your own copy of it.

To run the tests:

```bash
lua scripts/tests/run.lua
```

They are written for Lua 5.1. On Lua 5.4, two of them are known to fail.

The working rules for this repo are in `CLAUDE.md`.

## Related

- [Gouki](https://github.com/open-source-arcade/gouki): the same kind of work for more CPS2 games
- [Sprite and stage viewer](https://fractal.mom/gouki/), [wikis](https://fractal.mom/gouki/wiki/) and
  [fact database](https://fractal.mom/resavior/), online

## Thanks

Shoutouts to: Dammit and Jed for their wizardry, Grouflon (Stole their 3s training mode menu, and settings workflow!)
and the VSAV Community.

BIGGEST SHOUTOUT to KyleW! This definitely would not have happened or continued without you.

`N-Bee`

Questions? Find me in the Vampire Savior Discord's #development channel.

Vampire Savior and its artwork belong to Capcom. This is an unofficial fan project.
