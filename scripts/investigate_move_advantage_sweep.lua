--[[
  Phase 2 of docs/move-record-notes.md: real, LIVE-measured on-hit advantage
  for P1's normals, ported from scripts/trainers/framedata.lua's algorithm
  (attacking/hurt/thrown/hitfreeze flag-transition counting) rather than
  trusting vsav-knowledge's wiki numbers for this -- per the user, wiki
  "advantage" figures are the least trustworthy column there (community-
  measured, easy to get subtly wrong), whereas the wiki's damage/white_damage
  numbers checked out exactly against the ROM in Phase 1.

  framedata.lua itself can't be loaded from this lightweight harness (it's
  wired into the full trainer via PlayerRoles/globals.modules -- see
  CLAUDE.md's "loading the training stack" trap), so this reimplements its
  counting logic directly against P1_BASE/P2_BASE, the same way
  investigate_blockstun_recovery_sweep.lua already drives two players.

  P1 is the ATTACKER here (not the dummy) -- opposite of the blockstun sweep,
  where P2 attacked P1. P2 stands neutral (no blocking, no attacking) so
  every hit actually connects; this measures ON-HIT advantage, not on-block
  (the on-block gap is already measured, see investigate_blockstun_recovery_sweep.lua).

  Also captures table_ptr (P1_BASE+0x8C) and box_id (current anim's +0x0A
  byte) the instant IS_ATTACKING turns on, same technique as
  investigate_mp_move_record.lua -- so this script doubles as the box-id
  capture for Phase 4 (LK/MK/HK) once STRENGTHS below is extended.
]]

local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local joypadKeys = require 'scripts.utilities.joypad-keys'

local P = MemoryMap.Player
local SAVESTATE = os.getenv("MOVE_ADV_SAVESTATE")
                  or "../dev-scripts/savestates/vsavj_p1_demitri.fs"
