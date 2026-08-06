--[[
  INVESTIGATION: what actually runs, in what order, within one frame.

      lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/investigate_frame_order.lua \
        --log investigate_frame_order.log --marker FRAME_ORDER_DONE --timeout 300

  A static call graph says what CAN call what. It cannot say what runs first
  on a given frame, how often, or whether something the labels imply is
  per-frame actually fires once a match. This records the order empirically
  and is meant to be read ALONGSIDE the static walkthrough, not instead of
  it: where the two disagree, that disagreement is the finding.

  METHOD. Hook a set of known addresses with memory.registerexec and cut the
  record at each frame boundary -- which is DrawFrame_Rendering, the only
  routine measured at exactly 1.00 firings per frame.

  The first version cut on the frameskip service tick instead, and produced a
  sequence ending with Get_CPS2_Inputs: input read at the END of a frame,
  which is not credible. The tick and the game's frame do not begin at the
  same instant, so the sequence came out ROTATED -- the first routines of the
  next frame recorded as the last of this one. A plausible-looking order that
  was off by a rotation is exactly the kind of result worth distrusting.
  Then report the MODAL sequence -- the order seen most often -- rather than
  one frame's, because a single frame can be atypical (a hit landing, a round
  starting) and would read as the general case.

  WHAT IT ANSWERS that static reading cannot:
    * where hitbox/collision sits relative to animation advance and rendering
    * whether the 48 motion recognisers are polled from one site every frame
      (measured elsewhere at 0.51 fires per handler per tick, which says
      polled, but not WHERE in the frame)
    * how many times per frame each routine runs -- once, per-player, or in
      a loop

  ADDRESSES. All of these sit below 0x15C000, where the Ghidra image and the
  hardware agree, so no shift correction applies. Anything added above that
  MUST be passed through ghidra_rom's true_addr() first -- twelve characters'
  animation data was being read 28 or 244 bytes short until that was found.

  Output: scripts/probes/engine/investigate_frame_order.log, plus one
  frame_order.result record in investigate_frame_order.ndjson beside it.

  EXPECT: TWO checks -- "hooks fired at all" (the non-vacuity one: if the
  registerexec calls did not take, every rate below is a confident zero
  rather than an absence) and "observed a useful number of frames". Both are
  floors. `SUMMARY: 2 passed, 0 failed` carries almost nothing; the result
  is the rate table and the modal sequence in the log body.

  As of the committed run -- scripts/investigate_frame_order.log, 2026-07-28
  (pre-move location; a fresh run writes beside this file), and the same
  capture is tabulated in docs/frame-order-measured.md: `[MEASURED]`

      # armed 20/20 hooks
      # 240 frames observed
      # 23 distinct orderings across 240 frames
      # most common (83/240 frames):

  and that modal order beginning DrawFrame_Rendering > Get_CPS2_Inputs >
  determine_if_frameskip, 13 entries long, ending ?_LoadSpriteData. Rates
  worth checking by eye, because they are the ones that are exact:

      Get_CPS2_Inputs         1.00/frame     once per DRAWN frame
      DrawFrame_Rendering     1.00/frame     the cut point, by definition
      determine_if_frameskip  1.00/frame     tracks Get_CPS2_Inputs exactly
      ?_LoadSpriteData       10.00/frame     per drawn object, exact integer
      check_frameskip         3.00/frame     a per-object cull, NOT frameskip
      Walking/Crouching       1.90/frame     once per player
      Attack_Did_Hit_...      0.07/frame     18 in 240

  Never fired in 240 frames: AnimationPrep, LoadHurtAnimation,
  Animate_Frame(0x0248F6), SetPlayerGraphicsBank.

  DENOMINATOR. `frames` is DrawFrame_Rendering firings, not stream emissions
  and not logic ticks. The harness pins game_speed to 0, where every logic
  tick is drawn, so frame == tick in this capture only. Unpinned, this is
  the repo's standard 2x-family trap pointed sideways: the first capture ran
  at speed 6 and reported Get_CPS2_Inputs at 0.81/frame, which read as an
  open question about the game and was arithmetic -- 26/32 ticks are drawn
  at speed 6, and 26/32 = 0.8125.

  FAIL LOOKS LIKE:
    * "# armed 3/20" or similar. The SUMMARY still says 2 passed as long as
      ONE hook fired, so read the armed line first; the missing routines
      show as 0.00/frame, indistinguishable from a routine that genuinely
      never runs.
    * Get_CPS2_Inputs or DrawFrame_Rendering at anything other than 1.00.
      The speed was not pinned, so the cut point is not a frame boundary and
      the modal sequence is ROTATED -- a plausible-looking order that is
      wrong by a rotation, which is the specific failure the METHOD note
      above was written for.
    * ?_LoadSpriteData at a ragged 8.08 rather than exactly 10.00. Same
      cause. A ragged number turning exact when the speed is pinned is the
      signature of a measurement artefact, not a property of the game.
]]

local Dev = require 'scripts.dev.harness'

