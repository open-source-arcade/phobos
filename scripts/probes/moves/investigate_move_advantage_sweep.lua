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

  Structure is scripts/dev/timeline.lua's: phases are data, so the order of
  operations is reviewable without reading the tick callback, and

      DRY_RUN=1 lua scripts/probes/moves/investigate_move_advantage_sweep.lua

  prints the plan without launching anything.

  Run (the rig must be EMPTY first -- `lemalta status`):

    lemalta test --alongside \
      --lua scripts/probes/moves/investigate_move_advantage_sweep.lua \
      --log investigate_move_advantage_sweep.log \
      --marker MOVE_ADV_SWEEP_DONE --timeout 400

  This header carried no runnable command at all until 2026-08-06 -- only the
  fragment `MOVE_ADV_SITUATION=mid_range_hit lemalta test --alongside --lua ...`
  below, which cannot be pasted. It was also invisible to
  `tools/probe_headers.py`, because that only knew about `Dev.begin` and this
  probe enters through `Timeline.run`; the checker covers both now.

  Log lands at scripts/probes/moves/investigate_move_advantage_sweep.log.
  `--log` is a BARE FILENAME on purpose: lemalta resolves it beside the script
  (lemalta.py:4887-4892). And note the run note in docs/move-record-notes.md --
  two attempts under `--log investigate_move_advantage_trace.log` both timed out
  with "harness log: never created", specific to that FILENAME and not to the
  script or the env vars. If that happens, change the log name before
  investigating the probe.

  Four env vars, all optional:

    MOVE_ADV_SAVESTATE=<path|slug>  default ../dev-scripts/savestates/vsavj_p1_demitri.fs
    MOVE_ADV_STRENGTHS=lp,mp,hp     comma list; default lp,mp,hp -- one rep each
    MOVE_ADV_SITUATION=<preset>     default point_blank_hit; mid_range_hit is
                                    the other, and running BOTH is the point:
                                    box_id is a function of spacing
                                    (0x01/0x03/0x05 point-blank vs
                                    0x02/0x04/0x07 mid range, Phase 10)
    MOVE_ADV_TRACE=1                per-tick trace

  EXPECT: one rep per entry in MOVE_ADV_STRENGTHS, each reloading the savestate,
  and a per-strength row of startup / atkrecov / hitstun / advantage / box_id.
  A rep whose hit did not connect reports no transition and is the failure to
  watch for -- P2 stands neutral precisely so every hit lands, so a miss means
  the spacing preset did not hold.

  ITS PUBLISHED TABLE IS MEASURED THROUGH A CLOCK NOW KNOWN TO BE DOUBLED, and
  that is the most important thing to know before believing a re-run.
  docs/move-record-notes.md Phase 22 `[MEASURED]` records:

    strength  startup  atkrecov  hitstun  advantage  box_id
      LP         8        18        30       +12      0x01
      MP        12        36        40        +4      0x03
      HP        16        60        48       -12      0x05

  and Phase 23 then found the tick stream firing ~1.937 times per logic tick,
  stating outright that this is "the sampling clock for the advantage sweep".
  So reproducing the table above is NOT a pass -- it is reproducing the error.
  Phase 23 also warns against simply halving. Sample on the TICK clock
  (docs/harness.md 3-4) and treat every figure here as `[OPEN]`.

  THE 0x0182B4 RESULT IS SOUND, because it is a COUNT of hook firings and not a
  duration. `[MEASURED]`, docs/move-record-notes.md: 0x0182B4 fired 0 times for
  all three strengths, while each hit was real and correctly detected. That
  matches the gate -- +0x15E starts at 0 on a first isolated hit, so the
  accumulation branch is skipped. A re-run showing nonzero firings here on
  isolated hits contradicts that and is the finding.
]]

-- No 'scripts.dev.harness' require: the one thing this probe used it for
-- directly was Dev.after_ticks for the settle gate, and that moved into
-- Situation.reach. Timeline still owns Dev.begin/check/finish internally.
local Timeline = require 'scripts.dev.timeline'
local Situation = require 'scripts.dev.situation'
local MemoryMap = require 'scripts.state.memory-map'

local P = MemoryMap.Player
local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE

local SAVESTATE = os.getenv("MOVE_ADV_SAVESTATE")
                  or "../dev-scripts/savestates/vsavj_p1_demitri.fs"
