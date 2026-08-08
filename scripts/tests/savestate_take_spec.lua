--[[
  Spec for scripts/state/savestate-take.lua (pure) and
  scripts/state/savestate-take-live.lua (the store, driven against a stubbed
  `macro` / `savestate`).

  WHAT IS ACTUALLY AT RISK HERE, because that is what these cases are aimed at:

  * THE CODEC LOSING A BIT. Rows are packed into 23 bits by hand-rolled
    arithmetic (Lua 5.1 has no bitwise operators). A dropped `open` flag or two
    button bits sharing a position produces a take that decodes cleanly, looks
    plausible, and is a different take. So every field is checked for
    INDEPENDENCE -- flip one, exactly one moves -- rather than only for
    round-tripping, which a codec that ORs two fields together also passes.

  * SILENCES COLLAPSING INTO EACH OTHER. "nothing has been loaded yet", "this
    savestate carries no take" and "this take has zero rows" are three different
    facts that all render as an empty row grid. The status model exists to keep
    them apart and `headline` is where that becomes visible, so there is a case
    asserting all six sentences are distinct.

  * A CLAMP INSTEAD OF A REFUSAL. Encoding a dir outside 0..15 by folding it
    would write a take that is not the one recorded, silently. It must fail.

  Several cases are named THE CHECK CAN FAIL and assert the wrong rule is
  caught; each names the mutation that turns it red.
]]

local H  = require("harness")
local A  = H.assert
local ST = require("scripts.state.savestate-take")

-- A row in macro.get_row()'s exact shape.
local function row(p1dir, p1btn, p1open, p2dir, p2btn, p2open, drawn)
  local function player(dir, btn, open)
    local b = {}
    for i = 1, 6 do b[i] = (btn or {})[i] and true or false end
    return { dir = dir, buttons = b, open = open and true or false }
  end
  return { p1 = player(p1dir, p1btn, p1open),
           p2 = player(p2dir, p2btn, p2open),
           drawn = drawn and true or false }
end

local NEUTRAL = row(5, {}, false, 5, {}, false, true)

----------------------------------------------------------------------------
-- The codec
----------------------------------------------------------------------------

