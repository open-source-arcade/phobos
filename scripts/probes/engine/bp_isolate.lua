--[[
  Does a breakpoint on a move handler fire ONLY when the move is performed?

  bp_live_check.lua armed 10 Morrigan _Attempt handlers and every one reported
  ~6121 hits over 2400 frames -- identical counts, from frame 0. Two readings
  fit that, and they are opposites:

    A. The move check runs every frame, so a hit means "checked", not
       "performed". Then the counts being identical is just the dispatch scan.
    B. The handlers are attempt-gated, and the 6121 came from the inputs
       bp_live_check was driving the whole time (it looped a qcf+punch program
       continuously, so "every frame" could actually be "constantly attempting").

  Reading B is entirely plausible, because that script never stopped pressing
  buttons -- there was no idle baseline to compare against. This adds one.

  Method: ONE hook, held for the whole run, across two phases of equal length.

    Phase 1 -- inputs explicitly cleared every frame. Nothing pressed.
    Phase 2 -- drive qcf+punch repeatedly, which is Morrigan's Soul Fist.

  Silence in phase 1 and hits in phase 2 means attempt-gated (B), and a hit is
  real evidence the move was performed. Hits in BOTH phases means the check runs
  every frame (A) and hit-counting alone can never answer the variant question.

  RUN:
    lemalta.py --display :3 test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/bp_isolate.lua \
      --log bp_isolate.log --marker BP_ISOLATE_DONE --timeout 200 --needs-render
]]

local BP = require 'scripts.core.breakpoints'

local PHASE_FRAMES = 900
local TARGET = "MO_SoulFist_Attempt"     -- qcf+P is the input we can reliably drive

local log = io.open("bp_isolate.log", "w")
local function L(s)
  if log then log:write(s .. "\n"); log:flush() end
  print(s)
end

local entry = BP.get(TARGET)
local hits, frame = 0, 0
local idle_hits = nil                    -- snapshot at the phase boundary

L("# does a move-handler breakpoint fire only when the move is performed?")
L(string.format("# hooking %s @ 0x%06X for the whole run", TARGET, entry.address))
L(string.format("# phase 1 (frames 1..%d): NO input", PHASE_FRAMES))
L(string.format("# phase 2 (frames %d..%d): qcf+punch on repeat",
  PHASE_FRAMES + 1, PHASE_FRAMES * 2))

BP.on(TARGET, function() hits = hits + 1 end)

-- Discover button names rather than guessing, so a naming mismatch is visible
-- instead of silently pressing nothing (which would fake a phase-1 result).
local KEYS = {}
do
  local ok, t = pcall(joypad.get, 1)
  if ok and type(t) == "table" then
    local names = {}
    for k in pairs(t) do names[#names + 1] = k end
    table.sort(names)
    for role, suffix in pairs({down = "Down", right = "Right", left = "Left",
                               lp = "Weak Punch"}) do
      for _, n in ipairs(names) do
        if n:sub(-#suffix) == suffix and n:find("p1") then KEYS[role] = n; break end
      end
      if not KEYS[role] then
        for _, n in ipairs(names) do
          if n:sub(-#suffix) == suffix then KEYS[role] = n; break end
        end
      end
    end
    L("# resolved input keys: " .. tostring(KEYS.down) .. " / " ..
      tostring(KEYS.right) .. " / " .. tostring(KEYS.lp))
  else
    L("# WARNING joypad.get unavailable -- phase 2 cannot press anything: " .. tostring(t))
  end
end

-- quarter-circle-forward + weak punch, then a gap so the next rep is a fresh
-- input rather than one long held motion.
local QCF = {
  {4, {"down"}}, {4, {"down", "right"}}, {4, {"right"}}, {4, {"right", "lp"}},
  {30, {}},
}
local step, step_frame = 1, 0
local function drive_qcf()
  local s = QCF[step]
  if not s then step, step_frame = 1, 0; s = QCF[1] end
  local set = {}
  for _, role in ipairs(s[2]) do
    if KEYS[role] then set[KEYS[role]] = true end
  end
  pcall(joypad.set, set)
  step_frame = step_frame + 1
  if step_frame >= s[1] then step, step_frame = step + 1, 0 end
end

emu.registerafter(function()
  frame = frame + 1

  if frame <= PHASE_FRAMES then
    pcall(joypad.set, {})                -- explicitly nothing pressed
  else
    drive_qcf()
  end

  if frame == PHASE_FRAMES then
    idle_hits = hits
    L(string.format("# phase 1 done: %d hits with NO input over %d frames",
      idle_hits, PHASE_FRAMES))
  elseif frame >= PHASE_FRAMES * 2 then
    local active_hits = hits - idle_hits
    L(string.format("# phase 2 done: %d hits while driving qcf+P over %d frames",
      active_hits, PHASE_FRAMES))
    L("# ---- VERDICT ----")
    if idle_hits == 0 and active_hits > 0 then
      L("# ATTEMPT-GATED. Silent while idle, fires when the move is performed --")
      L("# so a hit is real evidence, and bp_live_check's 6121 came from the")
      L("# qcf program it drove nonstop, not from per-frame polling.")
    elseif idle_hits > 0 and active_hits > 0 then
      L("# NOT attempt-gated: it fires with no input at all, so the move check")
      L("# runs every frame and a hit means 'checked', not 'performed'.")
      L(string.format("# idle rate %.2f/frame vs active %.2f/frame",
        idle_hits / PHASE_FRAMES, active_hits / PHASE_FRAMES))
    elseif idle_hits == 0 and active_hits == 0 then
      L("# NO HITS AT ALL. Either the qcf never landed (wrong character or the")
      L("# game isn't in a playable state), or the hook isn't working here.")
    else
      L("# Fired while idle but not while driving input -- unexpected; treat the")
      L("# input program as suspect before drawing any conclusion.")
    end
    L("BP_ISOLATE_DONE")
    BP.disarm_all()
    emu.registerafter(nil)
  end
end)