local STRENGTHS_ENV = os.getenv("MOVE_ADV_STRENGTHS")
local STRENGTHS = {}
if STRENGTHS_ENV then
  for s in STRENGTHS_ENV:gmatch("[^,]+") do STRENGTHS[#STRENGTHS + 1] = s end
else
  STRENGTHS = {"lp", "mp", "hp"}
end

-- THE SITUATION THIS MEASUREMENT REQUIRES, STATED RATHER THAN IMPLIED.
--
-- Spacing used to live as the bare constant 36 inside the close_distance gate,
-- which made it an incidental property of the setup rather than a parameter of
-- the experiment. It is not incidental: parking the players at minimum pushbox
-- distance is what makes the EARLIEST active frame connect, and that is why
-- +0x08/+0x09 read +/-1 against the wiki for some moves. Naming it means the
-- next reader sees which spacing a number came from, and means the comparison
-- is one command:
--
--     MOVE_ADV_SITUATION=mid_range_hit lemalta test --alongside \
--       --lua scripts/probes/moves/investigate_move_advantage_sweep.lua \
--       --log investigate_move_advantage_sweep.log \
--       --marker MOVE_ADV_SWEEP_DONE --timeout 400
--
-- That line used to trail off in `--lua ...`, which is not a command: no --log
-- for lemalta to poll and no --marker to terminate on, so pasting it hangs.
--
-- Running the same measurement at two presets is the cheapest available test of
-- both that +/-1 discrepancy and Morrigan's still-open 5HP anomaly.
local SITUATION_NAME = os.getenv("MOVE_ADV_SITUATION") or "point_blank_hit"
local SITUATION = Situation.preset(SITUATION_NAME, {
  -- P1 attacks, P2 stands neutral so every hit actually connects. Character is
  -- left to Dev.begin, which derives it from the savestate filename.
  p1 = { grounded = true, idle = true },
  p2 = { neutral = true },
})

-- Re-checked every tick of the measurement. Character and match phase only --
-- the attack necessarily makes p1 attacking and p2 hurt, and pushback moves
-- spacing, so holding those would fail by construction (see situation.lua).
local situation_hold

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

-- x_of/dx used to live here for the close_distance gate. Both are Situation's
-- now (Situation.spacing), which is the point of the migration: spacing is a
-- declared parameter of the experiment, not a helper local to one probe.

-- DELAY -- the same fudge constants framedata.lua uses (games.[vsav].delay),
-- so results are directly comparable to what the live trainer would show.
local DELAY = { startup = -1, atk_recover = 1, hit_recover = 1 }

-- Per-rep state that is not a measurement: the hitfreeze tick count that the
-- recovery arithmetic subtracts out, the "last tick box_id was nonzero" latch,
-- and the unconfirmed end-of-hitstun tick. The box-id latch is NOT simply the
-- previous tick -- see the capture comment in the attack phase; the hitstun
-- candidate is explained where it is used.
local freeze_ticks, prev_bid, prev_tp, hitstun_at

-- 0x0182B4 is the renda/hit-registration accumulation site. Does field_0x1C get
-- added to the defender's renda counter ONCE per hit, or once per tick the
-- whole time the 0x15E gate holds? game-loop.md's pseudocode for
-- maybe_register_hit_or_block() shows the accumulation and the
-- blocking_or_hit_flag=2 write happening together, gated on 0x15E being
-- nonzero -- which sounds like "every qualifying tick", not "once at impact".
-- investigate_renda_a3.lua proved this site CAN fire multiple times, but only
-- under deliberate rapid mashing; it was never checked for a single isolated
-- hit like this script's. More than one fire here means field_0x1C is a
-- per-tick rate, not the one-shot "recovery gap constant" an earlier session
-- assumed -- which would explain why it only loosely matched the measured gap.
local a3_handle, a3_hits, a3_field_0x1c

Timeline.run{
  name = "move_advantage_sweep",
  title = "live-measure on-hit advantage for P1's normals (framedata.lua's algorithm, standalone)",
  log = "investigate_move_advantage_sweep.log",
  marker = "MOVE_ADV_SWEEP_DONE",
  savestate = SAVESTATE,
  require = { in_match = true },
  reps = STRENGTHS,

  on_start = function(ctx)
    a3_handle = cpu.setbreak(0x0182B4, "exec", function()
      local oka1, a1 = pcall(cpu.getregister, "a1")
      if not (oka1 and a1 == P2) then return end -- only P2-as-defender events
      a3_hits = (a3_hits or 0) + 1
      local oka3, a3 = pcall(cpu.getregister, "a3")
      if oka3 and a3 then
        local okb, b = pcall(memory.readbyte, a3 + 0x1C)
        if okb then a3_field_0x1c = b end
      end
    end)
    ctx.log(("# armed 0x0182B4 exec-hook (renda/hit-registration accumulation site): %s")
              :format(tostring(a3_handle ~= nil)))
  end,

  on_rep_start = function()
    freeze_ticks, prev_bid, prev_tp, hitstun_at = 0, nil, nil, nil
    a3_hits, a3_field_0x1c = 0, nil
    -- Fresh per rep: the reload is exactly what can silently fail, so rep N's
    -- hold must not inherit rep N-1's verdict.
    situation_hold = Situation.hold(SITUATION)
  end,

  -- Setup is Situation's now: settle, walk to the declared spacing, then VERIFY
  -- the situation before a single measurement tick runs. The old close_distance
  -- phase hardcoded "hold right", which silently assumed P1 starts on the left;
  -- Situation.reach picks the direction from the two x positions. And the
  -- verify step is new: previously nothing checked that the setup had actually
  -- worked, so a rep that ended up in the wrong situation was measured anyway
  -- and surfaced, if at all, as a merely surprising number.
  phases = Situation.followed_by(Situation.reach(SITUATION, { settle = 3 }), {

    { name = "attack",
      -- Hold the strength button briefly (not continuously -- a long hold
      -- risks the game consuming a second press once recovery ends within the
      -- window, contaminating the single-hit measurement) then let go and let
      -- the move play out untouched. P2 stands neutral: no input at all, so
      -- nothing blocks and the hit connects.
      hold = function(ctx)
        if ctx.phase_tick < 4 then return { ctx.rep } end
        return {}
      end,
      hold_desc = "P1:<rep> (4tk)",
      desc = "atkrecov and hitstun both measured",
      gate_value = function(ctx)
        return ("startup=%s atkrecov=%s hitstun=%s"):format(
          tostring(ctx.result.startup), tostring(ctx.result.atkrecov),
          tostring(ctx.result.hitstun))
      end,

      observe = function(ctx)
        local t = ctx.phase_tick
        local r = ctx.result

        -- The situation must hold THROUGH the measurement, not merely at its
        -- start. A per-rep savestate reload that silently did nothing, or a KO
        -- mid-move, produces a reading that currently looks identical to a
        -- clean one -- this is what makes the difference visible.
        if situation_hold then
          local held, why = situation_hold.check()
          if not held then
            ctx.abort("situation broke: " .. tostring(why))
            return                    -- leave ctx.cur alone; the rep is over
          end
        end
        local p1 = { attacking = attacking(P1), hurt = hurt(P1), hitfreeze = hitfreeze(P1) }
        local p2 = { hurt = hurt(P2), thrown = thrown(P2), hitfreeze = hitfreeze(P2) }
        local o1, o2 = ctx.prev.p1 or {}, ctx.prev.p2 or {}

        local cur_bid, cur_tp
        if p1.attacking then
          cur_bid = box_id(P1)
          if cur_bid and cur_bid ~= 0 then cur_tp = table_ptr(P1) end
        end
        if os.getenv("MOVE_ADV_TRACE") then
          ctx.log(("#   trace t=%d attacking=%s bid=%s p2.hurt=%s"):format(
                    t, tostring(p1.attacking),
                    cur_bid and ("0x%02X"):format(cur_bid) or "0/nil",
                    tostring(p2.hurt)))
        end

        -- box_id is 0 during startup frames (no active attack box yet -- the
        -- first version of this probe captured on the FIRST attacking tick and
        -- got 0x00 for all three known-nonzero moves) and can step through
        -- MULTIPLE nonzero ids across a single move's active frames. Naively
        -- keeping "the latest nonzero seen" over-shot by exactly 1 for all
        -- three moves (0x01/0x03/0x06 vs. the known-good 0x02/0x04/0x07) --
        -- because p2.hurt is only OBSERVED a tick after the collision that
        -- caused it (game-loop.md: "a hit detected on tick N is reacted to on
        -- tick N+1"), so by the time the transition fires, P1's animation has
        -- already stepped past the frame that actually connected. Capture from
        -- the last nonzero-box tick, not from whatever is current.
        local function capture()
          local use_prev = prev_bid and prev_bid ~= 0
          r.box_id = use_prev and prev_bid or cur_bid
          r.table_ptr = use_prev and prev_tp or cur_tp
        end

        if not r.startup then
          if p2.hurt and not o2.hurt then
            r.startup = t + DELAY.startup
            capture()
          elseif p2.thrown and not o2.thrown then
            r.startup = t
            capture()
          elseif o1.attacking and not p1.attacking then
            -- The attack finished without ever hitting.
            ctx.abort("WHIFFED (no hit registered)")
            return { p1 = p1, p2 = p2 }
          end
        end

        if r.startup and not r.atkrecov then
          if (o1.hurt and not p1.hurt)
             or (o1.attacking and not (p1.attacking or p1.hurt)) then
            r.atkrecov = t - freeze_ticks - r.startup + DELAY.atk_recover
          end
        end

        --[[ The defender's hit flags BLINK, and a blink is not a recovery.

          Measured, in the tape for this very probe (tools/tape.py): on
          Demitri's MP, p2.hurt went 0->1 at tick 197, back to 0 at 198, and
          1 again at 199 -- and p1.hitfreeze/p2.hitfreeze blinked with it, the
          whole hit state off for exactly one tick. Reading that first 1->0 as
          "hitstun ended" is what produced hitstun=2, advantage=-35 for a move
          whose real numbers are 40 and +4. LP has no blink on the same run,
          which is precisely why the anomaly looked like a property of the
          MOVE rather than of the MEASUREMENT.

          So the end of hitstun has to survive a tick before it counts. The
          candidate keeps the tick number it was first seen at, so confirming
          it costs a tick of latency but not a tick of accuracy.
        ]]
        if r.startup and not r.hitstun then
          local recovered = not (p2.hurt or p2.thrown)
          if hitstun_at and not recovered then
            hitstun_at = nil                      -- it blinked; still in hitstun
            -- Counted, not just swallowed. The residual +/-1 against the
            -- committed table is suspected to come from the blink tick being
            -- counted as a non-freeze tick (both recoveries subtract
            -- freeze_ticks), and that suspicion is only testable if each rep
            -- reports whether it blinked at all.
            r.blinks = (r.blinks or 0) + 1
          elseif hitstun_at and recovered then
            r.hitstun = hitstun_at                -- survived a second tick
          elseif recovered and (o2.hurt or o2.thrown) then
            hitstun_at = t - freeze_ticks - r.startup + DELAY.hit_recover
          end
        end

        if r.atkrecov and r.hitstun and not r.advantage then
          r.advantage = r.hitstun - r.atkrecov
          r.a3_hits, r.a3_field_0x1c = a3_hits, a3_field_0x1c
        end

        -- Both counters advance AFTER the checks above, which is what makes
        -- them mean "as of the start of this tick".
        if p1.hitfreeze or p2.hitfreeze then freeze_ticks = freeze_ticks + 1 end
        if cur_bid and cur_bid ~= 0 then prev_bid, prev_tp = cur_bid, cur_tp end

        return { p1 = p1, p2 = p2 }
      end,

      until_ = function(ctx)
        return ctx.result.atkrecov ~= nil and ctx.result.hitstun ~= nil
      end,
      timeout = 600 },
  }),

  -- `spacing` is the distance MEASURED at verify time, not the one declared by
  -- the preset (which is an upper bound the players sit inside). It earns a
  -- column because box_id and the whole advantage row are functions of it --
  -- see move-record-notes.md, where two committed tables turned out to have
  -- been taken at different distances that neither of them recorded.
  columns = {"rep", "spacing", "startup", "atkrecov", "hitstun", "advantage",
             "box_id", "table_ptr", "blinks", "a3_hits", "a3_field_0x1c"},
  fmt = {
    advantage     = function(v) return ("%+d"):format(v) end,
    box_id        = function(v) return ("0x%02X"):format(v) end,
    table_ptr     = function(v) return ("0x%06X"):format(v) end,
    a3_field_0x1c = function(v) return ("0x%02X"):format(v) end,
  },

  reduce = function(results, log, run)
    -- Say which situation produced these numbers. Spacing changes which
    -- sub-frame record the box_id capture lands on, so a table of results
    -- without its situation is not comparable to another table of results.
    --
    -- Both numbers, because they are not the same number. The preset declares
    -- an upper bound; the players come to rest one walk step inside it -- 33
    -- against a declared 36, 57 against a declared 60. Printing only the
    -- declared value is how a table gets labelled with a distance it was not
    -- taken at, which is the exact confusion that made Demitri's committed
    -- table (mid range) and Morrigan's (point blank) irreconcilable.
    local measured = {}
    for _, r in ipairs(results) do
      if r.spacing then measured[#measured + 1] = tostring(r.spacing) end
    end
    log(("# situation: %s (declared spacing %s, measured %s)")
          :format(SITUATION_NAME, tostring(SITUATION.spacing),
                  #measured > 0 and table.concat(measured, "/") or "unrecorded"))
    log("# (P1 attacker, on-hit; advantage = hitstun - atkrecov)")

    -- Post-conditions: assert the thing that was claimed to be measured
    -- actually happened. A whiff that quietly produced no startup used to be
    -- visible only as a blank cell.
    for _, r in ipairs(results) do
      Situation.check_post(run, r,
        {"not_timed_out", "connected", "box_id_captured"})
    end

    pcall(cpu.clearbreak, a3_handle)
    run.log("# 0x0182B4 hook cleared")
  end,
}
