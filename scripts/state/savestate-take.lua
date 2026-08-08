--[[
  THE TAKE THAT CAME WITH A SAVESTATE -- the pure half.

  A savestate can carry arbitrary script data in a `.luasav` sidecar beside it.
  This module is the codec and the model for putting ONE MACRO TAKE in there and
  reading it back, so that loading a savestate hands the tape deck the rows that
  were recorded against it instead of an empty grid.

  Nothing here touches the emulator. The live half -- which reads `macro.*`,
  answers `savestate.registersave`, and subscribes to the machine-jump policy --
  is scripts/state/savestate-take-live.lua; the check is
  scripts/probes/savestate/verify_savestate_take.lua.

      lua scripts/tests/run.lua

  PASS: the whole suite green including the `savestate-take:` cases. Five of
  them are named THE CHECK CAN FAIL and assert that a wrong rule is caught.

  ---------------------------------------------------------------------------
  WHAT A SAVESTATE CARRIED BEFORE THIS, AND IT IS NOTHING. `[ROM/source, read
  2026-08-08]` Four independent reasons, each on its own sufficient:

    1. scripts/hooks/savestate.lua's registerSave called
       `macroLuaModule.registerSave(slot)` WITHOUT RETURNING IT. The sidecar is
       written from whatever the callback returns (luasav.cpp:650-673), so it
       returned nothing.
    2. With an empty stack `LuaSaveData::SaveRecord` deletes the record
       (`cur->size <= 0`, luasav.cpp:480), leaving `recordList` NULL, and
       `luasav_save` then `unlink()`s the sidecar outright
       (lua_savestate.cpp:47-65). So there was no `.luasav` FILE, not merely an
       empty one.
    3. Even with a payload, scripts/vendor/macro.lua's registerSave only returns
       anything `if playing or recording` (macro.lua:969) -- and that is LEGACY
       MacroLua's own playback, which this stack does not use. The modern macro
       system is the C++ one (`macro.*`, src/burner/lua/lua_macro.cpp).
    4. And its registerLoad returns early unless legacy playback is already
       running (macro.lua:984-986), so a payload would have been dropped on the
       floor at load time anyway.

  `macro.*` -- the 38-binding surface that actually owns rows, anchors and the
  timing key -- has NO savestate-sidecar integration at all: `grep -n savestate
  src/burner/lua/lua_macro.cpp` returns only doc comments. So the seam existed,
  was wired end to end, and carried nothing through it.

  ---------------------------------------------------------------------------
  WHAT IT CARRIES NOW, AND WHAT DELIBERATELY STAYS OUTSIDE.

  IN: the rows, and the identity needed to judge them --
      rows (encoded), row count, name, description, base_frame, drives,
      the timing key, and the anchor EVIDENCE (see below).

  OUT, and each for a reason rather than for brevity:

  * THE ANCHOR SAVESTATE ITSELF. `macro.save(path)` writes a sibling `.fs`
    anchor because a macro file has to stand alone. A `.luasav` does not: it
    sits beside a savestate that IS a machine state, and the take's anchor and
    that savestate are meant to be the same instant. Carrying a second full
    machine blob would roughly double every savestate to store a copy of what
    the file next to it already holds.
  * THE OBSERVED FRAME DATA. A take is inputs plus what they produced, and the
    second half is a sample per TICK -- it has its own durable store already
    (`vsav.recordsave()` -> logs/vsav-timeline-lastrun.bin) and its own join,
    scripts/state/macro-take.lua, which keys row `r` to every sample whose
    frame is `base_cframe + r`. That join is why `base_frame` IS carried: the
    rows without it cannot be matched to any samples at all. Inputs are the
    part that cannot be re-derived; the observations can be, by replaying the
    take against the anchor.
  * A PATH TO A MACRO FILE, as the carrier. A reference dangles -- the file gets
    renamed, moved, or was never saved because the take only ever existed in the
    editor. The rows are ~4 bytes each; at the macro system's own 3600-row
    ceiling that is 14KB, which is nothing beside a machine state. So the rows
    travel by value. `name` travels too, but as a LABEL, not as a lookup key.

  ---------------------------------------------------------------------------
  ABSENCE IS NOT A CLAIM. Six statuses, because the recurring defect in this
  repo is one silence being read as another:

    unknown      no savestate has been loaded yet this session. NOT "no take" --
                 nothing has been asked yet.
    unsupported  the `macro.*` binding is missing, so no take could ever have
                 been carried. Not the savestate's fault.
    none         a load happened and the savestate carried no take record --
                 saved before this existed, or saved with no macro open.
    empty        a take record WAS carried and it holds zero rows. Somebody
                 saved with an open, empty macro. Distinct from `none`, and
                 that distinction is the whole point: "the deck shows nothing"
                 has three different causes above and they need three answers.
    corrupt      a record was carried and did not decode. Loud on purpose.
    present      rows > 0.

  Only `present` licenses "here are the rows". `headline()` returns a different
  sentence for every one of the six, so a wrong state is recognisable in a
  screenshot rather than only in an assertion.

  ---------------------------------------------------------------------------
  NOTHING IN HERE MAY THROW, AND THAT IS A HARD REQUIREMENT RATHER THAN A STYLE.

  `[ROM/source]` luasav.cpp:650-673 and 682-712: if the registered save or load
  callback raises, FBNeo does not merely log it --

      lua_pushnil(L);
      lua_setfield(L, LUA_REGISTRYINDEX, LUA_SAVE_CALLBACK_STRING);

  -- it PERMANENTLY UNREGISTERS the callback for the rest of the session, with
  only a stderr line to say so. One bad row from one bad savestate would
  silently end script data for every savestate after it, and the symptom would
  be "prepopulation stopped working" with nothing pointing here. So encode and
  decode return `nil, err` instead of raising, and the live half runs everything
  through scripts/core/safe.lua on top of that.
]]

