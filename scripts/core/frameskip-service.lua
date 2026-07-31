local MemoryMap = require 'scripts.state.memory-map'
local Reactive = require 'scripts.core.reactive'

local global_settings_register_a5    = "m68000.a5"
local register_d1                    = "m68000.d1"
local global_settings_base_addr      = MemoryMap.SYSTEM_BASE
local logical_frame_counter_offset   = MemoryMap.Match.LOGICAL_FRAME_COUNTER
local animation_frame_counter_offset = MemoryMap.Match.ANIMATION_FRAME_COUNTER
local frameskip_flag_offset          = MemoryMap.Match.FRAMESKIP_FLAG
local last_frame_skipped_offset      = MemoryMap.Match.LAST_FRAME_SKIPPED
local frameskip_tick_return_addr     = MemoryMap.ExecHooks.FRAMESKIP_TICK_RETURN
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
-- those numbers silently -- which is what happened to a lot of published
-- numbers before 2026-07-30.
--
-- THE DEDUPE IS THE FIX, and it is a workaround for something outside this
-- repo. With run-ahead on (`nVidRunahead 1`, the shipped default), fbneo-rr
-- steps every displayed frame twice -- a confirmed frame, then a speculative
-- one that RunaheadLoadState() throws away (run.cpp:390-403). Exec hooks fire
-- on both, at ANY address, so hook firings are simply not execution counts.
-- Measured in scripts/investigate_exec_hook_rate.lua: 2.000x with run-ahead
-- on, 1.000x with it off, identical across addresses and across both
-- memory.registerexec and cpu.setbreak.
--
-- What this dedupe guarantees: exactly one emission per distinct value of
-- LOGICAL_FRAME_COUNTER, so durations counted in emissions are right.
--
-- What it does NOT guarantee [OPEN]: WHICH of the two steps you get. The
-- speculative frame runs first and reaches counter N+1; the rollback returns
-- to N; the next confirmed frame reaches N+1 again and is suppressed as a
-- duplicate. So a sample may come from the discarded speculative step rather
-- than the confirmed one. Both are real emulation of the same inputs, so
-- values agree in the ordinary case -- but anything sensitive to rollback
-- (RNG, or state written after the snapshot) could differ. The clean fix is
-- for fbneo-rr to expose its SPEC_RESIM flag to Lua so observers can skip
-- speculative steps; run.cpp:396-398 already says that is the intent.
--
-- The dedupe cannot mask the opposite failure -- a DROPPED tick advances the
-- counter by more than 1 and verify_tick_stream_rate.lua asserts against it.
local last_logical_frame = nil
local current_frame_stream = Reactive.Stream.new(100)
local frameskipServiceModule = {
  ["registerStart"] = function()
    last_logical_frame = nil
    memory.registerexec(frameskip_tick_return_addr, function()
      local logical_frame = memory.readbyte(global_settings_base_addr + logical_frame_counter_offset)
      -- Emit only when the clock moved FORWARD. Two distinct artefacts of
      -- run-ahead have to be suppressed, and dropping only exact repeats
      -- catches just the first:
      --   delta 0        the speculative and confirmed steps landed on the
      --                  same frame number -- a duplicate.
      --   delta "-1"     RunaheadLoadState() restored a state from BEFORE the
      --                  increment, so the counter genuinely goes backwards.
      --                  Measured at game speed 3: 31 such reversals in ~400
      --                  emissions, each showing up as a delta of 255.
      -- `last_logical_frame` is deliberately NOT updated on a reversal: the
      -- confirmed run will re-reach the frame we already passed, and that is
      -- the emission we want. Forward deltas above 1 still emit, so a genuine
      -- dropped tick stays visible to verify_tick_stream_rate.lua rather than
      -- being silently absorbed here.
      if last_logical_frame ~= nil then
        local delta = (logical_frame - last_logical_frame) % 256
        if delta == 0 or delta > 127 then return end
      end
      last_logical_frame = logical_frame
      local frameskip_index = memory.getregister(register_d1)
      local global_settings_addr = memory.getregister(global_settings_register_a5)
      local calculated_frameskip_index = bitwise_and(logical_frame, mod_32_bitmask)
      local frameskip_value = memory.readbyte(global_settings_addr + frameskip_flag_offset)
      local last_frame_skipped_value = memory.readbyte(global_settings_addr + last_frame_skipped_offset)
      local animation_frame_counter = memory.readbyte(global_settings_base_addr + animation_frame_counter_offset)
      current_frame_stream({
        logical_frame = logical_frame,     -- LOGICAL_FRAME_COUNTER, the ground-truth clock
        frameskip_index = frameskip_index, -- seemingly 0 on skipped frames...
        calculated_frameskip_index = calculated_frameskip_index, -- ...so we calculate it too
        next_frame_will_be_skipped = frameskip_value == 0xFF,
        last_frame_was_skipped = last_frame_skipped_value == 0xFF,
        animation_frame_counter = animation_frame_counter
      })
    end)
  end,
  -- Emits an object containing data about the current logical frame.
  -- Exactly once per logical frame -- see the contract note above; if you are
  -- measuring a DURATION in emissions, verify the rate first.
  --
  -- `logical_frame` is LOGICAL_FRAME_COUNTER (`0xFF8081`) itself, incremented
  -- once per MainGameLoop iteration at `0x008E10`. It is a byte and wraps at
  -- 256; take differences mod 256. This is the clock to denominate durations
  -- in, rather than counting emissions and trusting the count
  --
  -- `frameskip_index` is the value at `A5+0x81` at the time of frameskip
  -- function return; this is `0` on skipped frames
  -- 
  -- `calculated_frameskip_index` is a reconstruction of what the frameskip
  -- index should be, for use on skipped frames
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