--[[
  What phase is the game in right now: a live match, the character-select
  screen, or neither.

  Deliberately in state/ rather than dev/, because these are facts about the
  game, not about testing. Two consumers want the same answers:

    * the live trainer -- gameState.lua already had match_begun() for exactly
      this reason, and features that should only act mid-match (or only on CSS)
      each re-derived their own version;
    * dev harnesses -- a run that measures the wrong phase produces confident
      nonsense, so preconditions check these before doing anything.

  One source of truth, so a correction lands everywhere at once.

  DERIVED EMPIRICALLY (scripts/probes/css/css_probe.lua), not guessed. That probe
  samples a bank of addresses during a live match, writes
  Match.RETURN_TO_CSS_TRIGGER to force the game back to character select, and
  samples again -- an A/B within a single run, so the state change isn't
  confounded with anything that differs between launches:

    probe               in match          on CSS
    CHAR_ACTIVE (P1/P2) 0x01              0x00
    CHARSELECT_TIMER    0x00              0x16..0x19 (counting down)
    ANIM_FRAME_PTR      a ROM address     0x00000000
    CURRENT_STAGE       0x08              0x00
    ROUND_TIMER         0x60..0x63        0x00

  KNOWN LIMIT: that A/B separates IN-MATCH from CSS. It does NOT establish how
  these read on the title screen, in attract mode, or in menus, because the
  probe never visited them. on_css() therefore leads with CHARSELECT_TIMER --
  a character-select countdown is the one signal unlikely to be running
  anywhere else -- but treat "not in a match" as genuinely unknown territory
  rather than assuming it means CSS. See MemoryMap.CharSelect.
]]

local MemoryMap = require 'scripts.state.memory-map'

local GamePhase = {}

local P = MemoryMap.Player
local SYS = MemoryMap.SYSTEM_BASE

local function base(player)
  return player == 2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
end

-- ---------------------------------------------------------------------
-- Primitive reads, named so callers don't re-derive offsets
-- ---------------------------------------------------------------------

function GamePhase.char_active(player)
  return memory.readbyte(base(player) + P.CHAR_ACTIVE) == 0x01
end

function GamePhase.charselect_timer(player)
  return memory.readbyte(base(player) + P.CHARSELECT_TIMER)
end

function GamePhase.anim_pointer(player)
  return memory.readdword(base(player) + P.ANIM_FRAME_PTR)
end

-- ---------------------------------------------------------------------
-- Phases
-- ---------------------------------------------------------------------

-- Both characters locked in. This is gameState.lua's original match_begun()
-- condition, kept as the same check so behaviour is unchanged.
function GamePhase.match_begun()
  return GamePhase.char_active(1) and GamePhase.char_active(2)
end

-- Actually playing: the animation pointer walks that character's animation
-- table in ROM. Distinct from match_begun(), which only says both sides are
-- locked in -- the pointer is what proves the match is RUNNING (it reads
-- 0x00000000 the moment the game leaves a match).
function GamePhase.in_match(player)
  local ptr = GamePhase.anim_pointer(player or 1)
  return ptr >= 0x100000 and ptr < 0x400000
end

-- On the character-select screen.
--
-- Leads with the countdown because it is the only probed signal that is
-- positively CSS rather than merely "not a match": CHAR_ACTIVE == 0,
-- ANIM_FRAME_PTR == 0 and CURRENT_STAGE == 0 would all also hold on a title
-- screen, so on their own they cannot tell CSS from any other non-match state.
function GamePhase.on_css()
  if GamePhase.charselect_timer(1) == 0 then return false end
  if GamePhase.char_active(1) or GamePhase.char_active(2) then return false end
  return not GamePhase.in_match(1)
end

-- `GamePhase.elsewhere()` WAS HERE and is deleted, not moved. It returned
-- `not in_match(1) and not on_css()` and had zero callers in either repo; the
-- next function re-derives the identical condition and answers "other", and it
-- has five (state/gameState.lua:12, state/video/readout.lua:140,
-- dev/harness.lua:753, probes/css/css_verify.lua:64,
-- probes/css/css_confirm_probe.lua:91). Two names for one condition is how they
-- come to disagree. `[MEASURED 2026-08-08]`
--
-- "Neither playing nor selecting" -- title, attract, menus, transitions -- is
-- still what `"other"` means, and it is still named for what it IS (unknown)
-- rather than implying it has been characterised.
function GamePhase.name()
  if GamePhase.in_match(1) then return "match" end
  if GamePhase.on_css() then return "css" end
  return "other"
end

return GamePhase
