--[[
  Pins the CURRENT RxLua rx-delta behavior via the shared delta contract.
  rx-delta references a bare global `Rx` (FBNeo sets this up), so provide it.
]]

local H = require("harness")
local contract = require("delta_contract")

Rx = require("./scripts/rx-lua/rx") -- intentional global, mirrors FBNeo
local RxDelta = require("./scripts/rx-delta")

contract.run(H, "rx-delta", {
  producer = function() return Rx.ReplaySubject.create(100) end,
  push = function(p, tbl) p(tbl) end, -- Subjects are callable == onNext
  delta = function(p, key) return RxDelta.pluckDeltaSubject(p, key) end,
})
