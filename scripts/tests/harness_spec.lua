--[[
  Guards scripts/dev/harness.lua.

  The assertions worth pinning are the ones whose absence produced wrong results
  today: character identification (a hand-written id table had Demitri and
  Morrigan swapped) and move detection (a breakpoint hit count cannot tell you
  whether a move actually came out).
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local MemoryMap = require("scripts.state.memory-map")

-- `memory` is a shared global and EVERY spec is required before ANY test body
-- runs, so require-time stubbing cannot work in either direction: whatever is
-- assigned last wins for everyone. Setting it here clobbered
-- utilities_character_spec's reads, and another spec replacing the whole table
-- deleted the readdword this one needs.
--
-- So install per test instead. Each test body calls stub(), which rebuilds the
-- accessors over fresh tables -- no ordering dependency, and nothing leaks to
-- another spec.
local bytes, words, dwords

local function stub()
  bytes, words, dwords = {}, {}, {}
  memory = memory or {}
  memory.readbyte  = function(a) return bytes[a] or 0 end
  memory.readword  = function(a) return words[a] or 0 end
  memory.readdword = function(a) return dwords[a] or 0 end
end

local Dev = require("scripts.dev.harness")

local function set_char(player, id)
  local base = player == 2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
  bytes[base + MemoryMap.Player.CHAR_ID] = id
end

H.test("dev-harness: resolves characters via the authoritative id table", function()
  stub()
  -- 0x01 is Demitri and 0x05 is Morrigan. A hand-written table used today had
  -- these two swapped, which is why a whole run measured the wrong character.
  set_char(1, 0x01)
  set_char(2, 0x05)
  eq(Dev.character(1), "Demitri")
  eq(Dev.character(2), "Morrigan")
end)

H.test("dev-harness: maps characters to the annotation/catalogue code", function()
  stub()
  set_char(1, 0x05)
  eq(Dev.code(1), "MO", "codes must match the breakpoint catalogue's prefixes")
  set_char(1, 0x01)
  eq(Dev.code(1), "DE")
end)

H.test("dev-harness: every known character name has a code", function()
  stub()
  -- A name without a code silently drops that character out of any
  -- catalogue-filtered harness.
  for id = 0x00, 0x0F do
    set_char(1, id)
    local name = Dev.character(1)
    if name and name ~= "Random Select" then
      ok(Dev.CODE_FOR[name] ~= nil, "no code for character: " .. tostring(name))
    end
  end
end)

H.test("dev-harness: is_character accepts either a name or a code", function()
  stub()
  set_char(1, 0x05)
  ok(Dev.is_character(1, "Morrigan"))
  ok(Dev.is_character(1, "MO"))
  ok(not Dev.is_character(1, "Demitri"))
  ok(not Dev.is_character(1, "DE"))
end)

H.test("dev-harness: require_character fails on the wrong character and says so", function()
  stub()
  set_char(1, 0x01)                      -- Demitri
  local msgs = {}
  local logged = function(s) msgs[#msgs + 1] = s end
  eq(Dev.require_character(logged, 1, "Morrigan"), false)
  ok(#msgs > 0)
  ok(string.find(msgs[1], "Demitri", 1, true) ~= nil, "must name what WAS loaded")
  ok(string.find(msgs[1], "Morrigan", 1, true) ~= nil, "must name what was expected")
end)

H.test("dev-harness: require_character passes on a match", function()
  stub()
  set_char(1, 0x05)
  eq(Dev.require_character(function() end, 1, "MO"), true)
end)

H.test("dev-harness: in_match follows the animation pointer into ROM range", function()
  stub()
  local p = MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR
  dwords[p] = 0x0012C362                 -- a real captured anim pointer
  ok(Dev.in_match(1))
  dwords[p] = 0x00000000                 -- menu / not playing
  ok(not Dev.in_match(1))
end)

H.test("dev-harness: move watch counts special ENTRIES, not frames held", function()
  stub()
  local sub = MemoryMap.P1_BASE + MemoryMap.Player.ACTION_SUB_STATE
  local w = Dev.new_move_watch(1)
  bytes[sub] = 0x00; Dev.move_watch_tick(w)
  bytes[sub] = Dev.SPECIAL
  Dev.move_watch_tick(w); Dev.move_watch_tick(w); Dev.move_watch_tick(w)
  bytes[sub] = 0x00; Dev.move_watch_tick(w)
  bytes[sub] = Dev.SPECIAL; Dev.move_watch_tick(w)
  eq(w.entries, 2, "two separate activations")
  eq(w.frames, 4, "four frames spent in the special state")
end)

H.test("dev-harness: a dead input program yields zero specials", function()
  stub()
  -- The exact signature of today's failed runs: the harness ran, but nothing
  -- ever came out. This must be distinguishable from a real activation.
  local sub = MemoryMap.P1_BASE + MemoryMap.Player.ACTION_SUB_STATE
  local w = Dev.new_move_watch(1)
  bytes[sub] = 0x00
  for _ = 1, 60 do Dev.move_watch_tick(w) end
  eq(w.entries, 0)
  ok(string.find(Dev.move_watch_summary(w), "specials=0", 1, true) ~= nil)
end)

H.test("dev-harness: driver advances through its program and loops", function()
  stub()
  local presses = {}
  joypad = {set = function(t) presses[#presses + 1] = t end}
  local d = Dev.new_driver({down = "P1 Down", right = "P1 Right", lp = "P1 Weak Punch"},
                           Dev.PROGRAMS.qcf_punch)
  for _ = 1, 200 do Dev.drive(d) end     -- longer than one full cycle
  eq(#presses, 200)
  local pressed_something = false
  for _, p in ipairs(presses) do
    if next(p) ~= nil then pressed_something = true; break end
  end
  ok(pressed_something, "a qcf program must actually press keys")
end)

H.test("dev-harness: discover_keys degrades without throwing", function()
  stub()
  joypad = {get = function() error("no joypad") end, set = function() end}
  local msgs = {}
  local keys = Dev.discover_keys(function(s) msgs[#msgs + 1] = s end, 1)
  eq(next(keys), nil, "no keys resolved")
  ok(#msgs > 0, "must warn rather than silently press nothing")
end)

H.test("dev-harness: begin() aborts on a wrong character, writing SUMMARY + marker", function()
  stub()
  set_char(1, 0x01)                       -- Demitri
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local lines = {}
  local realopen = io.open
  io.open = function() return {write = function(_, s) lines[#lines+1] = s end,
                               flush = function() end} end
  local run = Dev.begin{log = "x.log", marker = "T_DONE",
                        require = {character = {[1] = "MO"}}}
  io.open = realopen
  eq(run, nil, "must abort rather than return a run")
  local blob = table.concat(lines, "")
  -- lemalta polls for the marker then parses SUMMARY; without both it waits out
  -- the entire timeout and reports nothing useful.
  ok(string.find(blob, "SUMMARY: 0 passed, 1 failed", 1, true) ~= nil,
     "must emit a parseable SUMMARY")
  ok(string.find(blob, "T_DONE", 1, true) ~= nil, "must emit the marker")
  ok(string.find(blob, "Demitri", 1, true) ~= nil, "must say what was actually loaded")
end)

H.test("dev-harness: begin() aborts when not in a match", function()
  stub()
  set_char(1, 0x05)                       -- right character...
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0  -- ...but on a menu
  local lines = {}
  local realopen = io.open
  io.open = function() return {write = function(_, s) lines[#lines+1] = s end,
                               flush = function() end} end
  local run = Dev.begin{log = "x.log", marker = "T_DONE",
                        require = {character = {[1] = "MO"}, in_match = true}}
  io.open = realopen
  eq(run, nil)
  ok(string.find(table.concat(lines, ""), "not in a live match", 1, true) ~= nil)
end)

H.test("dev-harness: begin() proceeds when preconditions hold, and check/finish tally", function()
  stub()
  set_char(1, 0x05)
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local lines = {}
  local realopen = io.open
  io.open = function() return {write = function(_, s) lines[#lines+1] = s end,
                               flush = function() end} end
  local run = Dev.begin{log = "x.log", marker = "T_DONE",
                        require = {character = {[1] = "Morrigan"}, in_match = true}}
  ok(run ~= nil, "preconditions hold, so the run proceeds")
  Dev.check(run, true, "a passing check")
  Dev.check(run, false, "a failing check")
  Dev.finish(run)
  io.open = realopen
  ok(string.find(table.concat(lines, ""), "SUMMARY: 1 passed, 1 failed", 1, true) ~= nil)
end)

H.test("dev-harness: discover_keys never hands one player another player's pad", function()
  stub()
  -- FBNeo names look exactly like this. The old tag match was case-sensitive
  -- ("p2" vs "P2 Weak Punch"), so it always missed and the fallback handed P2
  -- the alphabetically-first key -- P1's. Every "P2 confirm" press on the
  -- character-select screen actually landed on P1's pad.
  local pad = {
    ["P1 Weak Punch"] = false, ["P1 Strong Punch"] = false, ["P1 Right"] = false,
    ["P2 Weak Punch"] = false, ["P2 Strong Punch"] = false, ["P2 Right"] = false,
  }
  local realjoy = rawget(_G, "joypad")
  joypad = {get = function() return pad end}
  local k1 = Dev.discover_keys(nil, 1)
  local k2 = Dev.discover_keys(nil, 2)
  joypad = realjoy
  eq(k1.lp, "P1 Weak Punch")
  eq(k2.lp, "P2 Weak Punch", "P2 must get P2's key, not fall back to P1's")
  eq(k2.right, "P2 Right")
end)

H.test("dev-harness: discover_keys falls back only to untagged key names", function()
  stub()
  -- Single-player naming scheme: no tag anywhere. The fallback may serve
  -- these to either player. But it must never serve a key tagged for a
  -- DIFFERENT player -- missing is safer than cross-wired.
  local pad = {["Weak Punch"] = false, ["Right"] = false}
  local realjoy = rawget(_G, "joypad")
  joypad = {get = function() return pad end}
  local k2 = Dev.discover_keys(nil, 2)
  joypad = realjoy
  eq(k2.lp, "Weak Punch")
  eq(k2.right, "Right")
end)

H.test("dev-harness: begin(streams=true) opens an ndjson channel finish closes", function()
  stub()
  set_char(1, 0x05)
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local files = {}
  local realopen = io.open
  io.open = function(name)
    files[name] = files[name] or {}
    local sink = files[name]
    return {write = function(_, s) sink[#sink + 1] = s end,
            flush = function() end, close = function() sink.closed = true end}
  end
  local run = Dev.begin{log = "x.log", marker = "T_DONE", streams = true,
                        run_id = "spec-run", require = {in_match = true}}
  ok(run ~= nil and run.streams ~= nil, "streams channel created")
  run.frame = 41
  run.streams:emit("css.move", {from = 1, dir = "down", to = 6})
  Dev.finish(run)
  io.open = realopen
  local stream = table.concat(files["x.ndjson"] or {})
  eq(stream, '{"f":41,"run":"spec-run","t":"css.move","d":{"dir":"down","from":1,"to":6}}\n')
  ok(files["x.ndjson"].closed, "finish() closes the stream")
end)
