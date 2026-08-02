--[[
  INVESTIGATION: which player-struct fields actually move when the character does?

      lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/physics/investigate_position_fields.lua \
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
