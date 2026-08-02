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
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_cursor_watch.lua \
      --log css_cursor_watch.log --marker CSS_WATCH_DONE --timeout 260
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
