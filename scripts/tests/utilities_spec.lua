--[[
  util.copytable (deepcopy) -- the safety mechanism controller.lua's
  make_input_sequence relies on: MOVE_SEQUENCES is a module-level table of
  templates, copied on every lookup so a caller's in-place mutation (e.g.
  table.insert for delay/dash-cancel padding) can't corrupt the shared
  template for the next call.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local util = require("./scripts/utilities")

H.test("utilities: copytable deep-copies nested arrays (not just top level)", function()
  local template = { { "forward" }, { "down", "forward" } }
  local copy = util.copytable(template)

  ok(copy ~= template, "copy must be a different table, not the same reference")
  ok(copy[1] ~= template[1], "nested tables must also be distinct (deep, not shallow)")

  table.insert(copy, 1, {}) -- simulate delay-padding mutation
  copy[1][1] = "MUTATED"

  eq(#template, 2, "original length untouched by mutating the copy")
  eq(template[1][1], "forward", "original nested value untouched by mutating the copy")
end)

H.test("utilities: copytable output is independently mutable across repeated calls", function()
  local template = { { "back" }, {} }
  local first = util.copytable(template)
  table.insert(first, { "extra" })

  local second = util.copytable(template)
  eq(#second, 2, "a later copy is unaffected by a previous copy's mutation")
end)
