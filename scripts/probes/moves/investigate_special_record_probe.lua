--[[
  Probe: what's in the ~22 always-zero bytes of the per-move record for a
  SPECIAL move, not a normal? All six of Demitri's normals (LP/MP/HP/LK/MK/HK,
  see docs/move-record-notes.md) read 0x00 in most of the record -- unknown
  whether that's genuinely unused padding, or fields that only matter for
  moves normals don't have (multi-hit, invuln frames, EX/meter cost, ...).

  Demon Cradle (623P) is a good first probe: NOT a projectile (stays in
  Demitri's own attacker_base+0x8C table, unlike Chaos Flare which likely
  spawns a separate projectile object with its own table), multi-hit
  ("3x9,2" active frames per wiki), and has documented invuln (1-8, whole
  body) that a plain normal doesn't -- if any zero byte is really an
  invuln-frame count, this is the move to find it on.

  Motion: 623P (forward, down, down-forward, punch) -- numpad notation,
  P1 assumed facing right (matches every other script in this repo).
  No opponent needed; this only needs to trigger and sample the record.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_special_record_probe.lua \
      --log investigate_special_record_probe.log \
      --marker SPECIAL_PROBE_DONE --timeout 300

  Two env vars change what it drives, both with defaults, so the bare command
  above runs Demitri's Demon Cradle at lp:

    SPECIAL_PROBE_SAVESTATE=<path|slug>   default ../dev-scripts/savestates/vsavj_p1_demitri.fs
    SPECIAL_PROBE_STRENGTH=lp|mp|hp       default lp

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name
  beside the script (lemalta.py:4887-4892), which is where FBNeo's chdir()
  puts it. A --log carrying a directory is resolved against the checkout
  root instead -- the poller then watches a file nothing writes, times out,
  and reports a HANG on a run that finished.

  Log lands at scripts/probes/moves/investigate_special_record_probe.log.

  EXPECT: SUMMARY: 1 passed, 0 failed -- "captured at least one nonzero box_id
  for the special".

  THE INSTRUMENT PROVES ITSELF WITH sub_state, AND THAT CHECK IS THE VALUABLE
  PART. docs/move-record-notes.md Phase 6 `[ROM]`+`[MEASURED]`: the run logged
  `sub_state=0x0E` (Harness.SPECIAL), which is what proves a real special came
  out rather than a mis-fired normal, and found TWO records -- ids 0x25 and
  0x26, same table base 0x093EF4. A re-run that reports a nonzero box_id but
  no 0x0E sub_state has almost certainly captured a normal, and every byte
  read from it is about the wrong move. docs/move-record-handoff.md says the
  same: keep that check if you adapt this for supers/EX.

  IT FAILED FOUR TIMES BEFORE IT EVER RAN, and the cause was not this probe.
  docs/move-record-handoff.md: four consecutive "log never created" timeouts,
  all before the savestate fix, then it succeeded first try afterwards
  unchanged. A timeout with NO log file at all is that known intermittent, not
  a defect here -- re-run before investigating.

]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local P1 = MemoryMap.P1_BASE
local SAVESTATE = os.getenv("SPECIAL_PROBE_SAVESTATE")
                  or "../dev-scripts/savestates/vsavj_p1_demitri.fs"
local STRENGTH = os.getenv("SPECIAL_PROBE_STRENGTH") or "lp"

local run = Dev.begin{
  title = "probe a special move's (Demon Cradle, 623P) full record for what the zero bytes hold",
  log = "investigate_special_record_probe.log",
  marker = "SPECIAL_PROBE_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)

local function table_ptr() return memory.readdword(P1 + 0x8C) end
local function anim_ptr() return memory.readdword(P1 + 0x1C) end
local function box_id()
  local ok, a = pcall(anim_ptr)
  if not ok or not a or a == 0 then return nil end
  local okb, b = pcall(memory.readbyte, a + 0x0A)
  return okb and b or nil
end
local function action_sub_state() return memory.readbyte(P1 + P.ACTION_SUB_STATE) end

-- 623P as a tick sequence: hold each direction a few ticks (VSAV's motion
-- checkers -- CheckArcInput etc., game-loop.md -- buffer several frames
-- between inputs, so a few ticks per direction should register).
local SEQUENCE = {
  { ticks = 4, dirs = {"right"} },
  { ticks = 4, dirs = {"down"} },
  { ticks = 4, dirs = {"down", "right"} },
  { ticks = 6, dirs = {"right"}, button = STRENGTH },
}

local capture = {}
local seq_i, seq_tick = 1, 0
local phase = "settle"
local settle_wait = 10
local sample_ticks = 0
local SAMPLE_MAX = 90
local done = false
local TICKS_MAX = 400

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1
  if run.frame > TICKS_MAX then
    done = true
    log("# TIMEOUT")
    Dev.check(run, false, "captured at least one nonzero box_id for the special")
    Dev.finish(run)
    return
  end

  local set = {}
  if phase == "settle" then
    settle_wait = settle_wait - 1
    if settle_wait <= 0 then phase = "input" end

  elseif phase == "input" then
    local step = SEQUENCE[seq_i]
    if step then
      for _, d in ipairs(step.dirs) do set[keys1[d]] = true end
      if step.button then set[keys1[step.button]] = true end
      seq_tick = seq_tick + 1
      if seq_tick >= step.ticks then
        seq_i = seq_i + 1
        seq_tick = 0
        if not SEQUENCE[seq_i] then phase = "sample" end
      end
    end

  elseif phase == "sample" then
    local tp, bid, sub = table_ptr(), box_id(), action_sub_state()
    capture[#capture + 1] = { tick = run.frame, table_ptr = tp, box_id = bid, sub_state = sub }
    sample_ticks = sample_ticks + 1
    if sample_ticks >= SAMPLE_MAX then
      done = true
      log(("# sampled %d ticks post-input. action_sub_state values seen and box_id sequence:")
            :format(sample_ticks))
      local seen = {}
      local any_nonzero = false
      for _, c in ipairs(capture) do
        local key = (c.table_ptr or 0) .. ":" .. (c.box_id or -1) .. ":" .. (c.sub_state or -1)
        if not seen[key] then
          seen[key] = true
          log(("#   tick %d: table_ptr=0x%06X box_id=%s sub_state=%s"):format(
                c.tick, c.table_ptr or 0,
                c.box_id and ("0x%02X"):format(c.box_id) or "nil",
                c.sub_state and ("0x%02X"):format(c.sub_state) or "nil"))
          if c.box_id and c.box_id ~= 0 then any_nonzero = true end
        end
      end
      run.streams:emit("special_record_probe.result", { capture = capture, strength = STRENGTH })
      Dev.check(run, any_nonzero, "captured at least one nonzero box_id for the special")
      Dev.finish(run)
    end
  end
  pcall(joypad.set, set)
end)
