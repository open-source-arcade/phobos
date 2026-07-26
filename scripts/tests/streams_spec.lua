--[[
  Guards scripts/dev/streams.lua -- the tagged NDJSON observation channel.

  Worth pinning: the wire format is exact and deterministic (reducers and
  jq parse it; sorted keys mean identical records serialize identically),
  frames come from the caller's clock, and an unopenable destination
  degrades to a warning + no-op rather than killing the run it observes.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local Streams = require("scripts.dev.streams")

local TMP = os.tmpname()

local function read_lines()
  local lines = {}
  for line in io.lines(TMP) do lines[#lines + 1] = line end
  return lines
end

H.test("streams: encoder covers the payload shapes observation records use", function()
  local e = Streams.encode
  eq(e(nil), "null")
  eq(e(true), "true")
  eq(e(0x0B), "11")
  eq(e(1.5), "1.5")
  eq(e(0/0), "null", "NaN must not produce unparseable JSON")
  eq(e('he said "no"\n'), '"he said \\"no\\"\\n"')
  eq(e({1, 2, 3}), "[1,2,3]")
  eq(e({b = 1, a = 2}), '{"a":2,"b":1}', "keys sorted: identical records serialize identically")
  eq(e({from = 0x0B, dir = "down", moved = false}), '{"dir":"down","from":11,"moved":false}')
  eq(e({}), "[]", "empty table is the empty array")
end)

H.test("streams: emit writes one exact NDJSON line per record", function()
  os.remove(TMP)
  local frame = 0
  local s = Streams.open{path = TMP, run_id = "spec-run",
                         frame_fn = function() return frame end}
  frame = 12
  ok(s:emit("css.move", {from = 0x01, dir = "down", to = 0x06}))
  frame = 27
  ok(s:emit("ram.ff8839", {value = 0}))
  s:close()

  local lines = read_lines()
  eq(#lines, 2)
  eq(lines[1], '{"f":12,"run":"spec-run","t":"css.move","d":{"dir":"down","from":1,"to":6}}')
  eq(lines[2], '{"f":27,"run":"spec-run","t":"ram.ff8839","d":{"value":0}}')
  eq(s.emitted, 2)
end)

H.test("streams: appends across opens -- one run resumes into the same file", function()
  os.remove(TMP)
  local a = Streams.open{path = TMP, run_id = "r1"}
  a:emit("x", 1); a:close()
  local b = Streams.open{path = TMP, run_id = "r1"}
  b:emit("x", 2); b:close()
  eq(#read_lines(), 2, "append mode: the second open must not truncate the first")
  os.remove(TMP)
end)

H.test("streams: unopenable path warns once and drops emits without erroring", function()
  local warned = {}
  local realprint = print
  print = function(m) warned[#warned + 1] = m end
  local s = Streams.open{path = "/nonexistent-dir/x.ndjson", run_id = "r"}
  print = realprint
  ok(#warned == 1 and warned[1]:find("WARNING streams", 1, true),
     "must warn exactly once at open")
  eq(s:emit("t", {}), false, "emits report the drop rather than erroring")
  eq(s.emitted, 0)
end)

H.test("streams: stdout destination prints demuxable STREAM lines", function()
  local out = {}
  local realprint = print
  print = function(m) out[#out + 1] = m end
  local s = Streams.open{path = "stdout", run_id = "r", frame_fn = function() return 3 end}
  s:emit("hitbox", {x = 1})
  print = realprint
  eq(#out, 1)
  eq(out[1], 'STREAM {"f":3,"run":"r","t":"hitbox","d":{"x":1}}')
end)