local STRENGTHS_ENV = os.getenv("MOVE_ADV_STRENGTHS")
local STRENGTHS = {}
if STRENGTHS_ENV then
  for s in STRENGTHS_ENV:gmatch("[^,]+") do STRENGTHS[#STRENGTHS + 1] = s end
else
  STRENGTHS = {"lp", "mp", "hp"}
end

local run = Dev.begin{
  title = "live-measure on-hit advantage for P1's normals (framedata.lua's algorithm, standalone)",
  log = "investigate_move_advantage_sweep.log",
  marker = "MOVE_ADV_SWEEP_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

-- Does field_0x1C get added to the defender's renda counter ONCE per hit, or
-- once per tick the whole time the 0x15E gate holds? game-loop.md's own
-- pseudocode for maybe_register_hit_or_block() shows the accumulation
-- (0x0182B4) and the blocking_or_hit_flag=2 write happening together, gated
-- on 0x15E being nonzero -- which sounds like "every qualifying tick", not
-- "once at the moment of impact". investigate_renda_a3.lua already proved
-- this site can fire multiple times, but only under deliberate rapid
-- mashing; it was never checked for a single, isolated hit like this
-- script's. If it fires more than once here, field_0x1C is a per-tick rate,
-- not the one-shot "recovery gap constant" the earlier session assumed --
-- which would explain why it only loosely matched the measured gap.
local a3_hits, a3_last_field_0x1c = 0, nil
local a3_handle = cpu.setbreak(0x0182B4, "exec", function()
  local oka1, a1 = pcall(cpu.getregister, "a1")
  if not (oka1 and a1 == P2) then return end -- only P2-as-defender events (our on-hit setup)
  a3_hits = a3_hits + 1
  local oka3, a3 = pcall(cpu.getregister, "a3")
  if oka3 and a3 then
    local okb, b = pcall(memory.readbyte, a3 + 0x1C)
    if okb then a3_last_field_0x1c = b end
  end
end)
log(("# armed 0x0182B4 exec-hook (renda/hit-registration accumulation site): %s")
      :format(tostring(a3_handle ~= nil)))

local function x_of(base) return memory.readword(base + P.X_POS) end
local function attacking(base) return memory.readbyte(base + P.IS_ATTACKING) ~= 0 end
local function hurt(base) return memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG) == 0x02 end
local function thrown(base) return memory.readbyte(base + P.BLOCKING_OR_HIT_FLAG) == 0x06 end
local function hitfreeze(base) return memory.readbyte(base + P.HITFREEZE_TIMER) ~= 0 end
local function table_ptr(base) return memory.readdword(base + 0x8C) end
local function anim_ptr(base) return memory.readdword(base + 0x1C) end
local function box_id(base)
  local ok, a = pcall(anim_ptr, base)
  if not ok or not a or a == 0 then return nil end
  local okb, b = pcall(memory.readbyte, a + 0x0A)
  return okb and b or nil
end

-- DELAY -- the same fudge constants framedata.lua uses (games.[vsav].delay),
-- so results are directly comparable to what the live trainer would show.
local DELAY = { startup = -1, atk_recover = 1, hit_recover = 1 }

local results = {}
local strength_i = 1
local phase = "reload"
local reload_wait = 0
local rel_start_tick = nil
local done = false
local TICKS_PER_STRENGTH_MAX = 600

-- Per-rep counting state, framedata.lua's `count` table ported 1:1 minus
-- superfreeze/projectile handling (not needed for P1's grounded normals).
local count, old = {}, {p1 = {}, p2 = {}}
local captured_box_id, captured_table_ptr
local prev_box_id, prev_table_ptr

local function reset_count()
  count = { active = false, total = 0, hitfreeze = 0 }
end

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local function start_rep()
  local ok = pcall(savestate.load, SAVESTATE)
  if not ok then
    log(("# savestate reload failed for strength '%s'"):format(STRENGTHS[strength_i]))
  end
  reload_wait = 3
  phase = "settling"
  rel_start_tick = run.frame
  reset_count()
  old = { p1 = {}, p2 = {} }
  captured_box_id, captured_table_ptr = nil, nil
  prev_box_id, prev_table_ptr = nil, nil
  a3_hits, a3_last_field_0x1c = 0, nil
  log(("# --- rep %d/%d: strength=%s ---"):format(strength_i, #STRENGTHS, STRENGTHS[strength_i]))
end

local function finish_sweep()
  log("# --- summary (P1 attacker, on-hit) ---")
  log("# strength  startup  atkrecov  hitstun  advantage  box_id  table_ptr  0182B4_fires  field_0x1C")
  for _, r in ipairs(results) do
    if r.timed_out then
      log(("#   %-8s  TIMED OUT"):format(r.strength))
    else
      log(("#   %-8s  %7s  %8s  %7s  %+9s  %6s  0x%06X  %12d  %10s"):format(
            r.strength, tostring(r.startup), tostring(r.atkrecov),
            tostring(r.hitstun), tostring(r.advantage),
            r.box_id and ("0x%02X"):format(r.box_id) or "?", r.table_ptr or 0,
            r.a3_hits or 0, r.a3_field_0x1c and ("0x%02X"):format(r.a3_field_0x1c) or "?"))
    end
  end
  run.streams:emit("move_advantage_sweep.result", { results = results })
  local all_ok = true
  for _, r in ipairs(results) do if r.timed_out then all_ok = false end end
  Dev.check(run, all_ok, "every strength rep completed (no timeouts)")
  Dev.check(run, #results == #STRENGTHS, "all strengths were attempted")
  pcall(cpu.clearbreak, a3_handle)
  Dev.finish(run)
end

start_rep()

frameskip.get_current_frame_frameskip_data():subscribe(function()
  if done then return end
  run.frame = run.frame + 1

  if (run.frame - rel_start_tick) > TICKS_PER_STRENGTH_MAX then
    log(("# strength=%s timed out without completing"):format(STRENGTHS[strength_i]))
    results[#results + 1] = { strength = STRENGTHS[strength_i], timed_out = true }
    strength_i = strength_i + 1
    if strength_i > #STRENGTHS then done = true; finish_sweep() else start_rep() end
    return
  end

  local set = {}
  if phase == "settling" then
    reload_wait = reload_wait - 1
    if reload_wait <= 0 then phase = "close_distance" end

  elseif phase == "close_distance" then
    set[keys1.right] = true
    local dx = x_of(P1) - x_of(P2)
    if dx < 0 then dx = -dx end
    if dx <= 36 then phase = "attack"; count.active = true; count.total = 0 end

  elseif phase == "attack" then
    -- Hold the strength button briefly (not continuously -- a long hold
    -- risks the game consuming a second press once recovery ends within the
    -- window, contaminating the single-hit measurement) then let go and let
    -- the move play out untouched. P2 stands neutral: no input at all, so
    -- nothing blocks and the hit connects.
    if count.total < 4 then set[keys1[STRENGTHS[strength_i]]] = true end

    local p1 = { attacking = attacking(P1), hurt = hurt(P1), hitfreeze = hitfreeze(P1) }
    local p2 = { hurt = hurt(P2), thrown = thrown(P2), hitfreeze = hitfreeze(P2) }

    -- box_id is 0 during startup frames (no active attack box yet -- the
    -- first version of this script captured on the FIRST attacking tick and
    -- got 0x00 for all three known-nonzero moves) and can step through
    -- MULTIPLE nonzero ids across a single move's active frames. Naively
    -- keeping "the latest nonzero seen" over-shot by exactly 1 for all three
    -- moves (0x01/0x03/0x06 vs. the known-good 0x02/0x04/0x07) -- because
    -- p2.hurt is only OBSERVED a tick after the collision that caused it
    -- (game-loop.md: "a hit detected on tick N is reacted to on tick N+1"),
    -- so by the time the transition fires, P1's animation has already
    -- stepped past the frame that actually connected. Fix: capture from
    -- `prev_box_id` (the tick BEFORE this one) at the moment of the
    -- transition, not whatever's current.
    local cur_bid, cur_tp
    if p1.attacking then
      cur_bid = box_id(P1)
      if cur_bid and cur_bid ~= 0 then cur_tp = table_ptr(P1) end
    end
    if os.getenv("MOVE_ADV_TRACE") then
      log(("#   trace t=%d attacking=%s bid=%s p2.hurt=%s"):format(
            count.total, tostring(p1.attacking),
            cur_bid and ("0x%02X"):format(cur_bid) or "0/nil", tostring(p2.hurt)))
    end

    if count.active and not count.startup then
      if p2.hurt and not old.p2.hurt then
        count.startup = count.total + DELAY.startup
        captured_box_id = (prev_box_id and prev_box_id ~= 0) and prev_box_id or cur_bid
        captured_table_ptr = (prev_box_id and prev_box_id ~= 0) and prev_table_ptr or cur_tp
      elseif p2.thrown and not old.p2.thrown then
        count.startup = count.total
        captured_box_id = (prev_box_id and prev_box_id ~= 0) and prev_box_id or cur_bid
        captured_table_ptr = (prev_box_id and prev_box_id ~= 0) and prev_table_ptr or cur_tp
      elseif old.p1.attacking and not p1.attacking then
        -- attack finished without ever hitting -- whiffed, abort this rep
        log(("# strength=%s WHIFFED (no hit registered) -- aborting rep"):format(STRENGTHS[strength_i]))
        results[#results + 1] = { strength = STRENGTHS[strength_i], timed_out = true,
                                   box_id = captured_box_id, table_ptr = captured_table_ptr }
        strength_i = strength_i + 1
        if strength_i > #STRENGTHS then done = true else start_rep() end
      end
    end

    if count.startup and not count.atkrecov then
      if old.p1.hurt and not p1.hurt then
        count.atkrecov = count.total - count.hitfreeze - count.startup + DELAY.atk_recover
      elseif old.p1.attacking and not (p1.attacking or p1.hurt) then
        count.atkrecov = count.total - count.hitfreeze - count.startup + DELAY.atk_recover
      end
    end

    if count.startup and
       (old.p2.hurt or old.p2.thrown) and not (p2.hurt or p2.thrown) then
      count.hitstun = count.total - count.hitfreeze - count.startup + DELAY.hit_recover
    end

    if count.active and count.atkrecov and count.hitstun then
      count.advantage = count.hitstun - count.atkrecov
      log(("# strength=%s startup=%d atkrecov=%d hitstun=%d advantage=%+d box_id=%s table_ptr=0x%06X")
            :format(STRENGTHS[strength_i], count.startup, count.atkrecov, count.hitstun,
                    count.advantage, captured_box_id and ("0x%02X"):format(captured_box_id) or "?",
                    captured_table_ptr or 0))
      log(("#   0x0182B4 fired %d time(s) for this hit; last field_0x1C read = %s")
            :format(a3_hits, a3_last_field_0x1c and ("0x%02X"):format(a3_last_field_0x1c) or "?"))
      results[#results + 1] = {
        strength = STRENGTHS[strength_i], startup = count.startup,
        atkrecov = count.atkrecov, hitstun = count.hitstun, advantage = count.advantage,
        box_id = captured_box_id, table_ptr = captured_table_ptr, timed_out = false,
        a3_hits = a3_hits, a3_field_0x1c = a3_last_field_0x1c,
      }
      strength_i = strength_i + 1
      if strength_i > #STRENGTHS then done = true else start_rep() end
    end

    if p1.hitfreeze or p2.hitfreeze then count.hitfreeze = count.hitfreeze + 1 end
    count.total = count.total + 1
    old.p1, old.p2 = p1, p2
    if cur_bid and cur_bid ~= 0 then prev_box_id, prev_table_ptr = cur_bid, cur_tp end
  end

  pcall(joypad.set, set)

  if done and not run.marker_emitted then
    run.marker_emitted = true
    finish_sweep()
  end
end)
