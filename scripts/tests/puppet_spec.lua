--[[
  Spec for scripts/dev/puppet.lua -- the LIVE half of Puppet, offline.

      lua scripts/tests/run.lua

  WHY A SPEC FOR A LIVE DRIVER. Puppet is four engine calls in the right order,
  and every way it can be wrong is invisible to `luac -p` and invisible in a
  probe log: a call in the wrong order, a getter read from the wrong namespace,
  a two-causes-of-false collapsed into one bool. Each of those produces a run
  that completes and reports numbers. Stubbing the four namespaces makes the
  ORDER and the MAPPING assertable without an emulator, so the live probe is
  left to test the only thing it can: what the machine actually does.

  STUBS ARE PER TEST AND RESTORED BEFORE ANY ASSERTION. The assert helpers
  raise, so a stub restored after an assertion leaks into every later spec --
  scrub_spec was caught by exactly that failure and it pointed at the wrong
  code twice. Hence `with_stubs`, which restores in the pcall's shadow and only
  then hands the recorded calls back to be judged.
]]

local H  = require("harness")
local Puppet = require("scripts.dev.puppet")

-- Install stub globals, run `body`, restore, and only then return what
-- happened. `body` must not assert.
local function with_stubs(stubs, body)
  local saved = {}
  for name, tbl in pairs(stubs) do
    saved[name] = _G[name]
    _G[name] = tbl
  end
  local ok, result = pcall(body)
  for name in pairs(stubs) do _G[name] = saved[name] end
  if not ok then error(result, 0) end
  return result
end

-- A complete, well-behaved set of namespaces, with a call log. `over` patches
-- individual fields so a test can break exactly one thing.
local function rig(over)
  over = over or {}
  local calls = {}
  local note = function(s) calls[#calls + 1] = s end
  local ring = over.ring or { { frame = 10 }, { frame = 11 }, { frame = 11 } }
  local loaded = over.loaded or { { frame = 10 }, { frame = 11 } }
  local g = {
    calls = calls,
    macro = {
      record_frames = function(n) note("macro.record_frames(" .. n .. ")") end,
      is_recording = function() return over.recording or false end,
      row_count    = function() return over.rows or 7 end,
      frame        = function() return 123 end,
      base_frame   = function() return 100 end,
      name         = function() return over.name or "take" end,
      record_limit = function() return over.limit or 60 end,
      has_anchor   = function() return over.anchor ~= false end,
      drives       = function(p) return (over.drives or { [0] = true, [1] = false })[p] end,
    },
    vsav = {
      recordreset   = function() note("vsav.recordreset") end,
      recordenabled = function(on) note("vsav.recordenabled(" .. tostring(on) .. ")") end,
      recordcount   = function() return over.ring_count or #ring end,
      recordget     = function(i) return ring[i] end,
      recordsave    = function() note("vsav.recordsave"); return over.save_ok ~= false end,
      recordload    = function() note("vsav.recordload"); return over.load_ok ~= false end,
      loadedcount   = function() return #loaded end,
      loadedget     = function(i) return loaded[i] end,
    },
    emu = { frame_confirmed = function() return 200 end },
  }
  for k, v in pairs(over.patch or {}) do
    for f, fn in pairs(v) do g[k][f] = fn end
  end
  return g
end

-- --------------------------------------------------------------- capability

H.test("puppet: a missing binding is named, not reported as 'unavailable'", function()
  local g = rig()
  local r = with_stubs({ macro = {}, vsav = g.vsav, emu = g.emu },
    function() local a, b = Puppet.available(); return { a, b } end)
  H.assert.eq(r[1], false, "a build without macro.record_frames is unavailable")
  H.assert.ok(r[2]:find("macro.record_frames", 1, true),
    "and the message names the missing function, not just 'unavailable'")

  local r2 = with_stubs({ macro = g.macro, vsav = { recordreset = function() end },
                          emu = g.emu },
    function() local a, b = Puppet.available(); return { a, b } end)
  H.assert.eq(r2[1], false, "a half-bound vsav namespace is unavailable too")
  H.assert.ok(r2[2]:find("vsav.recordenabled", 1, true),
    "naming the FIRST missing one, so the fix is one rebuild rather than four")

  local r3 = with_stubs({ macro = g.macro, vsav = g.vsav, emu = {} },
    function() local a, b = Puppet.available(); return { a, b } end)
  H.assert.ok(r3[2]:find("frame_confirmed", 1, true),
    "and a missing clock says there is nothing to join on")
end)

H.test("puppet: a complete rig is available", function()
  local g = rig()
  local r = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() return { Puppet.available() } end)
  H.assert.eq(r[1], true, "everything present -- otherwise every check below is vacuous")
end)

-- ---------------------------------------------------------------------- arm

H.test("puppet: arm resets the ring BEFORE requesting the deferred macro", function()
  -- The order is the whole design. The macro arm lands 2-4 frames later; if the
  -- reset happened after it, the head of the take would be thrown away, and if
  -- capture were not already enabled the recording would start after row 0.
  local g = rig()
  local calls = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() Puppet.arm(120); return g.calls end)
  H.assert.eq(calls[1], "vsav.recordreset", "the ring is cleared first")
  H.assert.eq(calls[2], "vsav.recordenabled(true)", "then capture is armed")
  H.assert.eq(calls[3], "macro.record_frames(120)", "and only then the deferred macro")
  H.assert.eq(#calls, 3, "and nothing else -- arming must not touch machine state")
end)

