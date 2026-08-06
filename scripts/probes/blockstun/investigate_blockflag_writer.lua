--[[
  Which instruction writes Player.BLOCKING_OR_HIT_FLAG (player+0x005) back to
  0 when block-stun recovery ends? investigate_blockstun_actionable.lua found
  the VALUE transition (2 -> 0, 20 ticks after the block-stun timer hits 0)
  but not the PC that does it -- needed to (a) understand the per-character
  handler chain from 0x026144's function-pointer indirection without fully
  disassembling it, and (b) give a precise cpu.debugbreak() anchor for an
  interactive toggleable breakpoint tool.

  Same real-block methodology as investigate_blockstun_actionable.lua
  (close distance, P1 blocks, P2 taps one jab) but hooks
  memory.registerwrite on P1_BASE+BLOCKING_OR_HIT_FLAG instead of polling,
  and logs cpu.getregister("pc") for every write in the window -- not just
  the one that lands on 0, all of them, since intermediate writes (e.g. to
  the same value, or to other nonzero values first) would otherwise be
  invisible to a polling-only capture.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/investigate_blockflag_writer.lua \
      --log investigate_blockflag_writer.log \
      --marker BLOCKFLAG_WRITER_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/blockstun/investigate_blockflag_writer.log.

  EXPECT: SUMMARY: 2 passed, 0 failed -- a real block-stun impact was observed,
  and at least one write to BLOCKING_OR_HIT_FLAG was seen. Both are
  non-vacuity checks and both matter: zero writes reads exactly like a clean
  run, and is what an unarmed hook looks like. The line "# write-hook on
  0x...  armed: false" in the log is the tell.

  THE ANSWER IS THE PC COLUMN. `[MEASURED]`, docs/game-loop.md: the
  recovery-complete write is 0x027138, and the field is written as part of a
  4-byte MOVE.L rather than a lone byte -- so the log must also show the two
  EARLIER writes at 0x024AE2 and 0x026D5C that leave the byte still reading 2
  (they touch other fields packed into the same longword). A capture showing
  only one write has lost those, which is the whole reason this probe hooks
  every write instead of polling for the transition.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute
local FLAG_ADDR = MemoryMap.P1_BASE + P.BLOCKING_OR_HIT_FLAG

local run = Dev.begin{
  title = "which PC writes Player.BLOCKING_OR_HIT_FLAG, and to what values",
  log = "investigate_blockflag_writer.log",
  marker = "BLOCKFLAG_WRITER_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local writes = {}
local hook_armed = false

local function arm_hook()
  if hook_armed then return end
  local ok = pcall(memory.registerwrite, FLAG_ADDR, 1, function(addr, size, value)
    local okpc, pc = pcall(cpu.getregister, "pc")
    local okb, byte_after = pcall(memory.readbyte, FLAG_ADDR)
    writes[#writes + 1] = {
      tick = run.frame, raw_value = value, size = size,
      byte_after = okb and byte_after or nil,
      pc = okpc and pc or nil,
    }
  end)
  hook_armed = ok
  log(("# write-hook on 0x%06X armed: %s"):format(FLAG_ADDR, tostring(ok)))
end

local function p1_facing() return memory.readbyte(MemoryMap.P1_BASE + P.FACING) end
local function x_of(base) return memory.readword(base + P.X_POS) end
local function blockstun() return memory.readbyte(PA.P1_BLOCK_STUN_TIMER) end

local phase = "close_distance"
local impact_tick = nil
local p2_punch_ticks_left = 0
local done = false
local TICKS_MAX = 900

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

arm_hook()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log(("# TIMEOUT -- final phase: %s"):format(phase))
    Dev.check(run, false, "scenario completed before timeout")
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then
      phase = "blocking"
      p2_punch_ticks_left = 4
      log(("# tick %d: distance closed (dx=%d) -- P1 blocking, P2 throws jabs"):format(run.frame, dx))
    end
  elseif phase == "blocking" then
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_punch_ticks_left <= 0 and (run.frame % 20) == 0 then
      p2_punch_ticks_left = 4
    end
    if p2_punch_ticks_left > 0 then
      set[keys2.lp] = true
      p2_punch_ticks_left = p2_punch_ticks_left - 1
    end
    if blockstun() ~= 0 then
      impact_tick = run.frame
      phase = "recovering"
      log(("# tick %d: IMPACT (block-stun timer=%d)"):format(run.frame, blockstun()))
    end
  elseif phase == "recovering" then
    -- hold block through the whole recovery window so we don't introduce a
    -- confound by changing P1's held input mid-window
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if (run.frame - impact_tick) >= 70 then
      done = true
      log(("# %d write(s) to 0x%06X observed from impact (tick %d) onward:"):format(#writes, FLAG_ADDR, impact_tick))
      for _, w in ipairs(writes) do
        if w.tick >= impact_tick then
          log(("#   tick %d (rel %d): size=%s raw_value=0x%X  byte_after=%s  written by PC=%s")
                :format(w.tick, w.tick - impact_tick, tostring(w.size), w.raw_value or 0,
                        tostring(w.byte_after),
                        w.pc and ("0x%06X"):format(w.pc) or "?"))
        end
      end
      run.streams:emit("blockflag_writer.result", { impact_tick = impact_tick, writes = writes })
      Dev.check(run, impact_tick ~= nil, "a real block-stun impact was observed")
      Dev.check(run, #writes > 0, "at least one write to BLOCKING_OR_HIT_FLAG was observed")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
