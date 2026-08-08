local MemoryMap = require 'scripts.state.memory-map'
local Reactive = require 'scripts.core.reactive'

local global_settings_register_a5    = "m68000.a5"
local global_settings_base_addr      = MemoryMap.SYSTEM_BASE
local logical_frame_counter_offset   = MemoryMap.Match.LOGICAL_FRAME_COUNTER
local animation_frame_counter_offset = MemoryMap.Match.ANIMATION_FRAME_COUNTER
local frameskip_flag_offset          = MemoryMap.Match.FRAMESKIP_FLAG
local last_frame_skipped_offset      = MemoryMap.Match.LAST_FRAME_SKIPPED
local tick_sample_addr               = MemoryMap.ExecHooks.MAIN_LOOP_POST_DISPATCH
local mod_32_bitmask                 = 0x1F

local function reverse_table_and_pad(tbl)
  for i = 1, math.floor(#tbl / 2) do
    local tmp = tbl[i]
    tbl[i] = tbl[#tbl - i + 1]
    tbl[#tbl - i + 1] = tmp
  end
  while #tbl < 32 do
    table.insert(tbl, 1, 0)
  end
end

local function int_to_bits(int)
  local tbl = {}
  while int > 0 do
    local rest = math.fmod(int, 2)
    tbl[#tbl + 1] = rest
    int = (int - rest) / 2
  end
  reverse_table_and_pad(tbl)
  return tbl
end

-- this implementaiton sucks lmao but whatever
local function bitwise_and(int_a, int_b)
  local a_bits = int_to_bits(int_a)
  local b_bits = int_to_bits(int_b)
  local anded_bits = {}
  for i = 1, #a_bits do
    local truth = a_bits[i] == 1 and b_bits[i] == 1
    local result = 0
    if truth then result = 1 end
    table.insert(anded_bits, result)
  end
  return tonumber(table.concat(anded_bits), 2)
end

-- Master-clock stream: the exec hook pushes one frameskip-data table per
-- LOGICAL FRAME. Hot (hook registered in registerStart, not on
-- subscribe) -- the exec only fires during gameplay, after every
-- registerStart has run, so no push is missed. The old
-- get_frameskip_pattern observable was dead code (only the removed example
-- referenced it) and is gone.
--
-- ONE EMISSION PER TICK IS THE WHOLE CONTRACT. Every duration measured
-- through this stream is denominated in emissions, so an extra fire inflates
-- those numbers silently -- and a MISSING fire shortens them, which is the
-- failure this file shipped with until 2026-07-31.
--
-- THE HISTORY MATTERS, because the fix inverted. Run-ahead used to step every
-- displayed frame twice and both steps reached Lua, so hooks fired 2.000x at
-- any address and hook counts were not execution counts. This file worked
-- around that by emitting only on the FIRST firing at each emu.framecount().
--
-- fbneo-rr 74377fd75 fixed it at the source: every Lua hook is now gated on
-- !SpecIsResim(), so speculative steps never reach a script at all. Measured
-- against fbneo-rr 43a942246, with the control that separates "the gate
-- works" from "run-ahead never ran" (scripts/probes/engine/investigate_runahead_engaged.lua):
--
--   emu.resim_steps      +458 over 240 frames   -- run-ahead IS engaged
--   exec hook 0x8E10     240 calls              -- 1.000 per frame
--   emu.is_resim() TRUE  0 times inside the hook -- nothing speculative lands
--
-- So the framecount dedupe became pure harm. It suppresses nothing, and at
-- turbo it DROPS REAL TICKS: one displayed frame legitimately advances the
-- logic clock twice, and keeping only the first firing throws the second
-- away. Measured interleaving at speed 3 (investigate_exec_hook_rate.lua),
-- as (framecount, LOGICAL_FRAME_COUNTER):
--
--   (9142,175) (9142,176)      <- one frame, two ticks; 176 was being lost
--   firings per framecount: 1 1 1 1 1 2 1 1 1 1 1 1 2 1
--
-- That was the ~0.909 emissions/tick and 41 gaps that verify_tick_stream_rate
-- recorded at speed 3 and declined to assert.
--
-- WHAT REPLACED IT: emit whenever LOGICAL_FRAME_COUNTER moves FORWARD. That
-- rule used to be rejected here, and the reason it was rejected is now gone.
-- It kept the speculative firing back when speculation reached Lua -- fine
-- for a probe that observes, fatal for one that ACTS, because a joypad.set
-- made on a rolled-back step is undone (it silently broke
-- investigate_blockstun_recovery_sweep.lua). With the emulator-side gate
-- there is no speculative firing left to keep, so forward-only is now both
-- COMPLETE and ACT-SAFE. No stream split is needed.
--
-- The rule still cannot mask the opposite failure: a dropped tick advances
-- the counter by more than 1, and verify_tick_stream_rate.lua asserts against
-- that at speed 0 AND at turbo.
local last_logical_frame = nil
-- Diagnostics, not control flow. a5 is the global-settings base for the whole
-- game (docs/game-loop.md sec 2), but that is an assumption at a NEW hook
-- site, and a wrong base returns plausible garbage rather than an error. Read
-- from the known constant and COUNT disagreements instead of trusting either.
local a5_mismatches = 0
local current_frame_stream = Reactive.Stream.new(100)
local frameskipServiceModule = {
  ["registerStart"] = function()
    last_logical_frame, a5_mismatches = nil, 0
    memory.registerexec(tick_sample_addr, function()
      local logical_frame = memory.readbyte(global_settings_base_addr + logical_frame_counter_offset)
      -- Forward-only. Also absorbs a backwards step should one ever reach us
      -- again (a rollback moves the counter back; measured as deltas of 255 in
      -- byte arithmetic before the emulator-side gate landed).
      if last_logical_frame ~= nil then
        local delta = (logical_frame - last_logical_frame) % 256
        if delta == 0 or delta > 127 then return end
      end
      last_logical_frame = logical_frame

      local a5 = memory.getregister(global_settings_register_a5)
      if a5 ~= global_settings_base_addr then a5_mismatches = a5_mismatches + 1 end

      -- d1 is NOT read here. At the old hook (0x8E16) it still held the
      -- frameskip index; the game-mode dispatch at 0x8E22 clobbers it, and the
      -- read was already documented as unreliable ("seemingly 0 on skipped
      -- frames"). The computed index is what the ROM itself computes at
      -- 0x008E5E -- `andi.w #$001F` on the tick counter -- so it is the
      -- authority, not a fallback.
      local calculated_frameskip_index = bitwise_and(logical_frame, mod_32_bitmask)
      local frameskip_value = memory.readbyte(global_settings_base_addr + frameskip_flag_offset)
      local last_frame_skipped_value = memory.readbyte(global_settings_base_addr + last_frame_skipped_offset)
      local animation_frame_counter = memory.readbyte(global_settings_base_addr + animation_frame_counter_offset)
      current_frame_stream({
        logical_frame = logical_frame,     -- LOGICAL_FRAME_COUNTER, the ground-truth clock
        calculated_frameskip_index = calculated_frameskip_index,
        next_frame_will_be_skipped = frameskip_value == 0xFF,
        last_frame_was_skipped = last_frame_skipped_value == 0xFF,
        animation_frame_counter = animation_frame_counter
      })
    end)
  end,

  -- How many times a5 disagreed with SYSTEM_BASE at the sample point. Should
  -- be 0; exposed so a probe can assert it rather than assume it.
  ["a5_mismatches"] = function() return a5_mismatches end,

  --[[ DROP THE FORWARD-ONLY GATE'S ANCHOR, because the machine just moved.

    The gate above is `delta == 0 or delta > 127 then return` -- forward-only,
    written to absorb a rollback that moved the counter back. A REWIND SEEK
    moves it back too, by however far was scrubbed, and the gate cannot tell
    the two apart: it reads the landing tick as noise and drops it, and keeps
    dropping until the counter has counted all the way back up to where it
    was. The tick stream is what every service downstream runs on, so the
    stall is not local to this module.

    Nilling the anchor makes the next observed value a NEW BASELINE rather
    than a delta, which is the correct reading after a jump: there is no
    previous tick to be a delta from.

    NOT `last_logical_frame = <the new value>` -- this module does not read
    memory outside the hook and must not start; the hook itself is where the
    counter is authoritative.

    `[OPEN]` The stall is read out of the source above and has NOT been
    measured live. scripts/probes/engine/verify_machine_jump_seam.lua is the
    check, and it is built to fail if a seek does not stall an unpatched gate
    -- because a fix for a stall that does not happen is a fix nobody can
    judge.
  ]]
  ["resetTickAnchor"] = function()
    last_logical_frame = nil
  end,

  -- Emits an object containing data about the current logical frame.
  -- Exactly once per logical frame -- see the contract note above; if you are
  -- measuring a DURATION in emissions, verify the rate first.
  --
  -- Sampled AFTER the game-mode dispatch (`0x008E26`), so the values describe
  -- the tick that just computed. The old hook site (`0x008E16`) ran before the
  -- dispatch and reported the PREVIOUS tick -- every measurement taken through
  -- this stream before 2026-07-31 is shifted one tick later. The shift is
  -- uniform, so durations are unaffected; absolute alignment is.
  --
  -- `logical_frame` is LOGICAL_FRAME_COUNTER (`0xFF8081`) itself, incremented
  -- once per MainGameLoop iteration at `0x008E10`. It is a byte and wraps at
  -- 256; take differences mod 256. This is the clock to denominate durations
  -- in, rather than counting emissions and trusting the count
  --
  -- `calculated_frameskip_index` is the frameskip pattern index for this tick,
  -- computed as `logical_frame & 0x1F` -- the same `andi.w #$001F` the ROM
  -- does at `0x008E5E`. (There was also a `frameskip_index` read out of d1;
  -- it is gone. d1 does not survive the dispatch, and the value was already
  -- documented as unreliable.)
  --
  -- `next_frame_will_be_skipped` `true` if the next animation frame will be
  -- skipped
  -- 
  -- `last_frame_was_skipped` `true` if the last animation frame was skipped
  -- 
  -- `animation_frame_counter` the animation frame counter at `0xFF80B4`
  -- @returns {Reactive.Stream}
  ["get_current_frame_frameskip_data"] = function()
    return current_frame_stream
  end
}
return frameskipServiceModule