H.test("puppet: arm clamps the frame count rather than passing junk to the engine", function()
  local g = rig()
  local calls = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() Puppet.arm(99999); return g.calls end)
  H.assert.eq(calls[3], "macro.record_frames(3600)", "capped at a minute")
end)

H.test("puppet: arm on an incapable build returns nil and why, and calls NOTHING", function()
  -- A driver that reset the ring and then discovered it could not arm would
  -- have destroyed the previous capture for nothing.
  local g = rig()
  local r = with_stubs({ macro = {}, vsav = g.vsav, emu = g.emu },
    function() local t, why = Puppet.arm(60); return { t, why, #g.calls } end)
  H.assert.eq(r[1], nil, "no take")
  H.assert.ok(r[2] ~= nil, "and a reason")
  H.assert.eq(r[3], 0, "and the ring was NOT reset")
end)

H.test("puppet: an observation reads every field from the right namespace", function()
  local g = rig({ recording = true, rows = 42 })
  local o = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu }, Puppet.observe)
  H.assert.eq(o.cframe, 200, "cframe is the CONFIRMED frame, not macro.frame()")
  H.assert.eq(o.mframe, 123, "mframe is the macro's own nCurrentFrame")
  H.assert.eq(o.mbase, 100, nil)
  H.assert.eq(o.recording, true, nil)
  H.assert.eq(o.rows, 42, nil)
  H.assert.eq(o.ring, 3, nil)
end)

-- ------------------------------------------------------------------ samples

H.test("puppet: samples walks the ring oldest-first and keeps duplicates", function()
  -- Two samples stamped with the same frame is the NORMAL case above
  -- game_speed 0. A reader that deduped here would erase the finding.
  local g = rig()
  local s = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() return Puppet.samples() end)
  H.assert.eq(#s, 3, "all three samples")
  H.assert.eq(s[2].frame, 11, nil)
  H.assert.eq(s[3].frame, 11, "including the second tick of frame 11")
end)

H.test("puppet: samples('loaded') reads the OTHER buffer, not the ring", function()
  -- The two buffers have different lifetimes and a caller that confused them
  -- would report a file's contents as the live capture.
  local g = rig()
  local s = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() return Puppet.samples("loaded") end)
  H.assert.eq(#s, 2, "the loaded buffer has two, the ring has three")
end)

-- ------------------------------------------------------------------ document

H.test("puppet: the document maps drives per player, 0-based like the binding", function()
  local g = rig({ drives = { [0] = false, [1] = true } })
  local d = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu }, Puppet.document)
  H.assert.eq(d.drives[0], false, "P1 is index 0")
  H.assert.eq(d.drives[1], true, "P2 is index 1 -- swapping these arms the wrong side")
  H.assert.eq(d.bounded, true, "a non-zero record_limit is a bounded take")
  H.assert.eq(d.anchor, true, nil)
end)

H.test("puppet: describe says NO ANCHOR out loud for an unanchored take", function()
  local g = rig({ anchor = false })
  local s = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu }, Puppet.describe)
  H.assert.ok(s:find("NO ANCHOR", 1, true), "an unanchored take cannot be replayed")
end)

-- ------------------------------------------------------------ save and load

H.test("puppet: save separates an empty ring from a failed write", function()
  -- The engine returns a bare false for both, and the two need different
  -- responses: one is 'nothing happened yet', the other is 'mkdir logs/'.
  local g = rig({ ring_count = 0 })
  local r = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() local ok, why = Puppet.save(); return { ok, why, #g.calls } end)
  H.assert.eq(r[1], false, nil)
  H.assert.ok(r[2]:find("ring is empty", 1, true), "an empty ring says so")
  H.assert.eq(r[3], 0, "and does not even attempt the write")

  local g2 = rig({ save_ok = false })
  local r2 = with_stubs({ macro = g2.macro, vsav = g2.vsav, emu = g2.emu },
    function() local ok, why = Puppet.save(); return { ok, why } end)
  H.assert.eq(r2[1], false, nil)
  H.assert.ok(r2[2]:find("logs/", 1, true),
    "a failed write with a full ring names the directory that is missing")
  H.assert.ok(not r2[2]:find("ring is empty", 1, true),
    "and does NOT report it as an empty ring -- that is the confusion this exists to end")
end)

H.test("puppet: save reports how many samples went out", function()
  local g = rig()
  local r = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() local ok, _, n = Puppet.save(); return { ok, n } end)
  H.assert.eq(r[1], true, nil)
  H.assert.eq(r[2], 3, "the count is the third return, so a caller can log it")
end)

H.test("puppet: a refused load says refused, never 'read it wrong'", function()
  local g = rig({ load_ok = false })
  local r = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() local ok, why = Puppet.load(); return { ok, why } end)
  H.assert.eq(r[1], false, nil)
  H.assert.ok(r[2]:find("magic", 1, true) or r[2]:find("version", 1, true),
    "the guard REJECTS a mismatched file rather than reinterpreting it, and the "
    .. "message has to say that or a reader will suspect the data")
end)

H.test("puppet: load reports the loaded count on success", function()
  local g = rig()
  local r = with_stubs({ macro = g.macro, vsav = g.vsav, emu = g.emu },
    function() local ok, _, n = Puppet.load(); return { ok, n } end)
  H.assert.eq(r[1], true, nil)
  H.assert.eq(r[2], 2, "from loadedcount, not recordcount -- they are 2 and 3 here "
    .. "precisely so a mix-up cannot pass")
end)
