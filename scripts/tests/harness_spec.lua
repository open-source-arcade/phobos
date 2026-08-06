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

--[[ qcf_program is the input side of the button-strength question.

  verify_strength_allocation.lua compares qcf+LP against qcf+HP and attributes
  any difference in INCOMING_MOVE_STRENGTH to the BUTTON. That attribution only
  holds if the four motion steps are byte-identical between the two programs
  and only the final button differs -- so pin exactly that here, offline, where
  it is cheap. A drift that varied the motion too would still produce a
  plausible-looking probe log.
]]
H.test("dev-harness: qcf_program varies only the button, never the motion", function()
  local lp, hp = Dev.qcf_program("lp"), Dev.qcf_program("hp")
  eq(#lp, #hp)
  for i = 1, #lp do
    eq(lp[i][1], hp[i][1])                     -- same step lengths
    eq(#lp[i][2], #hp[i][2])                   -- same number of roles
  end
  -- The motion steps are identical...
  for i = 1, 3 do
    for j = 1, #lp[i][2] do eq(lp[i][2][j], hp[i][2][j]) end
  end
  -- ...and the button step differs in exactly the last role.
  local blp, bhp = lp[4][2], hp[4][2]
  eq(blp[1], "right"); eq(bhp[1], "right")
  eq(blp[2], "lp");    eq(bhp[2], "hp")
  -- The shipped program is this factory, not a second copy that can drift.
  eq(#Dev.PROGRAMS.qcf_punch, #lp)
  eq(Dev.PROGRAMS.qcf_punch[4][2][2], "lp")
end)

H.test("dev-harness: qcf_program refuses a role that would press nothing", function()
  -- A bad role is silently dropped by Dev.drive, so the run presses no button
  -- at all and reads exactly like "the special never came out". Fail loudly.
  ok(not pcall(Dev.qcf_program, "hp P1"))
  ok(not pcall(Dev.qcf_program, "punch"))
  ok(not pcall(Dev.qcf_program, nil))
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

--[[
  Savestate loading: the silent-wrong-data class.

  A sweep once produced a complete table of frame-advantage numbers for a
  character that was never loaded. Three things had to line up: the path
  resolved into a directory that existed but held no savestates, the load
  therefore did nothing, and nothing anywhere could report that -- begin()
  read pcall's status ("did it raise") rather than savestate.load's own
  result ("did it work"), and savestate.load does not raise. The run measured
  whoever was already on screen and reported it with confidence.

  These pin all three so that shape cannot come back silently.
]]

-- io.open serves two masters in these tests: Harness.logger's sink and
-- state_path's existence probe. The mode argument tells them apart -- "rb" is
-- a probe, anything else is the log.
local function stub_io(present)
  local lines, real = {}, io.open
  io.open = function(name, mode)
    if mode == "rb" then
      if present[name] then return {close = function() end} end
      return nil
    end
    return {write = function(_, s) lines[#lines + 1] = s end,
            flush = function() end, close = function() end}
  end
  return lines, function() io.open = real end
end

-- Installs a savestate.load returning whatever `ret` yields, plus the
-- emu.frameadvance that the post-load settle needs.
local function stub_load(ret)
  local seen = {}
  local realss, realemu = rawget(_G, "savestate"), rawget(_G, "emu")
  savestate = {load = function(p) seen[#seen + 1] = p; return ret() end}
  emu = {frameadvance = function() end}
  return seen, function() savestate = realss; emu = realemu end
end

H.test("dev-harness: state_path finds a state under a later root", function()
  local _, restore = stub_io{["../../phobos/dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  -- The first root -- fbneo-rr's dev-scripts/ -- is a real directory that
  -- simply holds no savestates. Walking into it and finding nothing must not
  -- end the search.
  eq(Dev.state_path("morrigan"),
     "../../phobos/dev-scripts/savestates/vsavj_p1_morrigan.fs")
  restore()
end)

H.test("dev-harness: state_path names every place it looked when a state is missing", function()
  local _, restore = stub_io{}
  local path, err = Dev.state_path("morrigan")
  restore()
  eq(path, nil, "a missing state must not resolve to a path")
  ok(string.find(err, "vsavj_p1_morrigan.fs", 1, true) ~= nil)
  ok(string.find(err, "../dev-scripts/savestates/", 1, true) ~= nil,
     "the error must list the candidates, so a wrong root is visible at a glance")
end)

--[[ The two-cwd rules.

  FBNeo runs a script with cwd = the script's own directory, but every callback
  (the frameskip tick stream, where per-rep reloads live) runs with cwd = the
  checkout root. Measured, not assumed: an offscreen probe io.open'd the same
  spellings in both contexts, and "../dev-scripts/savestates/" works only in
  the first while "dev-scripts/savestates/" works only in the second.

  These pin the consequences: both families are probed, resolution is never
  cached, and an explicit path that stops resolving falls back to its basename
  instead of failing -- which is what rescues the ~26 scripts that hardcode the
  script-dir-relative spelling.
]]
H.test("dev-harness: state_path finds a state under a checkout-root spelling", function()
  local _, restore = stub_io{["dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  eq(Dev.state_path("morrigan"), "dev-scripts/savestates/vsavj_p1_morrigan.fs")
  restore()
end)

--[[ Depth, which is the third thing that decides which spelling works.

  The roots used to be six literals, and every one of them assumed the script
  sat at `scripts/`. That held while every probe lived there. It stopped holding
  the moment probes moved to `scripts/probes/<subject>/`: FBNeo chdir()s to the
  SCRIPT'S OWN directory, so cwd went two levels deeper and every "../"-prefixed
  literal missed by exactly that much.

  The failure mode is the expensive one -- `savestate` is optional in
  `Dev.begin`, so a probe that cannot find its state does not crash, it measures
  whatever character happened to be loaded. That is the same bug the two-cwd
  note above describes, and it is why the roots are now GENERATED per depth
  rather than listed.
]]
-- RESTORE BEFORE ASSERTING, always. `eq` raises, so an assertion between the
-- stub and its restore leaks io.open into every spec that runs after this one:
-- writing these two the other way round turned 2 real failures into 20, in
-- three unrelated files (css-grid, streams, library). The failure count was
-- honest and the failure LIST was not.
H.test("dev-harness: state_path finds a state from a nested probe directory", function()
  -- cwd = scripts/probes/wakeup/ -- three levels below the checkout root.
  local _, restore = stub_io{["../../../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  local got = Dev.state_path("morrigan")
  restore()
  eq(got, "../../../dev-scripts/savestates/vsavj_p1_morrigan.fs")
end)

H.test("dev-harness: the app savestate library stays the LAST resort at every depth", function()
  -- Both are readable; the canonical store must win. The library is a separate
  -- system with a separate owner (the app writes there), so a depth-generated
  -- root list that happened to probe it first would silently start reading
  -- someone else's copies.
  local _, restore = stub_io{
    ["../../../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true,
    ["../../savestates/vsavj/savestates/vsavj_p1_morrigan.fs"] = true,
  }
  local got = Dev.state_path("morrigan")
  restore()
  eq(got, "../../../dev-scripts/savestates/vsavj_p1_morrigan.fs")
end)

H.test("dev-harness: state_path re-probes rather than caching a resolved path", function()
  local _, restore = stub_io{["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  eq(Dev.state_path("morrigan"), "../dev-scripts/savestates/vsavj_p1_morrigan.fs")
  restore()
  -- Same call, the other cwd. A cached answer would still name the first.
  local _, restore2 = stub_io{["dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  eq(Dev.state_path("morrigan"), "dev-scripts/savestates/vsavj_p1_morrigan.fs")
  restore2()
end)

H.test("dev-harness: an explicit path that no longer resolves falls back to its basename", function()
  -- Exactly the shape the probes hardcode, read from the wrong cwd.
  local _, restore = stub_io{["dev-scripts/savestates/vsavj_p1_demitri.fs"] = true}
  eq(Dev.state_path("../dev-scripts/savestates/vsavj_p1_demitri.fs"),
     "dev-scripts/savestates/vsavj_p1_demitri.fs")
  restore()
end)

H.test("dev-harness: VSAV_SAVESTATE_DIR is probed ahead of every built-in root", function()
  local realget = os.getenv
  os.getenv = function(n)
    if n == "VSAV_SAVESTATE_DIR" then return "/states" end
    return realget(n)
  end
  local _, restore = stub_io{["/states/vsavj_p1_morrigan.fs"] = true,
                             ["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  eq(Dev.state_path("morrigan"), "/states/vsavj_p1_morrigan.fs")
  restore()
  os.getenv = realget
end)

H.test("dev-harness: load_state reports a (false, err) load as failure", function()
  local _, restore_io = stub_io{["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  local _, restore_ss = stub_load(function() return false, "could not load 'x'" end)
  local path, err = Dev.load_state("morrigan")
  restore_ss(); restore_io()
  eq(path, nil, "a load that returned false is not a load")
  ok(string.find(err, "could not load 'x'", 1, true) ~= nil,
     "and the underlying reason must survive, not be replaced by a generic one")
end)

H.test("dev-harness: load_state accepts a build that returns nothing", function()
  -- Builds predating the (ok, err) return give back no values. That is "cannot
  -- tell us", not "failed" -- reporting it as failure would break every probe
  -- on an older emulator.
  local _, restore_io = stub_io{["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  local seen, restore_ss = stub_load(function() return end)
  local path = Dev.load_state("morrigan")
  restore_ss(); restore_io()
  eq(path, "../dev-scripts/savestates/vsavj_p1_morrigan.fs")
  eq(#seen, 1, "and it must actually have attempted the load")
end)

H.test("dev-harness: begin() aborts when the savestate cannot be found at all", function()
  stub()
  set_char(1, 0x01)
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local lines, restore_io = stub_io{}
  local seen, restore_ss = stub_load(function() return true end)
  local run = Dev.begin{log = "x.log", marker = "T_DONE", savestate = "morrigan"}
  restore_ss(); restore_io()
  eq(run, nil, "an unfindable savestate must abort the run")
  eq(#seen, 0, "and must not attempt the load at all")
  ok(string.find(table.concat(lines, ""), "SUMMARY: 0 passed", 1, true) ~= nil)
end)

H.test("dev-harness: begin() treats a (false, err) load as failure, not success", function()
  stub()
  set_char(1, 0x05)
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local lines, restore_io = stub_io{["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  -- This is the exact regression. savestate.load RETURNS the failure; it does
  -- not raise. pcall therefore succeeds, and reading only pcall's status --
  -- which begin() used to do -- calls a load that did nothing a success.
  local _, restore_ss = stub_load(function() return false, "could not load 'x'" end)
  local run = Dev.begin{log = "x.log", marker = "T_DONE", savestate = "morrigan"}
  restore_ss(); restore_io()
  eq(run, nil, "a failed load must abort, not proceed to measure the wrong state")
  ok(string.find(table.concat(lines, ""), "could not load", 1, true) ~= nil,
     "the underlying error must reach the log")
end)

H.test("dev-harness: begin() accepts a load from a build that returns nothing", function()
  stub()
  set_char(1, 0x05)
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local _, restore_io = stub_io{["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  -- Builds predating the (ok, err) return give back no values. nil means "this
  -- build cannot say", which must not be reported as a failed load.
  local _, restore_ss = stub_load(function() return end)
  local run = Dev.begin{log = "x.log", marker = "T_DONE", savestate = "morrigan"}
  restore_ss(); restore_io()
  ok(run ~= nil, "no news from an old build is not bad news")
end)

H.test("dev-harness: begin() derives the character precondition from the state filename", function()
  stub()
  -- The load "succeeds" but the game still has Demitri -- the precise shape of
  -- the incident: a state that did not land, on a rig nobody checked. The
  -- caller named no require.character, exactly as the sweep scripts do.
  set_char(1, 0x01)
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local lines, restore_io = stub_io{["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  local _, restore_ss = stub_load(function() return true end)
  local run = Dev.begin{log = "x.log", marker = "T_DONE", savestate = "morrigan"}
  restore_ss(); restore_io()
  eq(run, nil, "naming morrigan.fs must be enough to catch Demitri being loaded")
  local blob = table.concat(lines, "")
  ok(string.find(blob, "P1 is Demitri, expected Morrigan", 1, true) ~= nil,
     "and must say who was actually there")
end)

H.test("dev-harness: an explicit require.character still wins over the filename", function()
  stub()
  set_char(1, 0x01)                       -- Demitri, and the caller says so
  dwords[MemoryMap.P1_BASE + MemoryMap.Player.ANIM_FRAME_PTR] = 0x0012C362
  local _, restore_io = stub_io{["../dev-scripts/savestates/vsavj_p1_morrigan.fs"] = true}
  local _, restore_ss = stub_load(function() return true end)
  -- A state whose filename disagrees with a deliberate expectation is a real
  -- use (states get re-saved); the caller's stated intent must not be
  -- overridden by a guess from the name.
  local run = Dev.begin{log = "x.log", marker = "T_DONE", savestate = "morrigan",
                        require = {character = {[1] = "DE"}}}
  restore_ss(); restore_io()
  ok(run ~= nil, "the explicit precondition holds, so the run proceeds")
end)

--[[ THE WRITE SIDE.

  state_path solved reading; nothing solved writing, and all three savestate-
  PRODUCING probes were broken by that gap -- each hand-built a relative path,
  each resolved to a directory that stopped existing when the probes moved into
  scripts/probes/<subject>/, and each then wrote
  `Dev.check(run, pcall(savestate.save, path), "saved ...")`.

  That check cannot fail twice over: pcall's first return is "did it raise" and
  savestate.save never raises, and its binding discards BurnStateSave's return
  value, so a save into a directory that does not exist reports success. The
  fixture make_pointblank_savestate.lua exists to produce has never existed.

  These pin the three pieces of the replacement: find the directory, refuse a
  path that would leave it, and JUDGE THE FILE rather than the call.
]]

-- A real sandbox, not a stub: verify_state_file's whole job is reading bytes
-- back off the disk, and a stubbed io.open would be testing the stub.
local FSROOT = "/tmp/harness_spec_" .. tostring(os.time()) .. "_" .. tostring(math.random(1e6))
local fs_n = 0
local function fs_sandbox()
  fs_n = fs_n + 1
  local dir = FSROOT .. "/t" .. fs_n
  os.execute("rm -rf '" .. dir .. "'")
  os.execute("mkdir -p '" .. dir .. "/savestates'")
  return dir
end
local function write_bytes(path, content)
  local f = assert(io.open(path, "wb")); f:write(content); f:close()
end

H.test("dev-harness: library_dir finds dev-scripts by its manifest, at depth", function()
  -- cwd = scripts/probes/css/, three levels down. The marker is the committed
  -- manifest, so it cannot drift away from the directory it marks.
  local _, restore = stub_io{["../../../dev-scripts/savestate-library.json"] = true}
  local got = Dev.library_dir()
  restore()
  eq(got, "../../../dev-scripts")
end)

H.test("dev-harness: library_dir returns nil rather than a guess when there is no manifest", function()
  local _, restore = stub_io{}
  local got = Dev.library_dir()
  restore()
  eq(got, nil, "an unresolved root must not become a path that io.open then "
              .. "reports as a merely-missing file")
end)

H.test("dev-harness: VSAV_LIBRARY_DIR overrides the probe", function()
  local realget = os.getenv
  os.getenv = function(n)
    if n == "VSAV_LIBRARY_DIR" then return "/elsewhere/dev-scripts/" end
    return realget(n)
  end
  local _, restore = stub_io{["dev-scripts/savestate-library.json"] = true}
  local got = Dev.library_dir()
  restore()
  os.getenv = realget
  eq(got, "/elsewhere/dev-scripts", "and the trailing slash is normalised away")
end)

H.test("dev-harness: save_path composes the canonical store, and only that", function()
  local _, restore = stub_io{["dev-scripts/savestate-library.json"] = true}
  local got = Dev.save_path("vsavj_p1_demitri_pointblank.fs")
  restore()
  eq(got, "dev-scripts/savestates/vsavj_p1_demitri_pointblank.fs")
end)

H.test("dev-harness: save_path refuses a name that would leave the store", function()
  -- A save that lands somewhere other than the canonical store is worse than
  -- one that did not happen: it is found later and trusted.
  local _, restore = stub_io{["dev-scripts/savestate-library.json"] = true}
  local a = Dev.save_path("../x.fs")
  local b = Dev.save_path("sub/x.fs")
  restore()
  eq(a, nil, "a climbing name is refused")
  eq(b, nil, "so is a nested one")
end)

H.test("dev-harness: save_path says the root is missing rather than building one", function()
  local _, restore = stub_io{}
  local path, err = Dev.save_path("x.fs")
  restore()
  eq(path, nil)
  ok(tostring(err):find("savestate-library.json", 1, true) ~= nil,
     "and names the marker it could not find, so the fix is obvious")
end)

H.test("dev-harness: verify_state_file accepts only a real BurnStateSave file", function()
  local dir = fs_sandbox()
  write_bytes(dir .. "/good.fs", "FB1 " .. string.rep("\0", 200))
  write_bytes(dir .. "/wrong.fs", "ZZZZ" .. string.rep("\0", 200))
  write_bytes(dir .. "/tiny.fs", "FB1 " .. "xy")

  ok(Dev.verify_state_file(dir .. "/good.fs"), "FB1 header and a real size")
  eq(Dev.verify_state_file(dir .. "/wrong.fs"), false,
     "a file that is not a savestate must not pass for one")
  eq(Dev.verify_state_file(dir .. "/tiny.fs"), false,
     "a truncated write has the right first four bytes and nothing else")
  eq(Dev.verify_state_file(dir .. "/absent.fs"), false)
end)

H.test("dev-harness: save_state_file FAILS on the save that reports success and writes nothing", function()
  -- THE ACTUAL BUG, as an assertion. savestate.save's binding returns 0
  -- whatever happened and never raises, so this stub -- which does nothing at
  -- all -- is a faithful model of a save into a directory that is not there.
  -- The old probes read pcall's status and called this a pass.
  local dir = fs_sandbox()
  local real = rawget(_G, "savestate")
  savestate = { save = function() return 0 end }
  local okSave, why = Dev.save_state_file(dir .. "/savestates/never.fs")
  savestate = real
  eq(okSave, false, "a write that did not happen must not report success")
  ok(tostring(why):find("no file at", 1, true) ~= nil)
end)

H.test("dev-harness: save_state_file passes when a real file lands", function()
  local dir = fs_sandbox()
  local real = rawget(_G, "savestate")
  savestate = { save = function(p) write_bytes(p, "FB1 " .. string.rep("\0", 300)) end }
  local okSave, detail = Dev.save_state_file(dir .. "/savestates/real.fs")
  savestate = real
  eq(okSave, true)
  ok(tostring(detail):find("FB1 header", 1, true) ~= nil)
end)

H.test("dev-harness: save_state_file clears the destination first, so a stale file cannot pass", function()
  -- There is no mtime in stock Lua 5.1, so freshness has to be ARRANGED. A
  -- stale blob from an earlier run reads exactly like a successful capture --
  -- capture_motion_savestate's header used to ask the reader to check the
  -- mtime by hand for precisely this reason.
  local dir = fs_sandbox()
  local path = dir .. "/savestates/stale.fs"
  write_bytes(path, "FB1 " .. string.rep("\0", 999))   -- last week's capture
  local real = rawget(_G, "savestate")
  savestate = { save = function() return 0 end }       -- and today's write fails
  local okSave = Dev.save_state_file(path)
  savestate = real
  eq(okSave, false, "the pre-existing file must not be mistaken for this run's work")
  local f = io.open(path, "rb")
  if f then f:close() end
  eq(f, nil, "and it is gone, so the absence is loud rather than silently stale")
end)

H.test("dev-harness: character_in_state reads the slugs that are actually on disk", function()
  eq(Dev.character_in_state("../dev-scripts/savestates/vsavj_p1_qbee.fs"), "Q-Bee")
  eq(Dev.character_in_state("vsavj_p1_leilei.fs"), "Lei-Lei")
  -- A variant suffix names the same character.
  eq(Dev.character_in_state("vsavj_p1_morrigan_midjump.fs"), "Morrigan")
  -- Anything off-convention derives nothing rather than guessing wrong.
  eq(Dev.character_in_state("hello.fs"), nil)
end)