local SavestateTake = {}

-- The sidecar format id. NOT written `vsav.*`: that spelling makes it look
-- like an emulator binding, and tools/game_coupling.py reads string literals
-- after stripping comments, so it classified this whole pure module as
-- game-coupled on the strength of one quoted constant.
SavestateTake.MAGIC   = "phobos.savestate.take"
SavestateTake.VERSION = 1

-- The macro system's own ceiling (macro-take.lua MAX_FRAMES). A payload
-- claiming more rows than the recorder can hold is corrupt, not big.
SavestateTake.MAX_ROWS = 3600

--[[ ROW ENCODING -- 4 characters per row, one base-64 digit per 6 bits.

  A row is { p1 = { dir, buttons[1..6], open }, p2 = {...}, drawn } -- exactly
  macro.get_row()'s shape (lua_macro.cpp pushRow), so a decoded row can be
  handed straight to a renderer or back to macro.set_row without translation.

  Per player: dir in bits 0-3, the six buttons in 4-9, `open` in 10 = 11 bits.
  Then p2 in bits 11-21, `drawn` in 22, bit 23 reserved zero -- 23 bits used of
  24, which is 4 digits exactly with no padding rule to get wrong.

  WHY NOT JUST STORE THE ROW TABLES. LuaStackToBinary would serialize them
  faithfully; a 3600-row take is then ~40,000 Lua values walked on every
  savestate save, and savestate save is a hotkey a human presses mid-training.
  A string of 14,400 bytes is one value.

  Lua 5.1 has no bitwise operators, so this is arithmetic. The values are small
  enough that no float precision question arises: the largest is 2^23 - 1.
]]
local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DIGIT = {}
for i = 1, 64 do DIGIT[ALPHABET:sub(i, i)] = i - 1 end

SavestateTake.CHARS_PER_ROW = 4

-- 11 bits of one player. Returns nil, err rather than clamping: a dir outside
-- 0-15 means the caller's row is not the shape this claims to encode, and
-- silently folding it would write a DIFFERENT take than the one recorded.
local function pack_player(p, which, index)
  p = p or {}
  local dir = p.dir
  if dir == nil then dir = 5 end          -- macro's own neutral (readRow)
  if type(dir) ~= "number" or dir % 1 ~= 0 or dir < 0 or dir > 15 then
    return nil, ("row %d %s: dir %s is not an integer in 0..15")
      :format(index, which, tostring(dir))
  end
  local v = dir
  local btn = p.buttons or {}
  local bit = 16
  for b = 1, 6 do
    if btn[b] then v = v + bit end
    bit = bit * 2
  end
  if p.open then v = v + 1024 end
  return v
end

