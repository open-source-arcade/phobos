# What actually runs each frame, measured

Companion to `game-loop.md`, which walks the frame from the disassembly. This
records what was OBSERVED running, in what order and how often, by hooking 20
annotated addresses in a live match and cutting at frame boundaries.

Where the two disagree, that disagreement is the finding. Source:
`scripts/investigate_frame_order.lua`, 240 frames, Demitri vs Morrigan,
120 idle then 120 holding LP.

> **The rates below were taken WITHOUT pinning the game speed**, so frames may
> have been skipped during the capture. Rates counted per DRAWN frame are only
> meaningful if drawn frames are every tick. `Dev.begin` now forces speed 0 for
> every harness, so a re-run will be clean -- and the `Get_CPS2_Inputs` anomaly
> below is the first thing to re-check, because frameskip is a candidate
> explanation for it. Treat the ordering as sound and the absolute rates as
> provisional.

---

## Firing rates `[MEASURED]`

The rate says more than the label does.

| routine | per frame | reading |
|---|---|---|
| `DrawFrame_Rendering` | **1.00** | the frame marker -- the only routine that fires exactly once |
| `Walking_InputCheck` | 1.90 | **once per player** |
| `Crouching_InputCheck` | 1.90 | once per player |
| `Animate_Frame` `0x027F70` | 1.99 | once per player |
| `INPUT_623+P_Check` | 2.00 | polled, twice |
| `SetPlayerAnimation` | 2.72 | more than once per player |
| `INPUT_236+P_Check` | 2.99 | polled, three times |
| `check_frameskip` | 3.00 | exactly three |
| `?_LoadSpriteData` | 8.08 | per drawn object, not per player |
| `ReduceAnimationTimer` | 9.55 | per active entity -- players, projectiles, effects |
| `Get_CPS2_Inputs` | 0.81 | **less than once per frame** `[OPEN]` |
| `determine_if_frameskip` | 0.81 | tracks `Get_CPS2_Inputs` exactly |
| `Attack_Did_Hit_Opponent_Hurtbox` | **0.07** | 18 firings in 240 frames -- an EVENT |

Never fired at all in 240 frames: `AnimationPrep`, `LoadHurtAnimation`,
`Animate_Frame(0x0248F6)`, `SetPlayerGraphicsBank`. The last is expected --
the graphics bank is written once when a character loads, and the capture
started mid-match.

---

## `Attack_Did_Hit_Opponent_Hurtbox` is a real event `[MEASURED]`

**0.07 firings per frame, 18 in 240.** It fires when a hit actually connects,
not every frame.

That matters because the move handlers are the opposite. Measured separately
at **0.51 firings per handler per tick** over 55,200 ticks, they are polled --
every armed handler runs roughly every other tick regardless of input, so "the
last handler to fire before the animation changed" is poll order and nothing
more. 28 label disagreements recorded that way turned out to be noise.

So this is the first genuine event hook found in the codebase, and it is the
right anchor for anything that needs to know a hit landed.

---

## Ordering `[MEASURED]`, with a caveat

26 distinct orderings across 240 frames; the modal one covers 76. Input
checks run before the animation advance, which runs before sprite load, which
runs before rendering:

```
INPUT_623+P_Check -> INPUT_236+P_Check -> Walking_InputCheck
  -> Crouching_InputCheck -> Animate_Frame -> ReduceAnimationTimer
  -> check_frameskip -> LoadAnimationById -> SetPlayerAnimation
  -> ?_LoadSpriteData -> DrawFrame_Rendering
```

**The first run's ordering was wrong, and looked fine.** It cut frames on the
frameskip service tick and produced a sequence ENDING with `Get_CPS2_Inputs`
and `determine_if_frameskip` -- input read at the end of a frame, which is not
credible. The tick and the game's frame do not start at the same instant, so
the sequence came out rotated: the first routines of frame N+1 recorded as the
last of frame N. The probe now cuts on `DrawFrame_Rendering`.

A plausible order that is off by a rotation is the kind of result worth
distrusting on sight, and the only reason it was caught is that reading input
last is obviously wrong. A less obvious rotation would have been believed.

---

## Open

- `[OPEN]` **Why do `Get_CPS2_Inputs` and `determine_if_frameskip` fire only
  0.81 times per frame?** They track each other exactly (194 firings each in
  240 frames), so they are on the same path. But this capture did NOT pin the
  speed byte, so frameskip is a live candidate: if the frame counter advanced
  on ticks the game did not draw, a per-drawn-frame routine would come out
  below 1.0 for purely arithmetic reasons. Re-run with the speed pinned before
  treating this as a property of the game.
- `[OPEN]` `SetPlayerAnimation` at 2.72/frame is not a clean multiple of the
  two players. Either it is called more than once for one player, or something
  other than a player uses it.
- `[OPEN]` `check_frameskip` at exactly 3.00 while `determine_if_frameskip` is
  at 0.81 -- two routines with frameskip in their names running at very
  different rates.
- `[OPEN]` 26 distinct orderings is a lot for a deterministic loop. Worth
  checking whether the variance is real or an artefact of only recording each
  routine's FIRST firing per frame.
