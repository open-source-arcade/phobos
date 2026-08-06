--[[
  Measure why css_make_savestate's confirm phase never locks a character in,
  and re-observe the 0x01 -> 0x05 cursor jump it hit right after settling.

  What the annotations (fbneo-rr/annotations/vsavj.json) say should happen:
    - CHAR-SEL_InputValueAssesment (0x020A3E) reads buttons only after the
      restriction timer at 0xFF8839 counts down to zero.
    - CHAR-SEL_Input-Analysis (0x020B38): ANY single attack button confirms;
      each button just picks a costume (LP/MP/HP/LK/MK/HK). There is no
      special confirm button to discover.
  So a clean LP edge after the restriction timer clears should write the
  Character ID and advance the scene. This probe presses exactly that and
  logs every relevant byte on change, so whichever link in the chain is
  broken names itself:
    - presses never land        -> joypad.get read-back never shows the key
    - restriction timer stuck   -> FF8839 never reaches zero
    - confirm works             -> char-active/phase changes after the press

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_confirm_probe.lua \
      --log css_confirm_probe.log --marker CSS_CONFIRM_DONE --timeout 260

  Log lands at scripts/probes/css/css_confirm_probe.log.

  THREE Dev.checks, all in the `done` stage, plus one early-exit failure
  ("reached CSS with a nonzero cursor") if the watch stage runs 900 frames
  without CSS coming up. The FIRST is the NON-VACUITY check and it is the
  whole point of the probe's design: "LP press visible in joypad.get
  read-back (N/M frames)". A probe that pressed a key name the driver does not
  have would drive 600 frames, press nothing, and every other reading would
  still look sane -- landed == 0 is what catches that.

  EXPECT: SUMMARY: 3 passed, 0 failed, and a match that actually starts.

  [MEASURED] dev-scripts/css_confirm_probe.log, 2026-07-26, P1=Demitri
  P2=Morrigan. That log predates the move of these probes out of dev-scripts/
  and is gitignored, so it may not be on your disk. Figures:

    * CSS reached at f99 with P1cur=0x01 P2cur=0x05, restrict=0x1E
    * restrict counts 0x1E -> 0x00 one per frame, f99 to f129: THIRTY frames
    * LP visible in the read-back on 7 of 15 pressing frames (the 2-down /
      28-up cadence means only some pressing frames are sampled -- any
      non-zero count is the pass)
    * match started at press-frame 220, act going 0x00/0x00 -> 0x01/0x01

  THE PREMISE IN THE FIRST LINE OF THIS HEADER IS DISPROVED BY ITS OWN LOG.
  Confirm is not broken: a clean LP edge locks a character in and starts the
  match, exactly as CHAR-SEL_Input-Analysis (0x020B38) says any single attack
  button should. What css_make_savestate was missing was the WAIT -- inputs
  before the restriction timer hits zero are discarded
  (CHAR-SEL_InputValueAssesment, 0x020A3E). Read this as a confirmation of the
  annotations, not as a bug hunt.

  ONE THING TO KNOW BEFORE TRUSTING check 2: the RESTRICTION constant above is
  a hand-typed 0xFF8839, and per scripts/state/memory-map.lua that is
  CharSelect.P2_RESTRICTION_TIMER -- P1's copy is 0xFF8439. The check text
  says "restriction timer FF8839 reached zero", so it is reading P2's byte
  whatever the player. Both count together in practice and the reading above
  still stands, but a successor wanting P1 specifically should use
  MemoryMap.CharSelect.P1_RESTRICTION_TIMER rather than this literal.

  FAIL LOOKS LIKE: `landed = 0/N` -- nothing was pressed for 600 frames and
  the other two checks are worthless (Dev.begin discovers the key names; do
  not invent them); restrict never reaching 0x00, which would mean the timer
  is not what the annotations say and the whole input model is wrong; or "600
  frames of LP edges, still not in a match" with landed > 0 and restrict == 0,
  which is the genuinely interesting failure -- presses landing, the lockout
  clear, and confirm still not taking.
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "confirm mechanics on CSS: restriction timer, LP edge, scene change",
  log = "css_confirm_probe.log",
  marker = "CSS_CONFIRM_DONE",
  require = { in_match = true, inputs = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local P2KEYS = Dev.discover_keys(log, 2)

local RESTRICTION = 0xFF8839 -- wiki: Character Select restriction Timer
                             -- (mid-match this same byte is an attack-hit
                             -- flag -- only meaningful once on CSS)

local function snap()
  return {
    phase   = GamePhase.name(),
    p1cur   = memory.readbyte(0xFF8403),
    p2cur   = memory.readbyte(0xFF8803),
    restrict= memory.readbyte(RESTRICTION),
    p1act   = memory.readbyte(MemoryMap.CharSelect.P1_CHAR_ACTIVE),
    p2act   = memory.readbyte(MemoryMap.CharSelect.P2_CHAR_ACTIVE),
    p1id    = memory.readbyte(MemoryMap.P1_BASE + MemoryMap.Player.CHAR_ID),
    p2id    = memory.readbyte(MemoryMap.P2_BASE + MemoryMap.Player.CHAR_ID),
  }
end

local function fmt(s)
  return string.format(
    "phase=%-11s P1cur=%02X P2cur=%02X restrict=%02X act=%02X/%02X id=%02X/%02X",
    s.phase, s.p1cur, s.p2cur, s.restrict, s.p1act, s.p2act, s.p1id, s.p2id)
end

-- stage: trigger -> watch (log every change through the transition and
-- 120 frames beyond settle) -> press (clean LP edges on both pads) -> done
local stage, sframe = "trigger", 0
local prev, settled_at = nil, nil
local presses, landed = 0, 0

emu.registerafter(function()
  run.frame = run.frame + 1
  sframe = sframe + 1

  if stage == "trigger" then
    if sframe == 1 then
      log("# forcing return to character select")
      memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    end
    Dev.release_all()
    if sframe > 5 then stage, sframe = "watch", 0 end
    return
  end

  -- Log EVERY change of the snapshot, straight through the transition, so
  -- any cursor jump appears with its exact frame and surrounding state.
  local s = snap()
  local line = fmt(s)
  if line ~= prev then
    log(string.format("#   f%-5d %s", sframe, line))
    prev = line
  end

  if stage == "watch" then
    Dev.release_all()
    if not settled_at and GamePhase.on_css() and s.p1cur ~= 0 then
      settled_at = sframe
      log(string.format("# cursor nonzero on CSS at f%d; watching 120 more frames untouched", sframe))
    end
    if settled_at and sframe >= settled_at + 120 then
      log(string.format("# starting LP presses (P1 key=%s, P2 key=%s)",
          tostring(KEYS.lp), tostring(P2KEYS.lp)))
      stage, sframe = "press", 0
    elseif sframe > 900 then
      Dev.check(run, false, "reached CSS with a nonzero cursor")
      Dev.finish(run); emu.registerafter(nil)
    end
    return
  end

  if stage == "press" then
    -- 2 frames down, 28 up: unmistakable edges, slower than any human mash.
    local pressing = (sframe % 30) < 2
    local set = {}
    if pressing then
      if KEYS.lp   then set[KEYS.lp]   = true end
      if P2KEYS.lp then set[P2KEYS.lp] = true end
      presses = presses + 1
    end
    pcall(joypad.set, set)

    -- Read back what the emulator thinks is held, one source of truth for
    -- "did the press land at all".
    if pressing then
      local ok, held = pcall(joypad.get, 1)
      if ok and type(held) == "table" and KEYS.lp and held[KEYS.lp] then
        landed = landed + 1
      end
    end

    if GamePhase.in_match(1) then
      log(string.format("# match started at press-frame %d", sframe))
      stage, sframe = "done", 0
    elseif sframe > 600 then
      log("# 600 frames of LP edges, still not in a match")
      stage, sframe = "done", 0
    end
    return
  end

  if stage == "done" then
    Dev.release_all()
    local f = snap()
    log("# final: " .. fmt(f))
    Dev.check(run, landed > 0,
      string.format("LP press visible in joypad.get read-back (%d/%d frames)", landed, presses))
    Dev.check(run, f.restrict == 0, "restriction timer FF8839 reached zero")
    Dev.check(run, GamePhase.in_match(1) or f.p1act ~= 0,
      "confirm had a visible effect (match started or char-active set)")
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
