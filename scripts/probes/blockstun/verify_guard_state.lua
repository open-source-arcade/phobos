--[[
  Confirm the guardability decode live: a player blocks IF AND ONLY IF the
  animation frame they are currently displaying is a guard frame, and the byte
  that says so is frame+0x0B off ANIM_FRAME_PTR (+0x01C).

  scripts/state/guard.lua is a pure ROM decode of `?_Get-Hit` (0x018230). Its
  central claim is unusual enough to be worth a live run, because it says the
  block/hit decision is NOT a function of the defender's state bytes:

      0x0182F2  movea.l $1C(a1),a0    ; the DEFENDER's ANIM_FRAME_PTR
      0x0182F6  move.b  $0B(a0),d0    ; frame+0x0B -- the GUARD KIND
      0x0182FA  ble.w   $01840C       ; <= 0 (SIGNED) -> HIT

  and that the byte takes exactly three positive values, found as one
  contiguous 4/4/1 run in every animation table read:

      1 standing guard   2 crouching guard   3 air guard   0 not guarding

  This probe re-measures five things against the running game:

    1. NEUTRAL       -> frame+0x0B == 0. You are not guarding while idle, and
                        the ROM would call an attack landing now a HIT.
    2. PROXIMITY     -> holding back with an attack incoming makes it 1.
                        This is the claim that the guard frame is entered
                        BEFORE contact, by 0x027694/0x02777C, not at contact.
    3. CROUCH GUARD  -> holding down-back makes it 2, and IS_CROUCHING (+0x121)
                        is non-zero on the SAME tick.
    4. THE BICONDITIONAL -> on every tick GET_HIT_TYPE (+0x054) holds the block
                        sentinel 0xFF, the guard byte sampled that tick was a
                        guard frame. This is the actual decode; 1-3 are how we
                        get into a position to test it.
    5. JAILING       -> the guard byte stays non-zero THROUGH blockstun, which
                        is why a blockstring's later hits are blocked too.
                        Anim_ProcessFrameEntry (0x027688) tests this same byte.

  WHY A LIVE RUN AND NOT JUST THE SPEC. guard_spec.lua pins the arithmetic; it
  cannot tell you that frame+0x0B is the byte the game reads. The specific way
  this decode could be wrong is that A0 at 0x0182F2 is not the animation frame
  entry -- tools/m68k_english.py rendered `$0B(a0)` as "FACING" because +0x0B
  is FACING in the PLAYER struct, and a base-register mix-up is exactly the
  error that file's own header warns about. Check 2 is what separates the two
  readings: FACING does not become 1 because you held back.

  READING THE BYTE. It lives in the program ROM, not in work RAM --
  memory.readbyte(ANIM_FRAME_PTR + 0x0B), where the pointer is read fresh each
  tick. The tables are above 0x100000 so there is no CPS2 decryption question:
  the same bytes read identically from the ROM image offline.

  SAMPLING. spec.rollout / the frameskip subscription fires once per FRAME and
  a frame is one to two logic ticks (docs/harness.md §4). That is fine HERE and
  would not be elsewhere: every assertion below is about which VALUES the byte
  takes and whether two bytes agree ON THE SAME SAMPLE. No duration is claimed
  anywhere in this probe, deliberately -- the guard runs are 4/4/1 ENTRIES, not
  4/4/1 ticks, and this probe does not try to count them.

  Run (the rig must be EMPTY first -- `lemalta status`; a second instance
  stalls inside Dev.begin's settle and looks exactly like a hang here):

    lemalta test --alongside \
      --lua scripts/probes/blockstun/verify_guard_state.lua \
      --log verify_guard_state.log \
      --marker GUARD_STATE_DONE --timeout 400

  `--log` is a BARE FILENAME on purpose: lemalta resolves a bare name beside
  the script, which is where FBNeo's chdir() puts it. A --log carrying a
  directory is resolved against the checkout root instead -- the poller then
  watches a file nothing writes, times out, and reports a HANG on a run that
  finished.

  Log lands at scripts/probes/blockstun/verify_guard_state.log.

  NOT YET RUN. [PREDICTED FROM ROM 2026-08-07] -- every expectation below is
  derived from the image, not from a run. The first person to run it should
  replace this paragraph with what actually happened, and if the log disagrees
  with guard.lua, THE LOG WINS and the decode is what gets corrected.

  PASS looks like, exactly:

    * `# neutral: guard byte 0 on <n> of <n> sampled ticks`
    * `# proximity: standing guard (1) first seen at tick <t>`
    * `# crouch:    crouching guard (2) seen with IS_CROUCHING non-zero on <n> ticks`
    * `# biconditional: <n> blocked ticks, <n> with a guard frame, 0 without`
    * `# jailing: guard byte stayed non-zero for <n> ticks after impact`
    * `# NON-VACUITY blocked_ticks=<n> guard_ticks=<n> kinds_seen={1,2}`
      with both counts well above zero
    * `SUMMARY: 6 passed, 0 failed`

  A WRONG result is recognisable as one:

    * `neutral: guard byte <nonzero>` means the byte is not what this decode
      says -- most likely A0 is not the animation frame and the whole reading
      is wrong. This is the check that kills the decode if it is going to die.
    * `proximity: standing guard (1) NEVER SEEN` with blocked_ticks > 0 is the
      most interesting failure: blocks are happening without the byte ever
      going to 1, so the byte is not the guard kind. If blocked_ticks is ALSO
      0 it is the apparatus, not the decode -- P1 never actually blocked
      anything, and the non-vacuity line is what tells the two apart.
    * `biconditional: ... <n> without` -- ANY non-zero count here refutes the
      central claim directly. It means the game blocked an attack on a tick
      when the defender's frame was not a guard frame.
    * `kinds_seen` containing a value outside {1,2,3} means an animation table
      holds a fourth guard kind. Guard.unexpected_kind() exists so this is a
      FAIL line rather than a silently swallowed disagreement, and the finding
      would be that table.
    * AIR GUARD (3) is NOT asserted. Scripting a clean air-block needs the
      attacker airborne at the same moment (0x018326), which this probe does
      not set up, so a 3 is REPORTED if it happens and its absence is
      INCONCLUSIVE -- not a pass and not a failure. Do not read an empty air
      line as evidence that air guard does not exist; the ROM branch is at
      0x01830E and the frame is in every table scanned.
]]

local Dev         = require 'scripts.dev.harness'
local MemoryMap   = require 'scripts.state.memory-map'
local Guard       = require 'scripts.state.guard'
local joypadKeys  = require 'scripts.utilities.joypad-keys'

local P  = MemoryMap.Player
local PA = MemoryMap.PlayerAbsolute

-- frame+0x0B off the entry ANIM_FRAME_PTR points at. NOT a player-struct
-- offset -- see guard.lua's header and memory-map's animation-frame block.
local FRAME_GUARD_KIND = 0x00B
local BLOCK_SENTINEL   = 0xFF   -- GET_HIT_TYPE (+0x054) == blocked

local run = Dev.begin{
  title = "frame+0x0B is the guard kind, and a block requires a guard frame",
  log = "verify_guard_state.log",
  marker = "GUARD_STATE_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
  streams = true,
}
if not run then return end
local log = run.log

local keys1 = joypadKeys.discover(log, 1)
local keys2 = joypadKeys.discover(log, 2)

local function u8(a) local ok, v = pcall(memory.readbyte, a); return ok and v or nil end
local function u16(a) local ok, v = pcall(memory.readword, a); return ok and v or nil end
local function u32(a) local ok, v = pcall(memory.readdword, a); return ok and v or nil end

-- The guard byte, read fresh: follow ANIM_FRAME_PTR into ROM every tick.
-- Returns nil rather than a plausible 0 when the pointer is unreadable, so a
-- broken read cannot masquerade as "not guarding".
local function guard_byte(base)
  local ptr = u32(base + P.ANIM_FRAME_PTR)
  if not ptr or ptr == 0 or ptr > 0x3FFFFF then return nil end
  return u8(ptr + FRAME_GUARD_KIND)
end

local function x_of(base) return u16(base + P.X_POS) or 0 end
local function p1_facing() return u8(MemoryMap.P1_BASE + P.FACING) end
local function p1_crouch() return u8(MemoryMap.P1_BASE + P.IS_CROUCHING) end
local function p1_hit_type() return u8(MemoryMap.P1_BASE + P.GET_HIT_TYPE) end
local function blockstun() return u8(PA.P1_BLOCK_STUN_TIMER) or 0 end

-- Tallies. Every one of these is a count so that ZERO is visible in the log
-- rather than being the silent default that passes everything downstream.
local neutral_samples, neutral_zero = 0, 0
local guard_ticks, blocked_ticks, blocked_without_guard = 0, 0, 0
local crouch_guard_agree_ticks = 0
local unexpected_kind_ticks = 0
local kinds_seen = {}
local first_standing_tick, first_crouch_tick, first_air_tick = nil, nil, nil
local jail_ticks = 0
local unreadable_ticks = 0

local phase = "settle"
local impact_tick, phase_started = nil, 0
local p2_punch_ticks_left = 0
local done = false
local TICKS_MAX = 1200

local function note_kind(v, tick)
  if v == nil then unreadable_ticks = unreadable_ticks + 1; return end
  if Guard.is_guard_frame(v) then
    guard_ticks = guard_ticks + 1
    kinds_seen[v] = (kinds_seen[v] or 0) + 1
    if Guard.unexpected_kind(v) then
      unexpected_kind_ticks = unexpected_kind_ticks + 1
      log(("# tick %d: UNEXPECTED guard kind %d -- the ROM accepts it, guard.lua cannot name it")
            :format(tick, v))
    end
    if v == Guard.STANDING and not first_standing_tick then first_standing_tick = tick end
    if v == Guard.CROUCHING and not first_crouch_tick then first_crouch_tick = tick end
    if v == Guard.AIR and not first_air_tick then first_air_tick = tick end
  end
end

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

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

  local gb = guard_byte(MemoryMap.P1_BASE)
  local ht = p1_hit_type()

  -- CHECK 4, sampled unconditionally on EVERY tick of the run, in every
  -- phase: whenever the game says "blocked", the guard byte must be a guard
  -- frame. This is the decode; the phases below only manufacture blocks.
  if ht == BLOCK_SENTINEL then
    blocked_ticks = blocked_ticks + 1
    if not Guard.is_guard_frame(gb) then
      blocked_without_guard = blocked_without_guard + 1
      log(("# tick %d: BLOCKED with guard byte %s -- REFUTES the decode")
            :format(run.frame, tostring(gb)))
    end
  end
  note_kind(gb, run.frame)

  local set = {}

  if phase == "settle" then
    -- CHECK 1: neutral. No input at all, so nothing can be entering a guard.
    neutral_samples = neutral_samples + 1
    if gb == 0 then neutral_zero = neutral_zero + 1 end
    if run.frame >= 30 then
      log(("# neutral: guard byte 0 on %d of %d sampled ticks")
            :format(neutral_zero, neutral_samples))
      phase = "close_distance"
    end

  elseif phase == "close_distance" then
    set[keys1.right] = true
    set[keys2.left] = true
    local dx = x_of(MemoryMap.P1_BASE) - x_of(MemoryMap.P2_BASE)
    if dx < 0 then dx = -dx end
    if dx <= 36 then
      phase = "stand_block"
      phase_started = run.frame
      p2_punch_ticks_left = 4
      log(("# tick %d: distance closed (dx=%d) -- P1 stand-blocks, P2 jabs"):format(run.frame, dx))
    end

  elseif phase == "stand_block" then
    -- CHECK 2: hold AWAY from the opponent. Proximity guard should put P1
    -- into the standing guard frame BEFORE any contact.
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    if p2_punch_ticks_left <= 0 and (run.frame % 20) == 0 then p2_punch_ticks_left = 4 end
    if p2_punch_ticks_left > 0 then
      set[keys2.lp] = true
      p2_punch_ticks_left = p2_punch_ticks_left - 1
    end
    if blockstun() ~= 0 and not impact_tick then
      impact_tick = run.frame
      log(("# tick %d: IMPACT while stand-blocking (blockstun=%d, guard byte=%s)")
            :format(run.frame, blockstun(), tostring(gb)))
    end
    -- CHECK 5: jailing -- count ticks after impact where the byte stays set.
    if impact_tick and Guard.is_guard_frame(gb) then jail_ticks = jail_ticks + 1 end
    if run.frame - phase_started >= 200 then
      phase = "crouch_block"
      phase_started = run.frame
      log(("# tick %d: switching to crouch block"):format(run.frame))
    end

  elseif phase == "crouch_block" then
    -- CHECK 3: down-back. The crouching guard frame is 2, and IS_CROUCHING
    -- must be non-zero on the SAME sample -- two bytes, one decision.
    local facing = p1_facing()
    local away = (facing == 1) and keys1.left or keys1.right
    if away then set[away] = true end
    set[keys1.down] = true
    if p2_punch_ticks_left <= 0 and (run.frame % 20) == 0 then p2_punch_ticks_left = 4 end
    if p2_punch_ticks_left > 0 then
      set[keys2.lp] = true
      p2_punch_ticks_left = p2_punch_ticks_left - 1
    end
    if gb == Guard.CROUCHING and (p1_crouch() or 0) ~= 0 then
      crouch_guard_agree_ticks = crouch_guard_agree_ticks + 1
    end
    if run.frame - phase_started >= 200 then
      done = true

      log(("# proximity: standing guard (1) %s"):format(
        first_standing_tick and ("first seen at tick " .. first_standing_tick) or "NEVER SEEN"))
      log(("# crouch:    crouching guard (2) seen with IS_CROUCHING non-zero on %d ticks")
            :format(crouch_guard_agree_ticks))
      log(("# air:       air guard (3) %s -- not asserted either way")
            :format(first_air_tick and ("seen at tick " .. first_air_tick) or "not observed (INCONCLUSIVE)"))
      log(("# biconditional: %d blocked ticks, %d with a guard frame, %d without")
            :format(blocked_ticks, blocked_ticks - blocked_without_guard, blocked_without_guard))
      log(("# jailing: guard byte stayed non-zero for %d ticks after impact"):format(jail_ticks))
      local kinds = {}
      for k in pairs(kinds_seen) do kinds[#kinds + 1] = k end
      table.sort(kinds)
      log(("# NON-VACUITY blocked_ticks=%d guard_ticks=%d kinds_seen={%s} unreadable=%d")
            :format(blocked_ticks, guard_ticks, table.concat(kinds, ","), unreadable_ticks))

      run.streams:emit("guard_state.result", {
        neutral_samples = neutral_samples, neutral_zero = neutral_zero,
        guard_ticks = guard_ticks, blocked_ticks = blocked_ticks,
        blocked_without_guard = blocked_without_guard,
        crouch_guard_agree_ticks = crouch_guard_agree_ticks,
        kinds_seen = kinds_seen, jail_ticks = jail_ticks,
        unexpected_kind_ticks = unexpected_kind_ticks,
        unreadable_ticks = unreadable_ticks,
      })

      -- NON-VACUITY FIRST. Zero blocks and zero guard frames pass every
      -- assertion below by saying nothing, and that is exactly what a probe
      -- pressing nothing looks like.
      Dev.check(run, blocked_ticks > 0,
        "NON-VACUITY: at least one tick was actually blocked")
      Dev.check(run, guard_ticks > 0,
        "NON-VACUITY: at least one guard frame was actually observed")

      Dev.check(run, neutral_samples > 0 and neutral_zero == neutral_samples,
        "neutral: the guard byte is 0 on every idle tick")
      Dev.check(run, first_standing_tick ~= nil,
        "proximity: holding back produced the standing guard frame (1)")
      Dev.check(run, blocked_without_guard == 0,
        "biconditional: every blocked tick had a guard frame")
      Dev.check(run, unexpected_kind_ticks == 0,
        "no guard kind outside {1,2,3} was observed")

      Dev.finish(run)
    end
  end

  pcall(joypad.set, set)
end)
