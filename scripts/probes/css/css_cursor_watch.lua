--[[
  Watch the character-select cursor with NO input at all.

  css_make_savestate.lua assumed CHAR_SEL_CURSOR (P+0x003) is a settled
  "highlighted slot". It isn't: the log read slot 0x01 on one frame and 0x05 on
  the next with nothing pressed, so the navigation logic declared success
  without moving. css_map_probe did show the value responds to taps, but
  responding to input is not the same as being a stable cursor -- it could be
  animating, oscillating during the select-screen intro, or shared between
  players.

  So: reach CSS, press nothing, and record what these bytes actually do over
  time. Reported per time-bucket rather than as one blob, because the question
  is not just "what values" but "does it SETTLE, and when" -- a value that is
  noisy for 200 frames and steady afterwards needs a wait, not a different
  address.

  Deliberately measures only. No navigation is built on top until the reading
  is understood; guessing again would just be a faster way to be wrong.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_cursor_watch.lua \
      --log css_cursor_watch.log --marker CSS_WATCH_DONE --timeout 260

  Log lands at scripts/probes/css/css_cursor_watch.log.

  TWO Dev.checks at the end, plus one early-exit failure ("reached character
  select") if CSS never comes up within 600 frames. The non-vacuity check is
  the first one: P1_CURSOR must hold exactly ONE distinct value in the last
  bucket. A run that sampled nothing reports n=0 and fails, so "settled"
  cannot be confused with "never looked". The field that proves sampling
  happened at all is P1_CS_TIMER -- it is the only one expected to MOVE.

  EXPECT: SUMMARY: 2 passed, 0 failed, and this table over six 120-frame
  buckets ([n:vals] = n distinct values seen in that bucket):

    P1_CURSOR    changes=0     [1:01] x6
    P2_CURSOR    changes=0     [1:05] x6
    P1_CHAR_ID   changes=0     [1:01] x6
    P2_CHAR_ID   changes=0     [1:05] x6
    P1_CS_TIMER  changes=11    [2:1D,1E] [2:1B,1C] [2:19,1A] [2:17,18]
                               [2:15,16] [2:13,14]

  [MEASURED] dev-scripts/css_cursor_watch.log, 2026-07-26, P1=Demitri
  P2=Morrigan. That log predates the move of these probes out of dev-scripts/
  and is gitignored, so it may not be on your disk. CSS came up at frame 105.

  The cursor is COMPLETELY STABLE with nothing pressed: 0 changes across all
  720 frames, on both pads. Whatever css_make_savestate saw was not this
  address moving on its own -- css_transient.lua chased the rest of it.

  TWO DIFFERENT BYTES COUNT DOWN FROM 0x1E ON THIS SCREEN and confusing them
  costs a session:
    * CHARSELECT_TIMER (+0x26, sampled here as P1_CS_TIMER) is the SECONDS
      clock -- 11 decrements over 720 frames, so roughly one per 60 frames.
    * P1/P2_RESTRICTION_TIMER (0xFF8439 / 0xFF8839) is a 30-FRAME input
      lockout -- 0x1E to 0x00 in 30 frames, measured in css_confirm_probe.log
      (f99..f129). Selection inputs are ignored until it reaches zero
      (annotations: CHAR-SEL_InputValueAssesment 0x020A3E).

  FAIL LOOKS LIKE: P1_CURSOR with n>1 in the last bucket, which would mean the
  cursor really does move untouched and every navigation probe's settle logic
  is unsound; `changes` non-zero on either cursor or either CHAR_ID, same
  thing seen earlier; or P1_CS_TIMER with changes=0, which means the probe
  sampled a frozen machine and the four "stable" rows prove nothing.
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "character-select cursor: what does it do with no input?",
  log = "css_cursor_watch.log",
  marker = "CSS_WATCH_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local CUR = MemoryMap.Player.CHAR_SEL_CURSOR
local CID = MemoryMap.Player.CHAR_ID
local TMR = MemoryMap.Player.CHARSELECT_TIMER

local FIELDS = {
  {"P1_CURSOR", P1 + CUR}, {"P2_CURSOR", P2 + CUR},
  {"P1_CHAR_ID", P1 + CID}, {"P2_CHAR_ID", P2 + CID},
  {"P1_CS_TIMER", P1 + TMR},
}

local BUCKET = 120                 -- frames per reported bucket
local BUCKETS = 6
local buckets = {}
for i = 1, BUCKETS do
  buckets[i] = {}
  for _, f in ipairs(FIELDS) do buckets[i][f[1]] = {} end
end

local phase, pframe, bucket = "to_css", 0, 0
local changes = {}
for _, f in ipairs(FIELDS) do changes[f[1]] = 0 end
local last = {}

emu.registerafter(function()
  run.frame = run.frame + 1
  pframe = pframe + 1
  Dev.release_all()                -- nothing pressed, ever

  if phase == "to_css" then
    if pframe == 1 then
      log("# forcing return to character select; no input from here on")
      memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    end
    if pframe > 30 and GamePhase.on_css() then
      log(string.format("# on CSS at frame %d; watching %d fields for %d frames",
          run.frame, #FIELDS, BUCKET * BUCKETS))
      phase, pframe = "watch", 0
    elseif pframe > 600 then
      Dev.check(run, false, "reached character select")
      Dev.finish(run); emu.registerafter(nil)
    end
    return
  end

  if phase ~= "watch" then return end

  bucket = math.floor(pframe / BUCKET) + 1
  if bucket > BUCKETS then
    -- Report: distinct values per bucket, so settling is visible as the count
    -- dropping to 1 and staying there.
    for _, f in ipairs(FIELDS) do
      local line = {}
      for b = 1, BUCKETS do
        local vals = {}
        for v in pairs(buckets[b][f[1]]) do vals[#vals + 1] = v end
        table.sort(vals)
        local shown = {}
        for i = 1, math.min(#vals, 3) do shown[i] = string.format("%02X", vals[i]) end
        line[#line + 1] = string.format("[%d:%s%s]", #vals,
          table.concat(shown, ","), #vals > 3 and ".." or "")
      end
      log(string.format("#   %-12s changes=%-5d %s", f[1], changes[f[1]],
          table.concat(line, " ")))
    end
    log("#   (each bucket = " .. BUCKET .. " frames; [n:vals] = n distinct values)")

    local p1c = buckets[BUCKETS]["P1_CURSOR"]
    local n = 0
    for _ in pairs(p1c) do n = n + 1 end
    Dev.check(run, n == 1,
      "P1_CURSOR settles to a single value by the last bucket (n=" .. n .. ")")
    Dev.check(run, GamePhase.on_css(), "still on CSS throughout")
    Dev.finish(run)
    emu.registerafter(nil)
    return
  end

  for _, f in ipairs(FIELDS) do
    local v = memory.readbyte(f[2])
    buckets[bucket][f[1]][v] = true
    if last[f[1]] ~= nil and last[f[1]] ~= v then
      changes[f[1]] = changes[f[1]] + 1
    end
    last[f[1]] = v
  end
end)
