--[[
  Per the user: forget renda for now, focus on MP, and get the per-move
  table -- that's the actual goal. Don't need to trigger the rare
  0x0182B4 accumulation path at all: attacker+0x8C is a STATIC pointer to
  the whole per-character move-properties/hitbox table (already documented
  in cps2-hitboxes.lua: "0x8C LONGWORD Attack Box Table Pointer"), indexed
  by the CURRENT ANIMATION's +0x0A byte (box id) << 5 (32-byte records).
  So: make P1 (Demitri) throw MP, read P1_BASE+0x8C (table pointer) and the
  animation's +0x0A byte live, then dump the full 32-byte record straight
  from ROM afterward (dump_data -- below 0x100000 if the table lives there,
  correct view either way). No need to catch the rare renda-only
  accumulation code path at all for this.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_mp_move_record.lua \
      --log investigate_mp_move_record.log \
      --marker MP_MOVE_RECORD_DONE --timeout 300

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/moves/investigate_mp_move_record.log.

  IT HAS A HAND-EDITED KNOB. docs/hit-interactions-handoff.md records it: the
  probe "has a STRENGTH_ROLE local you edit per run" -- there is no env var, so
  the command above always drives whatever strength is currently written into
  the source. Change the local, do not invent a flag.

  ITS SUMMARY LINE CANNOT FAIL -- the final assertion is `Dev.check(run, true,
  "captured")`. The early exit fails honestly ("captured box id while
  attacking") when the attack never comes out.

  EXPECT, judged on the LOG BODY: a "# table_ptr (P1_BASE+0x8C) and box_id
  over 30 ticks of MP:" header followed by one line per DISTINCT
  table_ptr:box_id pair. A single line means the box id never changed across
  the whole attack, which for a normal with startup/active/recovery is a
  finding worth checking against tools/box_tables_from_rom.py --phases rather
  than a pass. box_id = nil on every row means the read is not landing.

  `[OPEN]` -- no committed log sits beside this probe.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local base = MemoryMap.P1_BASE
local STRENGTH_ROLE = "hp"  -- edited per run: lp, mp, hp

local run = Dev.begin{
  title = "read P1's attack-box-table pointer and box id while throwing MP",
  log = "investigate_mp_move_record.log",
  marker = "MP_MOVE_RECORD_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)

local function table_ptr() return memory.readdword(base + 0x8C) end
local function anim_ptr() return memory.readdword(base + 0x1C) end
local function box_id()
  local ok, a = pcall(anim_ptr)
  if not ok or not a or a == 0 then return nil end
  local okb, b = pcall(memory.readbyte, a + 0x0A)
  return okb and b or nil
end

local capture = {}
local phase = "settle"
local settle_wait = 10
local mp_ticks = 0
local done = false
local TICKS_MAX = 300

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT")
    Dev.check(run, false, "captured box id while attacking")
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "settle" then
    settle_wait = settle_wait - 1
    if settle_wait <= 0 then phase = "mp" end
  elseif phase == "mp" then
    set[keys1[STRENGTH_ROLE]] = true
    mp_ticks = mp_ticks + 1
    local tp = table_ptr()
    local bid = box_id()
    capture[#capture+1] = { tick = run.frame, table_ptr = tp, box_id = bid }
    if mp_ticks >= 30 then
      done = true
      log(("# table_ptr (P1_BASE+0x8C) and box_id over %d ticks of MP:"):format(mp_ticks))
      local seen = {}
      for _, c in ipairs(capture) do
        local key = (c.table_ptr or 0) .. ":" .. (c.box_id or -1)
        if not seen[key] then
          seen[key] = true
          log(("#   tick %d: table_ptr=0x%06X box_id=%s"):format(
                c.tick, c.table_ptr or 0, c.box_id and ("0x%02X"):format(c.box_id) or "nil"))
        end
      end
      run.streams:emit("mp_move_record.result", { capture = capture })
      Dev.check(run, true, "captured")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
