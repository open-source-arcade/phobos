--[[
  Guards scripts/state/css-grid.lua -- the learned character-select grid.

  The properties worth pinning: routes only ever use KNOWN edges (an
  unconnected target must yield nil, not a guess), learning distinguishes
  new/confirmed/changed edges, and a save/load round-trip is lossless.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local Grid = require("scripts.state.css-grid")

local TMP = os.tmpname()

local function fresh()
  os.remove(TMP)
  return Grid.load(TMP)
end

H.test("css-grid: starts empty when no file exists, routes nothing", function()
  local g = fresh()
  eq(g:edge_count(), 0)
  eq(g:route(0x01, 0x0D), nil, "no known edges, so no route -- never a guess")
  eq(g:unexplored(0x01), "right", "exploration order is deterministic")
end)

H.test("css-grid: learn returns new/confirmed/changed correctly", function()
  local g = fresh()
  eq(g:learn(0x01, "right", 0x03), "new")
  eq(g:learn(0x01, "right", 0x03), nil, "confirming a known edge is not a change")
  eq(g:learn(0x01, "right", 0x05), "changed", "an overwrite must be loud -- grid instability")
  eq(g.edges[0x01].right, 0x05)
end)

H.test("css-grid: BFS routes shortest over known edges only", function()
  local g = fresh()
  -- 01 -> 03 -> 00 -> 0C, plus a direct-but-different edge 01+down -> 0C.
  g:learn(0x01, "right", 0x03)
  g:learn(0x03, "right", 0x00)
  g:learn(0x00, "right", 0x0C)
  g:learn(0x01, "down", 0x0C)
  local r = g:route(0x01, 0x0C)
  eq(#r, 1, "must prefer the 1-step route")
  eq(r[1], "down")
  eq(#g:route(0x01, 0x01), 0, "already there = empty route")
  eq(g:route(0x0C, 0x01), nil, "edges are directed; no reverse route invented")
end)

H.test("css-grid: unexplored exhausts in direction order then nil", function()
  local g = fresh()
  g:learn(0x06, "right", 0x00)
  eq(g:unexplored(0x06), "down")
  g:learn(0x06, "down", 0x08)
  g:learn(0x06, "left", 0x01)
  eq(g:unexplored(0x06), "up")
  g:learn(0x06, "up", 0x03)
  eq(g:unexplored(0x06), nil)
end)

H.test("css-grid: save/load round-trips losslessly and saves are no-ops when clean", function()
  local g = fresh()
  g:learn(0x01, "right", 0x03)
  g:learn(0x01, "down", 0x06)
  g:learn(0x0E, "up", 0x02)
  ok(g:save(), "dirty grid saves")
  ok(not g:save(), "clean grid does not rewrite the file")

  local g2 = Grid.load(TMP)
  eq(g2:edge_count(), 3)
  eq(g2.edges[0x01].right, 0x03)
  eq(g2.edges[0x01].down, 0x06)
  eq(g2.edges[0x0E].up, 0x02)
  eq(table.concat(g2:route(0x01, 0x06)), "down")
  os.remove(TMP)
end)

H.test("css-grid: exploration skips a direction after MISS_LIMIT misses", function()
  local g = fresh()
  g:learn(0x0B, "right", 0x09)
  eq(g:unexplored(0x0B), "down")
  eq(g:note_miss(0x0B, "down"), 1)
  eq(g:unexplored(0x0B), "down", "one miss could be a dropped input -- retry once")
  eq(g:note_miss(0x0B, "down"), 2)
  eq(g:unexplored(0x0B), "left", "two misses = stop offering it this session")
end)

H.test("css-grid: misses are session-only, never persisted", function()
  local g = fresh()
  g:learn(0x0B, "right", 0x09)
  g:note_miss(0x0B, "down"); g:note_miss(0x0B, "down")
  eq(g:unexplored(0x0B), "left")
  g:save()
  local g2 = Grid.load(TMP)
  eq(g2:unexplored(0x0B), "down", "a fresh session must retry what an old one missed")
  os.remove(TMP)
end)

H.test("css-grid: load_default serves the committed ROM map, save is a no-op", function()
  local g = Grid.load_default()
  eq(g:edge_count(), 64, "16 slots x 4 directions, the full ROM table")
  eq(g.edges[0x0B].down, 0x0B, "the ROM's self-loop encoding survives the load")
  eq(table.concat(g:route(0x01, 0x03)), "right")
  g:learn(0x00, "right", 0x01)  -- divergence: dirty, but nowhere to write
  eq(g:save(), false, "no path -- runtime learning must never write the module")
  -- and the shared module table must not see the mutation
  local fresh = Grid.load_default()
  eq(fresh.edges[0x00].right, 0x0C, "edges are deep-copied per instance")
end)