local function unpack_player(v)
  local buttons = {}
  local bit = 16
  for b = 1, 6 do
    buttons[b] = (math.floor(v / bit) % 2) == 1
    bit = bit * 2
  end
  return {
    dir     = v % 16,
    buttons = buttons,
    open    = (math.floor(v / 1024) % 2) == 1,
  }
end

-- rows is a 1-BASED array whose element i is macro row index i-1. Returns the
-- encoded string, or nil and a message naming the offending row.
function SavestateTake.encode_rows(rows)
  if type(rows) ~= "table" then return nil, "rows must be a table" end
  if #rows > SavestateTake.MAX_ROWS then
    return nil, ("%d rows exceeds the recorder's %d-row ceiling")
      :format(#rows, SavestateTake.MAX_ROWS)
  end
  local out = {}
  for i = 1, #rows do
    local r = rows[i]
    if type(r) ~= "table" then
      return nil, ("row %d is %s, not a table"):format(i - 1, type(r))
    end
    local p1, err = pack_player(r.p1, "p1", i - 1)
    if not p1 then return nil, err end
    local p2
    p2, err = pack_player(r.p2, "p2", i - 1)
    if not p2 then return nil, err end
    local v = p1 + p2 * 2048
    if r.drawn then v = v + 4194304 end
    local chunk = {}
    local scale = 1
    for d = 1, SavestateTake.CHARS_PER_ROW do
      local digit = math.floor(v / scale) % 64
      chunk[d] = ALPHABET:sub(digit + 1, digit + 1)
      scale = scale * 64
    end
    out[i] = table.concat(chunk)
  end
  return table.concat(out)
end

function SavestateTake.decode_rows(s)
  if type(s) ~= "string" then return nil, "encoded rows must be a string" end
  local per = SavestateTake.CHARS_PER_ROW
  if #s % per ~= 0 then
    return nil, ("encoded length %d is not a multiple of %d -- truncated")
      :format(#s, per)
  end
  local n = #s / per
  if n > SavestateTake.MAX_ROWS then
    return nil, ("%d rows exceeds the recorder's %d-row ceiling")
      :format(n, SavestateTake.MAX_ROWS)
  end
  local rows = {}
  for i = 1, n do
    local v, scale = 0, 1
    for d = 1, per do
      local c = s:sub((i - 1) * per + d, (i - 1) * per + d)
      local digit = DIGIT[c]
      if digit == nil then
        return nil, ("row %d: %q is not in the alphabet"):format(i - 1, c)
      end
      v = v + digit * scale
      scale = scale * 64
    end
    rows[i] = {
      p1    = unpack_player(v % 2048),
      p2    = unpack_player(math.floor(v / 2048) % 2048),
      drawn = (math.floor(v / 4194304) % 2) == 1,
    }
  end
  return rows
end

--[[ A checksum over the encoded rows, so a payload that survived serialization
  but arrived wrong is CORRUPT rather than quietly a different take.

  FNV-1a's 32-bit constants overflow a Lua 5.1 double's exact integer range
  after a few multiplies, so this is a 24-bit variant: the modulus keeps every
  intermediate under 2^24 and the multiplier keeps it under 2^31 before the
  fold, both exactly representable. It detects transposition and single-byte
  change, which is what it is for; it is not a cryptographic digest and nothing
  here treats it as one.
]]
function SavestateTake.checksum(s)
  if type(s) ~= "string" then return 0 end
  local h = 8388617                                  -- an odd seed under 2^24
  for i = 1, #s do
    h = (h + s:byte(i)) % 16777216
    h = (h * 131) % 16777216
  end
  return h
end

--[[ Build the sidecar payload from ONE observation of the macro system, read at
  one instant so the fields are comparable. `o` is:

    { supported   = macro ~= nil,
      rows        = { <macro.get_row(0)>, <macro.get_row(1)>, ... },
      name        = macro.name(),
      description = macro.description(),
      base_frame  = macro.base_frame(),
      anchor_frame= macro.anchor_frame(),
      has_anchor  = macro.has_anchor(),
      timing_key  = macro.timing_key(),
      drives      = { [0] = macro.drives(0), [1] = macro.drives(1) },
      anchor_diff = { macro.anchor_diff() } }   -- {differing, first, total} or {}

  Returns a plain table, ALWAYS -- there is no failure return, because this runs
  inside registerSave and a nil there writes no sidecar while a raised error
  unregisters the callback for the session. A take that will not encode comes
  back with `error` set and no rows, which reads as `corrupt` on the way in and
  says why.
]]
function SavestateTake.build(o)
  o = o or {}
  local p = {
    magic   = SavestateTake.MAGIC,
    version = SavestateTake.VERSION,
  }
  local encoded, err = SavestateTake.encode_rows(o.rows or {})
  if not encoded then
    p.error = err
    p.count = 0
    return p
  end
  p.enc      = encoded
  p.count    = #(o.rows or {})
  p.sum      = SavestateTake.checksum(encoded)
  p.name     = type(o.name) == "string" and o.name or nil
  p.desc     = type(o.description) == "string" and o.description or nil
  p.base     = type(o.base_frame) == "number" and o.base_frame or nil
  p.anchor_f = type(o.anchor_frame) == "number" and o.anchor_frame or nil
  p.anchored = o.has_anchor and true or false
  p.tkey     = type(o.timing_key) == "number" and o.timing_key or 0
  local d = o.drives or {}
  p.drives   = { [0] = d[0] and true or false, [1] = d[1] and true or false }
  -- The anchor comparison, TAKEN AT SAVE TIME on purpose -- see anchor_note().
  local ad = o.anchor_diff or {}
  if type(ad[1]) == "number" and type(ad[3]) == "number" then
    p.adiff  = ad[1]
    p.afirst = type(ad[2]) == "number" and ad[2] or nil
    p.atotal = ad[3]
  end
  return p
end

-- Scan a varargs list for the payload. POSITION IS NOT ASSUMED: the sidecar
-- holds whatever registerSave returned, and scripts/hooks/savestate.lua returns
-- legacy MacroLua's five values ahead of this one when legacy playback is
-- running. Matching on the magic field works for either arity.
function SavestateTake.find(...)
  local n = select("#", ...)
  for i = 1, n do
    local v = select(i, ...)
    if type(v) == "table" and v.magic == SavestateTake.MAGIC then return v end
  end
  return nil
end

--[[ Turn a payload into the model the deck reads. `payload` may be nil, which
  is the ordinary case for every savestate written before this existed -- that
  is `none`, and it is a fact about the savestate rather than an error.

  `supported` says whether the macro binding exists at all; false makes the
  answer `unsupported` regardless of payload, because "we could not have carried
  one" and "it did not carry one" are different things to tell somebody.
]]
function SavestateTake.read(payload, supported)
  if supported == false then
    return { status = "unsupported", count = 0, rows = nil }
  end
  if payload == nil then
    return { status = "none", count = 0, rows = nil }
  end
  if type(payload) ~= "table" or payload.magic ~= SavestateTake.MAGIC then
    return { status = "corrupt", count = 0, rows = nil,
             error = "the sidecar record is not a take payload" }
  end
  if payload.version ~= SavestateTake.VERSION then
    return { status = "corrupt", count = 0, rows = nil,
             error = ("payload version %s, this build reads %d")
               :format(tostring(payload.version), SavestateTake.VERSION) }
  end
  if payload.error then
    return { status = "corrupt", count = 0, rows = nil, error = payload.error }
  end

  local take = {
    name         = payload.name,
    description  = payload.desc,
    base_frame   = payload.base,
    anchor_frame = payload.anchor_f,
    has_anchor   = payload.anchored and true or false,
    timing_key   = type(payload.tkey) == "number" and payload.tkey or 0,
    drives       = { [0] = (payload.drives or {})[0] and true or false,
                     [1] = (payload.drives or {})[1] and true or false },
    anchor       = {
      comparable   = type(payload.adiff) == "number" and type(payload.atotal) == "number",
      diff_bytes   = payload.adiff,
      total_bytes  = payload.atotal,
      first_offset = payload.afirst,
    },
  }

  local enc = payload.enc
  if type(enc) ~= "string" then
    take.status, take.count, take.error =
      "corrupt", 0, "the payload carries no encoded rows"
    return take
  end
  if type(payload.sum) == "number" and SavestateTake.checksum(enc) ~= payload.sum then
    take.status, take.count, take.error =
      "corrupt", 0, "the encoded rows do not match their checksum"
    return take
  end
  local rows, err = SavestateTake.decode_rows(enc)
  if not rows then
    take.status, take.count, take.error = "corrupt", 0, err
    return take
  end
  if type(payload.count) == "number" and payload.count ~= #rows then
    take.status, take.count, take.error = "corrupt", 0,
      ("the payload claims %d rows and decodes to %d")
        :format(payload.count, #rows)
    return take
  end

  take.rows   = rows
  take.count  = #rows
  take.status = (#rows == 0) and "empty" or "present"
  return take
end

-- The model for "nothing has been asked yet". A separate constructor rather
-- than a status somebody sets by hand, so the deck cannot be handed a bare
-- table that happens to have no rows and read it as `none`.
function SavestateTake.pending()
  return { status = "unknown", count = 0, rows = nil }
end

--[[ WHAT THE ANCHOR EVIDENCE MEANS, AND WHAT IT DOES NOT.

  `macro.anchor_diff()` compares the OPEN macro's stored anchor against a
  snapshot of the live machine right now. That comparison is only meaningful at
  SAVE time, and this is the part that is easy to get backwards: at load time
  the machine has just been replaced by the savestate, and the open macro is
  whatever the user happens to have in the editor -- comparing those two
  measures the editor's contents, not whether the carried take belongs here. So
  the number is taken when the savestate is written, when the take and the
  machine being frozen are the two things actually in question, and it travels
  with the payload.

  `[OPEN]` THE THRESHOLD IS NOT CALIBRATED, and this is stated rather than
  guessed. The binding's own doc says a bare nonzero result proves nothing --
  "the frame's own pre-step work perturbs some bytes on both sides", and it
  is the DIFFERENCE between a recording-side and a replay-side reading that
  indicts a round trip. So this reports the count and refuses to convert it into
  a verdict. Deciding what counts as "far" needs a live control run:
  scripts/probes/savestate/verify_savestate_take.lua's check 6 is where that
  number would come from, and it cannot be run from a session with no rig.

  WHAT THE DECK SHOULD SHOW. Three cases, and none of them is a green tick:

    not comparable  "no anchor" -- the take's row 0 is pinned to nothing, so
                    the rows are inputs without a start point. Show the rows,
                    say they are unanchored.
    0 bytes         the savestate was taken at the take's own anchor. Row 0 is
                    this machine state. This is the case the feature is for.
    N bytes         the savestate is somewhere else in the run from where the
                    take begins. SHOW N AND THE TOTAL, not a warning triangle:
                    the rows are still the right rows, but row 0 is not the
                    frame you just loaded, so anything that lines rows up
                    against the playhead is lining them up against the wrong
                    origin. Until the threshold above is calibrated, the honest
                    surface is the number.
]]
function SavestateTake.anchor_note(take)
  local a = (take or {}).anchor or {}
  if not a.comparable then
    return "no anchor: this take's row 0 is not pinned to any machine state"
  end
  if a.diff_bytes == 0 then
    return ("anchored here: the savestate matches this take's anchor exactly (0 of %d bytes differ)")
      :format(a.total_bytes)
  end
  return ("anchor drift: %d of %d bytes differ between this take's anchor and the state that was saved -- row 0 is not the frame you just loaded")
    :format(a.diff_bytes, a.total_bytes)
end

--[[ One sentence, always non-empty, DIFFERENT FOR EVERY STATUS. This is the
  anti-vacuity property made visible: a deck that prints this can never render
  the same blank for "nothing loaded yet", "the state had no take" and "the take
  is empty", which are the three silences that would otherwise look identical.
]]
function SavestateTake.headline(take)
  take = take or {}
  local s = take.status
  if s == "unknown" then
    return "no savestate loaded yet this session"
  elseif s == "unsupported" then
    return "this build has no macro bindings, so no savestate can carry a take"
  elseif s == "none" then
    return "this savestate carries no take"
  elseif s == "empty" then
    return "this savestate carries a take with no rows -- it was saved with an empty macro open"
  elseif s == "corrupt" then
    return "this savestate's take did not decode: " .. tostring(take.error or "unknown reason")
  elseif s == "present" then
    local n = take.count or 0
    return ('take "%s": %d row%s'):format(
      (take.name and take.name ~= "") and take.name or "untitled",
      n, n == 1 and "" or "s")
  end
  return "the take state is unset, which is itself a bug -- use SavestateTake.pending()"
end

return SavestateTake
