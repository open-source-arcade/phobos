--[[
  Are chain and renda really two mechanics, live?

  docs/chain-and-renda-decoded.md decodes them apart from the ROM alone. Every
  claim on that page is [ROM]; NOT ONE IS [MEASURED]. This probe is the missing
  half, and it exists because the last renda probe in this repo
  (investigate_renda_a3.lua) ran once, failed, and had its failure quoted as a
  success in two other files for a week.

  THIS PROBE HAS NEVER BEEN RUN. Written 2026-08-06 alongside the decode; the
  session that wrote it was not permitted to launch the emulator. Treat every
  number it prints as unseen until someone runs it.

  WHAT IT PROVES, and each has a way to be wrong:

    1. A RENDA sets RENDA_FLAG (+0x11A) and leaves CHAIN_FLAG (+0x119) alone.
       0x028FF0 is `st.b 0x11A` and the renda branch jumps PAST `st.b 0x119` at
       0x028ED0. If both bytes light up together, the two mechanics share a
       tail and the whole decode is wrong.

    2. A CHAIN sets CHAIN_FLAG and leaves RENDA_FLAG alone. Same test, other
       direction. Run BOTH: one alone passes if the game simply sets both flags
       on every normal.

    3. RENDA FIRES ON A WHIFF. This is the sharpest discriminator and the one
       worth the run on its own. Renda_Check is called at 0x028E5E, two
       instructions BEFORE the ATTACK_CONNECTED (+0x39) gate at 0x028E66, so a
       renda must be observable with +0x39 still zero. A chain must never be.

    4. scripts/state/chain-renda.lua predicts what the game actually started.
       The model is fed the same struct bytes on the tick before and scored
       against INCOMING_MOVE_STRENGTH / NORMAL_GROUP_IS_KICK on the tick after.

  THE MASH MUST RELEASE BETWEEN PRESSES, and this is why the previous probe
  measured nothing. Renda_Check reads INPUT_PRESSED (+0x126), the RISING EDGE.
  investigate_renda_a3.lua held LP every tick with no gap; a held button has one
  rising edge ever, so 120 ticks of "mashing" pressed the button once. Every
  press below is one tick on, one tick off.

  DEMITRI BY DEFAULT because the published Renda Bonus roster lists him under
  "All Lights" -- Anakaris and Gallon have NO renda window at all and would make
  a correct probe report zero renda events. If you change VSAV_RENDA_CHAR,
  check that roster first (vsav-knowledge Vampire_Savior_Renda_Bonus.md).

  P1 ATTACKS. The savestate names P1's character, and the renda roster is about
  the attacker, so the side that must be Demitri is the attacking one.

  RUN IT:

    lemalta test --alongside \
      --lua scripts/probes/moves/verify_chain_vs_renda.lua \
      --log chain_vs_renda.log --marker CHAIN_RENDA_DONE --timeout 300

  Output lands in scripts/probes/moves/chain_vs_renda.log and
  scripts/probes/moves/chain_vs_renda.ndjson (beside this file -- FBNeo chdir()s
  to the script's own directory).

  Set VSAV_RENDA_CHAR to try another character, e.g.
  `VSAV_RENDA_CHAR=morrigan lemalta test --alongside ...` with the same flags.

  PASS, all seven:
    * >= 6 renda events observed          <- WITHOUT THIS EVERYTHING ELSE IS
    * >= 6 chain events observed             VACUOUS. Zero events passes every
                                             flag check below by saying nothing,
                                             and that is exactly what a probe
                                             pressing nothing looks like.
    * 0 ticks where BOTH flags are set
    * >= 1 renda event with ATTACK_CONNECTED == 0 (renda on whiff)
    * 0 chain events with ATTACK_CONNECTED == 0
    * model agreement >= 90% of scored transitions
    * 0 model disagreements of the KIND kind (calling a renda a chain, or the
      reverse) -- a strength/group mismatch is a lesser error and is reported
      separately rather than failing the run

  FAIL LOOKS LIKE: 0 renda events (either the mash is not landing, or this
  character has no renda window -- check the roster before blaming the code);
  both flags set on the same tick (the decode is wrong); a chain observed with
  +0x39 == 0 (the connected gate is not what this page says it is); or a KIND
  disagreement, which means chain-renda.lua's ordering does not match the ROM.

  A NOTE ON THE FLAGS. Both are cleared together in the mass reset at
  0x026EEA/0x026EF6 on return to neutral, so they are only readable during the
  move they belong to. Sample every tick, not at the end.
]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local CR        = require 'scripts.state.chain-renda'

local want = (os.getenv("VSAV_RENDA_CHAR") or "demitri"):lower()

local run = Dev.begin{
  title = "chain and renda are two mechanics, and the flags prove it",
  log = "chain_vs_renda.log", marker = "CHAIN_RENDA_DONE",
  savestate = want, require = { in_match = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- Direction from RELATIVE POSITION, never a facing byte -- memory-map records
-- two unconfirmed facing candidates and guessing wrong walks the attacker away.
local function p1_toward()
  return (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
         and "Right" or "Left"
end

local rb, rw = memory.readbyte, memory.readword

local function sample()
  return {
    chain_flag = rb(P1 + P.CHAIN_FLAG),
    renda_flag = rb(P1 + P.RENDA_FLAG),
    connected  = rb(P1 + P.ATTACK_CONNECTED),
    disabled   = rb(P1 + P.CHAINS_DISABLED),
    chain_tmr  = rb(P1 + P.CHAIN_TIMER),
    latch      = rw(P1 + P.BUTTON_LATCH),
    pressed    = rw(P1 + P.INPUT_PRESSED),
    anim_flag  = rb(P1 + P.ANIM_NEW_FLAG),
    air        = rb(P1 + P.AIR_STATE),
    df_a       = rb(P1 + 0x111),          -- unnamed; see the doc's open list
    df_b       = rb(P1 + P.IN_DARK_FORCE),
    strength   = rb(P1 + P.INCOMING_MOVE_STRENGTH),
    group      = rb(P1 + P.NORMAL_GROUP_IS_KICK),
    attacking  = rb(P1 + P.IS_ATTACKING),
  }
end

local seen = {}
local function step(set)
  pcall(joypad.set, set or {})
  emu.frameadvance()
  seen[#seen + 1] = sample()
end

-- ---------------------------------------------------------------------
-- Control: neutral. Neither flag may be set while nobody is attacking.
-- ---------------------------------------------------------------------
local NEUTRAL = 40
log("# neutral control...")
for _ = 1, NEUTRAL do step{} end

-- Close the distance so the lights reach.
local toward = p1_toward()
for _ = 1, 40 do step{ [key("P1 " .. toward)] = true } end
log(("# approach done at %d ticks"):format(#seen))
local renda_start = #seen + 1

-- ---------------------------------------------------------------------
-- RENDA: the same button, released between presses.
-- ---------------------------------------------------------------------
log("# renda: LP, one tick on / one tick off")
for i = 1, 80 do
  step{ [key("P1 Weak Punch")] = (i % 2 == 1) }
end

-- Let the flags clear before the other half, or a renda flag left standing
-- would be attributed to the chain that follows.
for _ = 1, 30 do step{} end
local chain_start = #seen + 1

-- ---------------------------------------------------------------------
-- CHAIN: up the series, one button at a time, never two together.
-- 0x028F78 drops the chain on two buttons, so overlap would measure nothing.
-- ---------------------------------------------------------------------
log("# chain: LP -> MP -> HP, one button at a time")
local SERIES = { "P1 Weak Punch", "P1 Medium Punch", "P1 Strong Punch" }
for rep = 1, 6 do
  for _, name in ipairs(SERIES) do
    step{ [key(name)] = true }
    step{}
    step{}
  end
  for _ = 1, 12 do step{} end
end

log(("%d ticks observed"):format(#seen))

-- ---------------------------------------------------------------------
-- Scoring
-- ---------------------------------------------------------------------

local neutral_flags = 0
for i = 1, math.min(NEUTRAL, #seen) do
  local s = seen[i]
  if s.attacking == 0 and (s.chain_flag ~= 0 or s.renda_flag ~= 0) then
    neutral_flags = neutral_flags + 1
  end
end

-- An EVENT is a rising edge on either flag: the tick it goes from clear to set.
-- Counting ticks-with-the-flag-set instead would score how long a move lasts.
local renda_events, chain_events, both_ticks = 0, 0, 0
local renda_whiff, chain_whiff = 0, 0
local model_ok, model_kind_bad, model_move_bad, model_silent = 0, 0, 0, 0
local first_kind_bad = nil

for i = 2, #seen do
  local prev, s = seen[i - 1], seen[i]
  local rose_renda = (prev.renda_flag == 0 and s.renda_flag ~= 0)
  local rose_chain = (prev.chain_flag == 0 and s.chain_flag ~= 0)

  if s.renda_flag ~= 0 and s.chain_flag ~= 0 then
    both_ticks = both_ticks + 1
  end

  if rose_renda or rose_chain then
    local kind
    if rose_renda then
      renda_events = renda_events + 1
      kind = "renda"
      if prev.connected == 0 then renda_whiff = renda_whiff + 1 end
    end
    if rose_chain then
      chain_events = chain_events + 1
      kind = kind or "chain"
      if prev.connected == 0 then chain_whiff = chain_whiff + 1 end
    end

    -- Score the pure model against the SAME bytes the ROM saw: prev is the
    -- tick the decision was taken on, s carries what it produced.
    local got = CR.decide({
      match_gate = 0, input_locked = 0,
      air_state = prev.air, dark_force_a = prev.df_a, dark_force_b = prev.df_b,
      anim_flag = prev.anim_flag,
      connected = prev.connected, disabled = prev.disabled,
      latch = prev.latch, chain_timer = prev.chain_tmr, pressed = prev.pressed,
      strength = prev.strength, group = prev.group,
    })
    if not got then
      model_silent = model_silent + 1
    elseif got.kind ~= kind then
      model_kind_bad = model_kind_bad + 1
      first_kind_bad = first_kind_bad or
        ("tick %d: game=%s model=%s"):format(i, kind, got.kind)
    elseif got.strength ~= s.strength or got.group ~= s.group then
      model_move_bad = model_move_bad + 1
    else
      model_ok = model_ok + 1
    end
  end
end

local scored = model_ok + model_kind_bad + model_move_bad + model_silent
local agree_pct = (scored > 0) and (model_ok * 100 / scored) or 0

log(("# renda events %d (whiff %d), chain events %d (whiff %d)")
    :format(renda_events, renda_whiff, chain_events, chain_whiff))
log(("# both flags on one tick: %d ; neutral flag ticks: %d")
    :format(both_ticks, neutral_flags))
log(("# model: ok %d, wrong-kind %d, wrong-move %d, silent %d (%.0f%% agree)")
    :format(model_ok, model_kind_bad, model_move_bad, model_silent, agree_pct))
if first_kind_bad then log("# first kind disagreement: " .. first_kind_bad) end

-- `run.streams:emit`, NOT a Dev.emit that does not exist. The first draft of
-- this probe guarded on `if Dev.emit then`, which is false in every build --
-- the record would simply never have been written and the .ndjson would have
-- looked like a run that produced nothing.
if run.streams then
  run.streams:emit("chain_renda.result", {
    renda_events = renda_events, chain_events = chain_events,
    renda_whiff = renda_whiff, chain_whiff = chain_whiff,
    both_ticks = both_ticks, neutral_flags = neutral_flags,
    model_ok = model_ok, model_kind_bad = model_kind_bad,
    model_move_bad = model_move_bad, model_silent = model_silent,
    ticks = #seen, renda_start = renda_start, chain_start = chain_start,
    character = want,
  })
end

Dev.check(run, neutral_flags == 0,
  "control: no chain/renda flag during the neutral approach")
Dev.check(run, renda_events >= 6,
  ("non-vacuity: >= 6 renda events (got %d)"):format(renda_events))
Dev.check(run, chain_events >= 6,
  ("non-vacuity: >= 6 chain events (got %d)"):format(chain_events))
Dev.check(run, both_ticks == 0,
  ("the two flags are never set together (got %d ticks)"):format(both_ticks))
Dev.check(run, renda_whiff >= 1,
  ("renda fires with ATTACK_CONNECTED == 0 (got %d)"):format(renda_whiff))
Dev.check(run, chain_whiff == 0,
  ("no chain fires with ATTACK_CONNECTED == 0 (got %d)"):format(chain_whiff))
Dev.check(run, model_kind_bad == 0,
  ("chain-renda.lua never confuses the two kinds (got %d)"):format(model_kind_bad))
Dev.check(run, agree_pct >= 90,
  ("chain-renda.lua agrees on >= 90%% of transitions (got %.0f%%)"):format(agree_pct))

Dev.finish(run)