H.test("savestate-take: a fully-loaded row round-trips field for field", function()
  local r = row(6, { true, false, true, false, true, false }, true,
                4, { false, true, false, true, false, true }, false, true)
  local enc = assert(ST.encode_rows({ r }))
  A.eq(#enc, ST.CHARS_PER_ROW, "one row is one fixed-width chunk")
  local back = assert(ST.decode_rows(enc))
  A.eq(#back, 1, "one row back")
  A.deep(back[1], r, "every field survives: both dirs, all twelve buttons, "
    .. "both open flags and drawn")
end)

--[[ THE CHECK CAN FAIL (1). Make pack_player OR the buttons into the dir
  nibble, or drop the `open` bit, and this goes red: two rows that differ in
  exactly one field would encode identically. Round-tripping alone does NOT
  catch that -- a codec that loses a field consistently round-trips its own
  loss, which is why this sweeps every bit position for a DISTINCT encoding
  rather than for equality with itself.
]]
H.test("savestate-take: THE CHECK CAN FAIL -- every bit position is independent", function()
  local seen, n = {}, 0
  local function note(r, what)
    local enc = assert(ST.encode_rows({ r }))
    A.ok(seen[enc] == nil,
      ("%s has its own encoding, not %s's"):format(what, tostring(seen[enc])))
    seen[enc] = what
    n = n + 1
    A.deep(assert(ST.decode_rows(enc))[1], r, what .. " decodes back to itself")
  end

  note(NEUTRAL, "neutral")
  for d = 0, 15 do
    if d ~= 5 then note(row(d, {}, false, 5, {}, false, true), "p1 dir " .. d) end
    if d ~= 5 then note(row(5, {}, false, d, {}, false, true), "p2 dir " .. d) end
  end
  for b = 1, 6 do
    local one = {}; one[b] = true
    note(row(5, one, false, 5, {}, false, true), "p1 button " .. b)
    note(row(5, {}, false, 5, one, false, true), "p2 button " .. b)
  end
  note(row(5, {}, true,  5, {},   false, true),  "p1 open")
  note(row(5, {}, false, 5, {},   true,  true),  "p2 open")
  note(row(5, {}, false, 5, {},   false, false), "drawn cleared")

  -- Non-vacuity: if `note` were ever a no-op the loop above would pass by
  -- saying nothing. 1 neutral + 30 dirs + 12 buttons + 3 flags = 46.
  A.eq(n, 46, "every bit position was actually exercised")
end)

H.test("savestate-take: THE CHECK CAN FAIL -- an out-of-range dir is refused, not folded", function()
  -- Folding 16 to 0 would write a take that is not the one recorded and say
  -- nothing. Delete the range test in pack_player and this goes red.
  local ok, err = ST.encode_rows({ row(16, {}, false, 5, {}, false, true) })
  A.eq(ok, nil, "dir 16 does not encode")
  A.ok(tostring(err):find("0..15", 1, true) ~= nil, "and the message says the range")
  A.ok(tostring(err):find("p1", 1, true) ~= nil, "and which player")
  A.eq(ST.encode_rows({ row(-1, {}, false, 5, {}, false, true) }), nil, "nor does -1")
  A.eq(ST.encode_rows({ row(1.5, {}, false, 5, {}, false, true) }), nil, "nor a fraction")
  -- The boundary is INCLUDED, or the refusal would be rejecting valid takes.
  A.ok(ST.encode_rows({ row(15, {}, false, 0, {}, false, true) }) ~= nil,
    "0 and 15 are inside the range")
end)

H.test("savestate-take: a missing dir is macro's own neutral, not zero", function()
  -- lua_macro.cpp readRow defaults dir to 5. A row built by a script as
  -- `{ p1 = { } }` must mean neutral, not up-left.
  local back = assert(ST.decode_rows(assert(ST.encode_rows({ { p1 = {}, p2 = {} } }))))
  A.eq(back[1].p1.dir, 5, "p1 defaults to neutral")
  A.eq(back[1].p2.dir, 5, "p2 defaults to neutral")
end)

H.test("savestate-take: an empty take encodes to nothing and decodes to nothing", function()
  A.eq(ST.encode_rows({}), "", "no rows is the empty string")
  A.same(ST.decode_rows(""), {}, "and it comes back as no rows")
end)

H.test("savestate-take: a truncated or foreign payload is refused", function()
  local enc = assert(ST.encode_rows({ NEUTRAL, NEUTRAL }))
  local cut, err = ST.decode_rows(enc:sub(1, #enc - 1))
  A.eq(cut, nil, "a truncated string does not decode")
  A.ok(tostring(err):find("truncated", 1, true) ~= nil, "and says so")
  local bad
  bad, err = ST.decode_rows("!!!!")
  A.eq(bad, nil, "a character outside the alphabet does not decode")
  A.ok(tostring(err):find("alphabet", 1, true) ~= nil, "and says so")
  A.eq(ST.decode_rows(42), nil, "and neither does a non-string")
end)

H.test("savestate-take: the ceiling is enforced in both directions", function()
  local many = {}
  for i = 1, ST.MAX_ROWS + 1 do many[i] = NEUTRAL end
  A.eq(ST.encode_rows(many), nil, "too many rows does not encode")
  A.eq(ST.decode_rows(string.rep("A", (ST.MAX_ROWS + 1) * ST.CHARS_PER_ROW)), nil,
    "and a payload claiming too many does not decode")
end)

H.test("savestate-take: THE CHECK CAN FAIL -- the checksum notices a changed character", function()
  -- Without this, a payload corrupted in transit decodes into a DIFFERENT but
  -- perfectly valid take, and the deck shows inputs nobody performed. Make
  -- checksum() return a constant and this goes red.
  local enc = assert(ST.encode_rows({ row(6, { true }, false, 5, {}, false, true) }))
  local sum = ST.checksum(enc)
  local other = enc:sub(1, 1) == "A" and ("B" .. enc:sub(2)) or ("A" .. enc:sub(2))
  A.ok(ST.checksum(other) ~= sum, "one changed character changes the checksum")
  A.eq(ST.checksum(enc), sum, "and the same string is stable across calls")
  -- Transposition, which a plain byte sum would miss entirely.
  A.ok(ST.checksum("ABCD") ~= ST.checksum("BACD"), "order matters")
end)

----------------------------------------------------------------------------
-- The model: the six statuses, and keeping them apart
----------------------------------------------------------------------------

H.test("savestate-take: THE CHECK CAN FAIL -- absence is three different facts", function()
  -- The whole point of the status model. Collapse any two of these into one
  -- and this goes red. They all render as an empty row grid, so nothing
  -- downstream can tell them apart on its own.
  A.eq(ST.pending().status, "unknown", "nothing asked yet")
  A.eq(ST.read(nil, false).status, "unsupported", "no macro bindings at all")
  A.eq(ST.read(nil, true).status, "none", "a load happened and carried nothing")

  local empty = ST.build({ rows = {} })
  A.eq(ST.read(empty, true).status, "empty", "a take was carried with zero rows")

  local one = ST.build({ rows = { NEUTRAL } })
  A.eq(ST.read(one, true).status, "present", "and a real take is present")

  -- `unsupported` must win over a payload: we could not have carried one, so
  -- reporting on the payload would be reporting on something impossible.
  A.eq(ST.read(one, false).status, "unsupported", "no bindings beats any payload")
end)

H.test("savestate-take: THE CHECK CAN FAIL -- every status says something different", function()
  -- If two statuses shared a headline the deck would print the same sentence
  -- for two different facts and the model above would be decorative. Point any
  -- two branches of headline() at the same string and this goes red.
  local takes = {
    ST.pending(),
    ST.read(nil, false),
    ST.read(nil, true),
    ST.read(ST.build({ rows = {} }), true),
    ST.read({ magic = ST.MAGIC, version = ST.VERSION, enc = "!!!!" }, true),
    ST.read(ST.build({ rows = { NEUTRAL }, name = "reversal" }), true),
  }
  local seen, n = {}, 0
  for _, t in ipairs(takes) do
    local line = ST.headline(t)
    A.ok(type(line) == "string" and line ~= "", t.status .. " has a headline")
    A.ok(seen[line] == nil,
      ("%s's headline is its own, not %s's"):format(t.status, tostring(seen[line])))
    seen[line] = t.status
    n = n + 1
  end
  A.eq(n, 6, "all six statuses were covered")
  A.ok(ST.headline(takes[6]):find("reversal", 1, true) ~= nil,
    "and a present take names itself")
  A.ok(ST.headline(takes[6]):find("1 row", 1, true) ~= nil,
    "and counts singular correctly")
end)

H.test("savestate-take: a corrupt payload is corrupt for a stated reason", function()
  local good = ST.build({ rows = { NEUTRAL, NEUTRAL } })

  local wrong_version = ST.build({ rows = { NEUTRAL } })
  wrong_version.version = ST.VERSION + 1
  local t = ST.read(wrong_version, true)
  A.eq(t.status, "corrupt", "a future version is not silently read")
  A.ok(tostring(t.error):find("version", 1, true) ~= nil, "and says why")

  local bent = { magic = good.magic, version = good.version, enc = good.enc,
                 count = good.count, sum = good.sum + 1 }
  t = ST.read(bent, true)
  A.eq(t.status, "corrupt", "a checksum that does not match is corrupt")
  A.ok(tostring(t.error):find("checksum", 1, true) ~= nil, "and says why")

  local miscounted = { magic = good.magic, version = good.version, enc = good.enc,
                       count = 99, sum = good.sum }
  t = ST.read(miscounted, true)
  A.eq(t.status, "corrupt", "a claimed count that disagrees with the rows is corrupt")
  A.ok(tostring(t.error):find("99", 1, true) ~= nil, "and names both numbers")

  A.eq(ST.read({ hello = "world" }, true).status, "corrupt",
    "a table that is not a take payload is corrupt, not none")
  A.eq(ST.read("a string", true).status, "corrupt", "and neither is a string")
end)

H.test("savestate-take: build never raises on a take it cannot encode", function()
  -- It runs inside registerSave, where a raised error makes FBNeo nil the
  -- callback out of the registry for the rest of the session
  -- (luasav.cpp:657-659). A bad row must come back as a payload that reads as
  -- corrupt, not as an exception.
  local ok, p = pcall(ST.build, { rows = { row(99, {}, false, 5, {}, false, true) } })
  A.eq(ok, true, "build returned rather than raising")
  A.ok(p.error ~= nil, "and carried the reason")
  A.eq(ST.read(p, true).status, "corrupt", "which arrives as corrupt")
  A.eq(pcall(ST.build, nil), true, "and nil observes fine too")
end)

H.test("savestate-take: identity and the join key survive the trip", function()
  local p = ST.build({
    rows = { NEUTRAL, NEUTRAL, NEUTRAL },
    name = "meaty", description = "vs wakeup",
    base_frame = 12345, anchor_frame = 12345, has_anchor = true,
    timing_key = 4, drives = { [0] = true, [1] = false },
  })
  local t = ST.read(p, true)
  A.eq(t.status, "present", "present")
  A.eq(t.count, 3, "three rows")
  A.eq(t.name, "meaty", "name")
  A.eq(t.description, "vs wakeup", "description")
  -- THE JOIN KEY. macro-take.lua matches row r to samples at base + r; without
  -- this the rows cannot be lined up against any observation at all.
  A.eq(t.base_frame, 12345, "base_frame -- the frame row 0 is keyed to")
  A.eq(t.anchor_frame, 12345, "anchor_frame")
  A.eq(t.has_anchor, true, "anchored")
  A.eq(t.timing_key, 4, "the timing key it was recorded under")
  A.eq(t.drives[0], true, "drives P1")
  A.eq(t.drives[1], false, "and not P2")
end)

H.test("savestate-take: the payload is found by magic, at any position", function()
  -- scripts/hooks/savestate.lua returns legacy MacroLua's five values ahead of
  -- the take whenever legacy playback is running, and nothing at all the rest
  -- of the time. Position is therefore not a thing to rely on.
  local p = ST.build({ rows = { NEUTRAL } })
  A.eq(ST.find(p), p, "first and only")
  A.eq(ST.find(1, {}, "x", p), p, "last, behind legacy's values")
  A.eq(ST.find(p, 1, 2), p, "first, ahead of them")
  A.eq(ST.find(), nil, "nothing at all is nil, not an error")
  A.eq(ST.find(1, "x", { frame = 3 }), nil,
    "and a table without the magic is not mistaken for one")
end)

H.test("savestate-take: the anchor is reported as a number, never as a verdict", function()
  -- The binding's own doc says a bare nonzero anchor_diff proves nothing on its
  -- own, so the threshold is [OPEN] and the surface is the count. What must be
  -- kept apart is "cannot compare" from "compared and found equal" -- those are
  -- the two that would otherwise both render as a clean line.
  local no_anchor = ST.read(ST.build({ rows = { NEUTRAL } }), true)
  A.eq(no_anchor.anchor.comparable, false, "no anchor_diff means not comparable")
  A.ok(ST.anchor_note(no_anchor):find("no anchor", 1, true) ~= nil, "and says so")

  local aligned = ST.read(ST.build({ rows = { NEUTRAL }, anchor_diff = { 0, 0, 65536 } }), true)
  A.eq(aligned.anchor.comparable, true, "a zero difference IS a comparison")
  A.eq(aligned.anchor.diff_bytes, 0, "of zero bytes")
  A.ok(ST.anchor_note(aligned):find("exactly", 1, true) ~= nil, "reported as an exact match")

  local drifted = ST.read(ST.build({ rows = { NEUTRAL }, anchor_diff = { 812, 40, 65536 } }), true)
  A.eq(drifted.anchor.diff_bytes, 812, "a real difference is carried")
  A.eq(drifted.anchor.first_offset, 40, "with where it starts")
  local note = ST.anchor_note(drifted)
  A.ok(note:find("812", 1, true) and note:find("65536", 1, true),
    "and the note gives both numbers rather than a warning word")
  -- Three genuinely different sentences, or the distinction is cosmetic.
  A.ok(ST.anchor_note(no_anchor) ~= ST.anchor_note(aligned), "not comparable /= aligned")
  A.ok(ST.anchor_note(aligned) ~= note, "aligned /= drifted")
end)

----------------------------------------------------------------------------
-- The live store, against a stubbed macro surface
----------------------------------------------------------------------------

local Live = require("scripts.state.savestate-take-live")

-- A stub of the `macro.*` binding surface. `rows` is 0-based on the way out,
-- as macro.get_row is.
local function fake_macro(o)
  o = o or {}
  local rows = o.rows or {}
  return {
    row_count       = function() return #rows end,
    get_row         = function(i) return rows[i + 1] end,
    name            = function() return o.name or "untitled" end,
    description     = function() return o.description or "" end,
    base_frame      = function() return o.base_frame or -1 end,
    anchor_frame    = function() return o.anchor_frame or -1 end,
    has_anchor      = function() return o.has_anchor and true or false end,
    timing_key      = function() return o.timing_key or 0 end,
    live_timing_key = function() return o.live_timing_key or 0 end,
    drives          = function(p) return (o.drives or {})[p] and true or false end,
    anchor_diff     = function()
      local a = o.anchor_diff
      if not a then return nil end
      return a[1], a[2], a[3]
    end,
    new      = function() o.calls_new = (o.calls_new or 0) + 1 end,
    clear    = function() end,
    set_row  = function(i, r) o.written = o.written or {}; o.written[i] = r end,
    set_name = function(n) o.written_name = n end,
    set_drives = function(p, on) o.written_drives = o.written_drives or {}; o.written_drives[p] = on end,
    load     = function() o.called_load = true end,
    play     = function() o.called_play = true end,
  }
end

-- Install stubs, run fn, ALWAYS restore, then hand the result back for the
-- caller to assert on. Restoring before asserting matters: the assert helpers
-- raise, so a restore placed after one leaks the stub into every later spec.
local function with(macro_stub, sidecar, fn)
  local old_macro, old_savestate = macro, savestate
  macro = macro_stub
  savestate = { loadscriptdata = function(slot)
    local v = sidecar and sidecar[slot]
    if v == nil then return end
    if type(v) == "table" and v.multi then return unpack(v, 1, v.n) end
    return v
  end }
  local ok, res = pcall(fn)
  macro, savestate = old_macro, old_savestate
  Live.reset()
  if not ok then error(res, 0) end
  return res
end

H.test("savestate-take-live: before anything is loaded the answer is `unknown`", function()
  -- NOT `none`. "no savestate has been loaded yet" and "the savestate you
  -- loaded had no take" are different things to put in front of somebody, and
  -- at startup only the first is true.
  Live.reset()
  local c = Live.current()
  A.eq(c.status, "unknown", "unknown at rest")
  A.eq(c.count, 0, "with no rows")
  A.eq(Live.rows(), nil, "and rows() refuses to hand back an empty array")
end)

H.test("savestate-take-live: a savestate with no sidecar reads as `none`", function()
  local st = with(fake_macro{}, {}, function()
    Live.adopt_from_slot("save1.fs")
    return Live.current().status
  end)
  A.eq(st, "none", "a load that found nothing says the savestate carried nothing")
end)

H.test("savestate-take-live: THE CHECK CAN FAIL -- a full save/load round trip", function()
  -- The end-to-end claim of the whole change: what capture() puts in comes back
  -- out of adopt_from_slot() as the same rows. Break the codec, the magic, the
  -- find, or the checksum and this goes red.
  local r1 = row(6, { true, false, false, false, false, false }, false, 5, {}, false, true)
  local r2 = row(2, {}, false, 5, { false, true }, true, true)
  local o = { rows = { r1, r2 }, name = "dp reversal", base_frame = 900,
              anchor_frame = 900, has_anchor = true, timing_key = 1,
              drives = { [0] = false, [1] = true },
              anchor_diff = { 0, 0, 4096 } }

  local got = with(fake_macro(o), nil, function()
    local payload = Live.capture()
    -- The sidecar, exactly as FBNeo would hand it back: legacy's values first.
    local sidecar = { ["s.fs"] = { multi = true, n = 6, 12, {}, 0, 0, {}, payload } }
    local old = savestate
    savestate = { loadscriptdata = function(slot)
      local v = sidecar[slot]
      if v == nil then return end
      return unpack(v, 1, v.n)
    end }
    Live.adopt_from_slot("s.fs")
    savestate = old
    local c = Live.current()
    return { status = c.status, count = c.count, name = c.name,
             base = c.base_frame, tkey = c.timing.key,
             d0 = c.drives[0], d1 = c.drives[1],
             adiff = c.anchor.diff_bytes,
             r0 = Live.row(0), r1 = Live.row(1), r2 = Live.row(2) }
  end)

  A.eq(got.status, "present", "the take arrived")
  A.eq(got.count, 2, "with both rows")
  A.eq(got.name, "dp reversal", "and its name")
  A.eq(got.base, 900, "and the join key")
  A.eq(got.tkey, 1, "and the timing key")
  A.eq(got.d0, false, "drives P1: no")
  A.eq(got.d1, true, "drives P2: yes")
  A.eq(got.adiff, 0, "and the save-time anchor comparison")
  A.deep(got.r0, r1, "row 0 is row 0 -- 0-based, as macro.get_row is")
  A.deep(got.r1, r2, "row 1 is row 1")
  A.eq(got.r2, nil, "and there is no row 2")
end)

H.test("savestate-take-live: nothing worth carrying writes no payload at all", function()
  -- nil, not an empty payload: an empty payload would arrive as `empty` and
  -- claim somebody had a macro open when nobody did. `none` is the truth for
  -- almost every savestate ever taken.
  local nothing = with(fake_macro{}, nil, function() return Live.capture() end)
  A.eq(nothing, nil, "an untitled, empty, unanchored macro carries nothing")

  -- But a zero-row macro the user has NAMED is a document they are working in.
  local named = with(fake_macro{ name = "wip" }, nil, function() return Live.capture() end)
  A.ok(named ~= nil, "a named empty macro does travel")
  A.eq(ST.read(named, true).status, "empty", "and arrives as empty, not none")
end)

H.test("savestate-take-live: no macro bindings is `unsupported`, not `none`", function()
  local st = with(nil, {}, function()
    Live.adopt_from_slot("s.fs")
    return Live.current().status
  end)
  A.eq(st, "unsupported", "a build that cannot carry a take says so")
  A.eq(with(nil, nil, function() return Live.capture() end), nil,
    "and capture stays quiet rather than erroring")
end)

H.test("savestate-take-live: THE CHECK CAN FAIL -- the timing mismatch is recomputed, not latched", function()
  -- A take that agreed when it loaded stops agreeing the moment the user changes
  -- game_speed. Latch `mismatch` at load time and this goes red on the second
  -- read -- and a stale "no mismatch" is exactly the silence this field exists
  -- to break.
  local o = { rows = { NEUTRAL }, name = "t", timing_key = 1, live_timing_key = 1 }
  local m = fake_macro(o)
  local got = with(m, nil, function()
    local payload = Live.capture()
    local old = savestate
    savestate = { loadscriptdata = function() return payload end }
    Live.adopt_from_slot("s.fs")
    savestate = old
    local at_load = Live.current().timing.mismatch
    o.live_timing_key = 9                       -- the user changes speed
    local after = Live.current().timing.mismatch
    return { at_load = at_load, after = after, live = Live.current().timing.live }
  end)
  A.eq(got.at_load, nil, "agreeing regimes say nothing when it loads")
  A.ok(got.after ~= nil, "and a changed regime is reported afterwards")
  A.eq(got.live, 9, "with the live key that caused it")
end)

H.test("savestate-take-live: current() hands back one table, not a fresh one per call", function()
  -- The deck draws every frame. A table per frame is what
  -- scripts/alloc_profile_run.lua exists to catch.
  Live.reset()
  A.ok(rawequal(Live.current(), Live.current()), "the same table twice")
end)

H.test("savestate-take-live: adopting into the editor never touches the machine", function()
  -- macro.load() would restore the take's own anchor savestate OVER the state
  -- the user just loaded (lua_macro.cpp:151-155). Adoption must use
  -- new()/set_row(), which are not deferred and touch no machine state.
  local r1 = row(6, { true }, false, 5, {}, false, true)
  local o = { rows = { r1 }, name = "adopted", drives = { [1] = true } }
  local got = with(fake_macro(o), nil, function()
    local payload = Live.capture()
    local old = savestate
    savestate = { loadscriptdata = function() return payload end }
    Live.adopt_from_slot("s.fs")
    savestate = old
    local n, err = Live.adopt_into_macro()
    return { n = n, err = err, written = o.written, name = o.written_name,
             drives = o.written_drives, new = o.calls_new,
             load = o.called_load, play = o.called_play }
  end)
  A.eq(got.n, 1, "one row written")
  A.deep(got.written[0], r1, "into row 0, 0-based")
  A.eq(got.name, "adopted", "the name came along")
  A.eq(got.drives[1], true, "and so did which player it drives")
  A.eq(got.new, 1, "the editor was cleared first, exactly once")
  A.eq(got.load, nil, "macro.load was NOT called -- it would reset the game")
  A.eq(got.play, nil, "and neither was macro.play -- replay is not this feature")
end)

H.test("savestate-take-live: adopting with nothing loaded refuses and says why", function()
  Live.reset()
  local n, err = Live.adopt_into_macro()
  A.eq(n, nil, "nothing to adopt")
  A.ok(tostring(err):find("no savestate loaded yet", 1, true) ~= nil,
    "and the reason is the headline, so it names WHICH silence this is")
end)
