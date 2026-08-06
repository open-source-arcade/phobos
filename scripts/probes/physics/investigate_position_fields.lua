--[[
  INVESTIGATION: which player-struct fields actually move when the character does?

      lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/physics/investigate_position_fields.lua \
        --log investigate_position_fields.log --marker POSITION_FIELDS_DONE --timeout 300

  WHY. investigate_char_tables.lua tried to measure jump height from
  player+0x014, which memory-map.lua calls Y_POS. It read a constant 40
  through an untouched jump -- the control never moved, so the experiment
  measured nothing and its result had to be reported as inconclusive.

  Rather than guess another offset, this asks the game: drive a known motion
  and report every field that changes with it. Guessing is what produced the
  dead instrument in the first place.

  THE METHOD. Three phases with different, known motion:

    still  -- no input. Fields that change here are NOISE: timers, counters,
              animation cursors. Anything that moves while the character is
              standing cannot be a position, and is excluded outright.
    jump   -- up only. A vertical field must move here and not while still.
    walk   -- forward only. A horizontal field must move here and not while
              still, and should NOT move much during the jump.

  Reporting the still-phase movers is the point. A field that changes during
  a jump proves little on its own, because dozens of things change every
  tick; a field that changes during a jump AND is quiet while standing is a
  candidate. That distinction is what the previous probe lacked.

  Scans words at every even offset in the first 0x100 of the struct, which
  covers the documented fields. Reports RANGE, not just "changed" -- a field
  that wobbles by 1 is a counter, one that swings by 60 is a position.

  EXPECT: SUMMARY: 1 passed, 0 failed -- and that is the WHOLE summary. This
  probe has exactly ONE Dev.check:

    "something in the struct tracks a jump (inputs reached the game)"
      -- #vertical > 0 or span(0x014, "jump") > 0

  IT IS THE NON-VACUITY CHECK AND NOTHING ELSE IS CHECKED. It exists because
  the thing this probe replaced was a probe whose inputs never reached the
  game, and whose empty result read as a finding. Everything this probe is
  actually FOR -- which offsets moved, and by how much -- is logged and never
  asserted. So "1 passed, 0 failed" is not the result. Read the log body.

  Judge the log against docs/per-character-tables.md, section "Player-struct
  fields that track motion", which was produced by this probe on Demitri and
  is marked `[MEASURED]`:

    # scanned 128 word fields in +0x000..+0x100
    # 3 moved while STANDING STILL -- excluded as timers/counters
    #   +0x010  still 0  jump 0      walk 117   X_POS, horizontal only
    #   +0x014  still 0  jump 76     walk 0     Y_POS, HEIGHT ABOVE GROUND
    #   +0x006  still 0  jump 4      walk 1540  ACTION_SUB_STATE
    #   +0x016 and +0x046  jump 57344           exactly 0xE000 -- flags or a
    #                                           straddled read, not a position
    #   +0x094 and +0x096  jump 511 / 254       hitbox ids, which advance
    #                                           with the animation
    #   +0x044  still 0  jump 15     walk 0     unidentified, still [OPEN]

  The two reference lines the probe prints last are the ones to check first,
  because they are the claim memory-map.lua makes about X_POS and Y_POS:

    #   +0x010  still 0  jump 0   walk 117
    #   +0x014  still 0  jump 76  walk 0

  THE STILL PHASE IS THE CONTROL, and its count is the number that makes
  everything else mean anything. A field changing during a jump proves
  nothing on its own -- dozens of things change every tick. "# N moved while
  STANDING STILL" is the discriminator, and N = 3 on Demitri. N = 0 would
  mean the still phase captured nothing, which is its own kind of dead
  instrument; N in the dozens would mean the character was not actually
  still, and every candidate list below it was filtered against noise that
  is really motion.

  UP IS LARGER at +0x014: it is height above ground, not a screen
  coordinate. Reading it as screen Y and taking the MINIMUM as a jump's peak
  returns the ground value every time, which is exactly how this field was
  once written up as a dead instrument -- see docs/per-character-tables.md,
  "RESOLVED, and the fault was mine".

  FAIL LOOKS LIKE: "candidates that move on JUMP more than on WALK
  (vertical?):" followed by "(none)" together with "+0x014 ... jump 0" --
  the character never left the ground, the single check fails, and nothing
  else in the log is worth reading. Also wrong: "+0x010 ... walk 0" (no walk
  happened, so the horizontal half of the run is empty); a nonzero "still"
  figure on +0x010 or +0x014 (the character drifted during the control
  phase, which invalidates the exclusion list rather than just one row); and
  the quiet one, a jump range near 76 alongside "0 moved while STANDING
  STILL" across all 128 fields, which means record() never ran during the
  still phase and the exclusion did no work at all.

  DEMITRI ONLY. The savestate is vsavj_p1_demitri.fs and there is no env var
  to change it, so every number above belongs to one character. That matters
  more than it looks here: Q-Bee HOVERS when up is held and no other
  character does (CLAUDE.md), so "jump" is not even the same motion for her.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'

local P1 = MemoryMap.P1_BASE
local SCAN_LO, SCAN_HI = 0x000, 0x100

local run = Dev.begin{
  title = "find the player-struct fields that track motion",
  log = "investigate_position_fields.log",
  marker = "POSITION_FIELDS_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end
local function s16(v) return v >= 0x8000 and v - 0x10000 or v end

local PHASES = {
  { name = "still", ticks = 60, keys = {} },
  { name = "jump",  ticks = 90, keys = { "P1 Up" } },
  { name = "walk",  ticks = 90, keys = { "P1 Right" } },
}

-- offset -> phase -> {min, max}
local seen = {}
local function record(phase)
  for off = SCAN_LO, SCAN_HI - 2, 2 do
    local ok, v = pcall(memory.readword, P1 + off)
    if ok then
      v = s16(v)
      seen[off] = seen[off] or {}
      local s = seen[off]
      s[phase] = s[phase] or { min = v, max = v }
      if v < s[phase].min then s[phase].min = v end
      if v > s[phase].max then s[phase].max = v end
    end
  end
end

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

  -- Skip the first few ticks of each phase: the motion has not started yet,
  -- and a field caught mid-transition looks like it moved when it did not.
  if pframe > 6 then record(ph.name) end

  run.frame = run.frame + 1
  pframe = pframe + 1
  if pframe >= ph.ticks then pi, pframe = pi + 1, 0 end

  if not PHASES[pi] then
    done = true
    local function span(off, phase)
      local s = seen[off] and seen[off][phase]
      return s and (s.max - s.min) or 0
    end

    local vertical, horizontal, noisy = {}, {}, 0
    for off = SCAN_LO, SCAN_HI - 2, 2 do
      local st, jp, wk = span(off, "still"), span(off, "jump"), span(off, "walk")
      if st > 0 then
        noisy = noisy + 1
      elseif jp > 0 or wk > 0 then
        -- Quiet while standing, moves under input: a candidate.
        local row = { off = off, jump = jp, walk = wk }
        if jp > wk then vertical[#vertical + 1] = row
        else horizontal[#horizontal + 1] = row end
      end
    end

    log(("# scanned %d word fields in +0x%03X..+0x%03X")
          :format((SCAN_HI - SCAN_LO) / 2, SCAN_LO, SCAN_HI))
    log(("# %d moved while STANDING STILL -- excluded as timers/counters")
          :format(noisy))

    table.sort(vertical, function(a, b) return a.jump > b.jump end)
    table.sort(horizontal, function(a, b) return a.walk > b.walk end)

    log("# candidates that move on JUMP more than on WALK (vertical?):")
    for i = 1, math.min(#vertical, 8) do
      local r = vertical[i]
      log(("#   +0x%03X  jump range %d  walk range %d"):format(r.off, r.jump, r.walk))
    end
    if #vertical == 0 then log("#   (none)") end

    log("# candidates that move on WALK more than on JUMP (horizontal?):")
    for i = 1, math.min(#horizontal, 8) do
      local r = horizontal[i]
      log(("#   +0x%03X  jump range %d  walk range %d"):format(r.off, r.walk and r.jump or 0, r.walk))
    end
    if #horizontal == 0 then log("#   (none)") end

    log(("# for reference, memory-map's X_POS is +0x010 and Y_POS is +0x014:"))
    log(("#   +0x010  still %d  jump %d  walk %d")
          :format(span(0x010, "still"), span(0x010, "jump"), span(0x010, "walk")))
    log(("#   +0x014  still %d  jump %d  walk %d")
          :format(span(0x014, "still"), span(0x014, "jump"), span(0x014, "walk")))

    run.streams:emit("position_fields.result", {
      vertical = vertical, horizontal = horizontal, noisy = noisy,
    })

    -- The run FAILS if nothing moved on a jump. That is not a finding about
    -- the struct, it is the inputs not reaching the game -- the same silent
    -- failure that made the last probe look like a result.
    Dev.check(run, #vertical > 0 or span(0x014, "jump") > 0,
              "something in the struct tracks a jump (inputs reached the game)")
    Dev.finish(run)
  end
end)