-- Known code addresses, from the Ghidra annotations. Labels only -- what each
-- actually does is what the static pass is establishing; this measures WHEN.
local WATCH = {
  { 0x001528, "Get_CPS2_Inputs" },
  { 0x008E46, "determine_if_frameskip" },
  { 0x008EB2, "DrawFrame_Rendering" },
  { 0x0154CC, "check_frameskip" },
  { 0x015030, "ReduceAnimationTimer" },
  { 0x015084, "LoadAnimationById" },
  { 0x015092, "SetPlayerAnimation" },
  { 0x019172, "Attack_Did_Hit_Opponent_Hurtbox" },
  { 0x02238A, "AnimationPrep" },
  { 0x027122, "Crouching_InputCheck" },
  { 0x02714C, "Walking_InputCheck" },
  { 0x027ECE, "LoadAnimationData" },
  { 0x027EB8, "LoadAttackAnimation" },
  { 0x027EC0, "LoadHurtAnimation" },
  { 0x0248F6, "Animate_Frame(0x0248F6)" },
  { 0x027F70, "Animate_Frame(0x027F70)" },
  { 0x029DCA, "INPUT_236+P_Check" },
  { 0x029DEA, "INPUT_623+P_Check" },
  { 0x01AF9E, "?_LoadSpriteData" },
  { 0x0282B8, "SetPlayerGraphicsBank" },
}

local run = Dev.begin{
  title = "observed order of known routines within a frame",
  log = "investigate_frame_order.log",
  marker = "FRAME_ORDER_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local names, armed = {}, 0
-- Declared BEFORE the hooks: the frame-boundary closure increments it, and a
-- local declared later would leave those closures binding a nil global.
local frames = 0
local this_frame = {}          -- ordered list of names fired since the last tick
local counts = {}              -- name -> total firings
local sequences = {}           -- "a>b>c" -> how many frames had exactly that

for _, w in ipairs(WATCH) do
  local addr, name = w[1], w[2]
  names[addr] = name
  counts[name] = 0
  local ok = pcall(memory.registerexec, addr, function()
    counts[name] = (counts[name] or 0) + 1
    -- The frame boundary. Measured at exactly 1.00 firings per frame, so it
    -- is the one routine that can define where a frame starts.
    if name == "DrawFrame_Rendering" and #this_frame > 0 then
      local sig = table.concat(this_frame, " > ")
      sequences[sig] = (sequences[sig] or 0) + 1
      frames = frames + 1
      this_frame = {}
    end
    -- Only the FIRST firing of each routine per frame goes in the sequence.
    -- Polled routines fire many times and would otherwise drown the order.
    for _, n in ipairs(this_frame) do if n == name then return end end
    this_frame[#this_frame + 1] = name
  end)
  if ok then armed = armed + 1 end
end

log(("# armed %d/%d hooks"):format(armed, #WATCH))

local PHASES = {
  { name = "idle",   ticks = 120, keys = {} },
  { name = "attack", ticks = 120, keys = { "P1 Weak Punch" } },
}

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local pi, pframe, done = 1, 0, false

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  local ph = PHASES[pi]
  if not ph then return end

  local set = {}
  for _, k in ipairs(ph.keys) do set[key(k)] = true end
  pcall(joypad.set, set)

  run.frame = run.frame + 1
  pframe = pframe + 1
  if pframe >= ph.ticks then pi, pframe = pi + 1, 0 end

  if not PHASES[pi] then
    done = true
    log(("# %d frames observed"):format(frames))

    log("# firings per routine (total, and per frame):")
    local rows = {}
    for _, w in ipairs(WATCH) do
      local n = w[2]
      rows[#rows + 1] = { name = n, total = counts[n] or 0 }
    end
    table.sort(rows, function(a, b) return a.total > b.total end)
    for _, r in ipairs(rows) do
      log(("#   %-34s %8d   %6.2f/frame")
            :format(r.name, r.total, frames > 0 and r.total / frames or 0))
    end

    -- The MODAL sequence, not one frame's: a single frame can be atypical.
    local best, best_n, distinct = nil, 0, 0
    for sig, n in pairs(sequences) do
      distinct = distinct + 1
      if n > best_n then best, best_n = sig, n end
    end
    log(("# %d distinct orderings across %d frames"):format(distinct, frames))
    if best then
      log(("# most common (%d/%d frames):"):format(best_n, frames))
      local i = 1
      for part in best:gmatch("[^>]+") do
        log(("#   %2d. %s"):format(i, (part:gsub("^%s+", ""):gsub("%s+$", ""))))
        i = i + 1
      end
    end

    run.streams:emit("frame_order.result", {
      frames = frames, counts = counts, modal = best, modal_n = best_n,
      distinct = distinct,
    })

    -- The one thing worth failing on: if nothing fired, the hooks did not
    -- take and every number above is a confident zero.
    local any = 0
    for _, c in pairs(counts) do any = any + c end
    Dev.check(run, any > 0, "hooks fired at all")
    Dev.check(run, frames > 10, "observed a useful number of frames")
    Dev.finish(run)
  end
end)
