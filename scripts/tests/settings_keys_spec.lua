--[[
  THE CHECK WHOSE ABSENCE LET THE WHOLE SETTINGS MESS ACCUMULATE.

    lua scripts/tests/run.lua        # run from the repo root

  PASS: the whole suite green, including the `settings:` cases below. A wrong
  result is recognisable: each failure names the exact key and the two values
  that disagree, e.g.

    settings: display_movelist -- tree.lua passes 1, config.lua declares false

  WHAT IT GUARDS, and why each half is here rather than in prose:

  1. EVERY KEY A tree.lua WIDGET NAMES IS DECLARED IN config.lua. Five were
     not (`display_pb_counter`, `show_curse_timer`, `show_damage_calc`,
     `show_gc_trainer`, and `show_ground_special` which has a reader and no
     row), so on a clone with no training_settings.json they were `nil`.
  2. EVERY KEY config.lua DECLARES IS REACHED BY SOMETHING -- a widget row or
     an executable line somewhere in scripts/. 34 keys were not, and they had
     been dead long enough that their menu rows were deleted around them.
  3. A CHECKBOX KEY IS A REAL BOOLEAN. This is A1's root cause: `0` is TRUTHY
     in Lua, so a key declared `0` drew YES and, worse, `:reset()` assigned `0`
     verbatim and navigation.lua saved it immediately. 26 of 47 checkbox rows
     were in that state.
  4. THE WIDGET'S OWN `default_value` LITERAL AGREES WITH config.lua. Since
     2026-08-08 `:reset()` reads config.lua (scripts/ui/menu/defaults.lua), so
     a disagreeing literal is inert -- which is exactly why it needs a check.
     Inert-and-wrong is the "looks like data, says nothing" failure: the next
     reader of tree.lua believes the literal.
  5. A LIST ROW'S DECLARED DEFAULT IS A VALID INDEX. `pb_type_rec` was `0`
     against a 1-based list, and list.lua concatenates `tostring(list[i])` --
     so that row drew the literal text "nil" on a fresh install.

  THE WIDGET CALLS ARE READ OUT OF tree.lua's SOURCE, not listed here. A list
  typed into a spec goes stale the first time a row is added, which is the case
  that has to fail. Same argument as phase_strip_spec's model-label sweep.

  PERTURBATIONS CONFIRMED TO FAIL (2026-08-08, each applied and reverted):

    1. `scripts/config.lua`: put `show_pb_timer = 0` back.
       -> "settings: every checkbox row's key is a real boolean in config.lua"
          FAILS with `show_pb_timer is declared as number 0`. This is A1
          itself; without this case the bug is invisible to the suite.

    2. `scripts/ui/menu/tree.lua`: put `"display_movelist", 1,` back.
       -> "settings: every widget default_value literal agrees with config.lua"
          FAILS. Case 4.

    3. `scripts/config.lua`: delete `display_pb_counter = false,`.
       -> "settings: every key a menu widget names is declared in config.lua"
          FAILS. Case 1.

    4. `scripts/config.lua`: add `a_key_nothing_reads = false,`.
       -> "settings: every key config.lua declares is reached by something"
          FAILS. Case 2.

    5. `scripts/ui/menu/defaults.lua`: read `config.default_training_settings`
       instead of `config.declared_defaults`.
       -> "settings: Defaults reads a COPY, not the live settings table" FAILS.
          That is the aliasing trap in app.lua:52 -- reset would hand back the
          value it is replacing and silently do nothing.
]]

local H = require("harness")
local config = require("scripts.config")
local Defaults = require("scripts.ui.menu.defaults")
local VideoLayers = require("scripts.trainers.vsav-video-layers")
local HudTrainer = require("scripts.trainers.vsav-hud-elements")

local DECLARED = config.declared_defaults
local TREE_PATH = "scripts/ui/menu/tree.lua"

-- --------------------------------------------------------------- the parse --

local function read(path)
  local fh = io.open(path, "r")
  -- NOT a skip. A sweep whose input is missing must fail loudly, or it reports
  -- "nothing to check" and reads exactly like a pass.
  H.assert.ok(fh ~= nil, "cannot read " .. path .. " (run specs from the repo root)")
  local s = fh:read("*a")
  fh:close()
  return s
end

-- Split a widget call's argument text at TOP-LEVEL commas. Naive `gmatch` on
-- commas is wrong here: half these calls pass a table constructor or a nested
-- call, and one spans four lines.
local function split_args(s)
  local out, depth, buf, i = {}, 0, {}, 1
  local quote = nil
  while i <= #s do
    local c = s:sub(i, i)
    if quote then
      if c == "\\" then buf[#buf + 1] = c; i = i + 1; c = s:sub(i, i)
      elseif c == quote then quote = nil end
      buf[#buf + 1] = c
    elseif c == '"' or c == "'" then
      quote = c; buf[#buf + 1] = c
    elseif c == "(" or c == "{" or c == "[" then
      depth = depth + 1; buf[#buf + 1] = c
    elseif c == ")" or c == "}" or c == "]" then
      depth = depth - 1; buf[#buf + 1] = c
    elseif c == "," and depth == 0 then
      out[#out + 1] = table.concat(buf); buf = {}
    else
      buf[#buf + 1] = c
    end
    i = i + 1
  end
  out[#out + 1] = table.concat(buf)
  for k, v in ipairs(out) do out[k] = (v:gsub("^%s+", ""):gsub("%s+$", "")) end
  return out
end

-- Every `Widgets.<kind>_menu_item(...)` call in tree.lua, with its arguments.
local function widget_calls()
  local src = read(TREE_PATH)
  local out = {}
  local pos = 1
  while true do
    local s, e, kind = src:find("Widgets%.([%a_]+)_menu_item%s*%(", pos)
    if not s then break end
    -- Walk forward to the matching close paren, respecting strings.
    local depth, i, quote = 1, e + 1, nil
    while i <= #src and depth > 0 do
      local c = src:sub(i, i)
      if quote then
        if c == "\\" then i = i + 1
        elseif c == quote then quote = nil end
      elseif c == '"' or c == "'" then quote = c
      elseif c == "(" then depth = depth + 1
      elseif c == ")" then depth = depth - 1 end
      i = i + 1
    end
    local _, line_no = src:sub(1, s):gsub("\n", "")
    out[#out + 1] = {
      kind = kind,
      line = line_no + 1,
      args = split_args(src:sub(e + 1, i - 2)),
    }
    pos = i
  end
  return out
end

-- A literal argument as a Lua value, plus whether it WAS a literal at all.
-- `S.menu.descriptions.X` and `training_settings` are expressions, not values.
local function literal(text)
  if text == nil then return nil, false end
  if text == "true" then return true, true end
  if text == "false" then return false, true end
  local n = tonumber(text)
  if n then return n, true end
  local q = text:match('^"([^"]*)"$')
  if q then return q, true end
  return nil, false
end

-- Which argument slot holds the reset default, per widget kind.
local DEFAULT_SLOT = { checkbox = 4, integer = 7, list = 5 }

-- The rows tree.lua builds by NAME, plus the two categories it generates from
-- a module's MENU_ITEMS (Video layers and the HUD elements). Those are real
-- menu rows bound to real settings keys and a source scan cannot see them.
local function menu_rows()
  local rows = {}
  for _, call in ipairs(widget_calls()) do
    if call.args[2] == "training_settings" then
      local key, is_lit = literal(call.args[3])
      if is_lit and type(key) == "string" then
        local slot = DEFAULT_SLOT[call.kind]
        local dv, dv_is_lit = nil, false
        if slot then dv, dv_is_lit = literal(call.args[slot]) end
        rows[#rows + 1] = {
          key = key, kind = call.kind, line = call.line,
          default = dv, default_is_literal = dv_is_lit,
          list_text = call.kind == "list" and call.args[4] or nil,
        }
      elseif is_lit then
        -- A LITERAL that is not a string in the property_name slot is the
        -- tree.lua:280 defect: `training_settings, 1,
        -- "use_character_specific_slots"` wrote training_settings[1] and
        -- never touched the real key.
        rows[#rows + 1] = { key = nil, kind = call.kind, line = call.line,
                            bad_property = call.args[3] }
      else
        -- An EXPRESSION is a generated row -- Tree.video_category() loops over
        -- a module's MENU_ITEMS. Those keys are swept below from the modules
        -- themselves, which is stronger than reading them out of the source.
        -- Recorded so a NEW dynamic form cannot slip past unswept.
        rows[#rows + 1] = { key = nil, kind = call.kind, line = call.line,
                            dynamic_property = call.args[3] }
      end
    end
  end
  for _, item in ipairs(VideoLayers.MENU_ITEMS) do
    rows[#rows + 1] = { key = item.option, kind = "list", line = 0,
                        generated = "VideoLayers.MENU_ITEMS" }
  end
  for _, item in ipairs(HudTrainer.MENU_ITEMS) do
    rows[#rows + 1] = { key = item.option, kind = "list", line = 0,
                        generated = "HudTrainer.MENU_ITEMS" }
  end
  return rows
end

local ROWS = menu_rows()

-- ------------------------------------------------------------ non-vacuity --

H.test("settings: the source scan really found the menu", function()
  -- 0 rows passes every case below by saying nothing, which is exactly what a
  -- scan whose pattern stopped matching looks like.
  H.assert.ok(#ROWS >= 90, ("the scan found %d widget rows"):format(#ROWS))
  local kinds = {}
  for _, r in ipairs(ROWS) do kinds[r.kind] = (kinds[r.kind] or 0) + 1 end
  H.assert.ok((kinds.checkbox or 0) >= 40,
              ("checkbox rows found: %d"):format(kinds.checkbox or 0))
  H.assert.ok((kinds.list or 0) >= 30,
              ("list rows found: %d"):format(kinds.list or 0))
  H.assert.ok((kinds.integer or 0) >= 5,
              ("integer rows found: %d"):format(kinds.integer or 0))
end)

H.test("settings: gate -- the parser splits a real widget call correctly",
function()
  -- Make the instrument fail once, on input whose answer is known by hand.
  local a = split_args('S.menu.labels.X, training_settings, "k", false, S.d.Y')
  H.assert.eq(#a, 5)
  H.assert.eq(a[3], '"k"')
  H.assert.eq(a[4], "false")
  -- The case a comma-splitter gets wrong: a nested call and a table.
  local b = split_args('f(1, 2), training_settings, "k", {3, 4}, g("a,b")')
  H.assert.eq(#b, 5, "nested commas must not split")
  H.assert.eq(b[4], "{3, 4}")
end)

-- --------------------------------------------- 0. no row is miswired at all --

H.test("settings: every widget row names its key as a string", function()
  local dynamic = 0
  for _, r in ipairs(ROWS) do
    H.assert.ok(r.bad_property == nil,
      ("tree.lua:%d passes %s in the property_name slot -- that row writes " ..
       "training_settings[%s] and never touches a setting")
      :format(r.line, tostring(r.bad_property), tostring(r.bad_property)))
    if r.dynamic_property then
      -- The ONLY dynamic form this spec knows how to sweep from the other
      -- side. A new one would silently escape every case below.
      H.assert.eq(r.dynamic_property, "item.option",
        ("tree.lua:%d builds a key as %s -- this spec can only sweep " ..
         "`item.option` rows (via a module's MENU_ITEMS); teach it the new form")
        :format(r.line, tostring(r.dynamic_property)))
      dynamic = dynamic + 1
    end
  end
  H.assert.ok(dynamic >= 2,
              ("the generated rows are really present (%d)"):format(dynamic))
end)

-- ------------------------------------- 1. every row's key exists in config --

H.test("settings: every key a menu widget names is declared in config.lua",
function()
  for _, r in ipairs(ROWS) do
    if r.key then
      H.assert.ok(DECLARED[r.key] ~= nil,
        ("%s has a menu row (%s) but no scripts/config.lua default -- it is " ..
         "nil on a clone with no training_settings.json")
        :format(r.key, r.generated or (TREE_PATH .. ":" .. r.line)))
    end
  end
end)

-- ------------------------------------------- 3. a checkbox key is a boolean --

H.test("settings: every checkbox row's key is a real boolean in config.lua",
function()
  -- A1. `0` is TRUTHY in Lua, so a number here draws YES and reset writes it
  -- back and saves. 14 rows passed `0` plainly meaning "off".
  local n = 0
  for _, r in ipairs(ROWS) do
    if r.kind == "checkbox" and r.key then
      local v = DECLARED[r.key]
      H.assert.eq(type(v), "boolean",
        ("%s drives a checkbox (%s:%d) but config.lua declares it as %s %s")
        :format(r.key, TREE_PATH, r.line, type(v), tostring(v)))
      n = n + 1
    end
  end
  H.assert.ok(n >= 40, ("checkbox keys checked: %d"):format(n))
end)

H.test("settings: gate -- `0` really is truthy, which is why case 3 exists",
function()
  local zero = 0
  local drawn_as_yes = false
  if zero then drawn_as_yes = true end
  H.assert.eq(drawn_as_yes, true, "0 must be truthy or this whole spec is moot")
  H.assert.eq(type(0), "number")
end)

-- ------------------------------ 4. the widget's literal agrees with config --

H.test("settings: every widget default_value literal agrees with config.lua",
function()
  local n = 0
  for _, r in ipairs(ROWS) do
    if r.key and r.default_is_literal and DECLARED[r.key] ~= nil then
      H.assert.eq(r.default, DECLARED[r.key],
        ("%s -- %s:%d passes %s, config.lua declares %s")
        :format(r.key, TREE_PATH, r.line, tostring(r.default),
                tostring(DECLARED[r.key])))
      n = n + 1
    end
  end
  H.assert.ok(n >= 50, ("literals compared: %d"):format(n))
end)

-- ------------------------------ 5. a list default is a valid index for it --

H.test("settings: a list row's declared default indexes its own list",
function()
  -- list.lua draws `tostring(self.list[i])`, so an out-of-range index renders
  -- the literal text "nil". `pb_type_rec = 0` did that on every fresh install.
  local lists = {
    pb_type = 6, pb_type_rec = 6, gc_freq = 5, block_chance = 5,
    guard = 4, recording_slot = 6, roll_direction = nil,
  }
  local n = 0
  for key, len in pairs(lists) do
    if len then
      local v = DECLARED[key]
      H.assert.eq(type(v), "number", key .. " must be a list index")
      H.assert.ok(v >= 1 and v <= len,
        ("%s = %s is outside 1..%d, so its row draws \"nil\"")
        :format(key, tostring(v), len))
      n = n + 1
    end
  end
  H.assert.ok(n >= 6, ("list defaults checked: %d"):format(n))
end)

-- ------------------------------------ 2. nothing in config.lua is unreachable --

-- Keys with no widget row and no literal reader, kept deliberately. Each one
-- is a DECISION someone has to make, not an oversight -- naming them here is
-- what makes the exemption visible instead of the check being weakened.
local EXEMPT = {
  -- The palette-swap feature was never implemented. docs/feature-inventory.md
  -- records it as intended and todo.txt still asks for it, so deleting the
  -- keys would delete the request. -> decide: implement or drop.
  enable_custom_palette = "palette swap never implemented (Step 1a)",
  p1_char_palette = "palette swap never implemented (Step 1a)",
  p2_char_palette = "palette swap never implemented (Step 1a)",
  -- Read by string concatenation, so a literal sweep cannot see them:
  -- vsav-video-layers.lua:330 ("video_hide_scroll" .. n) and :341
  -- ("video_hide_band" .. n). They DO have generated menu rows and are
  -- matched by the row sweep above; this list is only for the reader sweep.
}

local function all_lua_sources()
  local out = {}
  local pipe = io.popen("find scripts legacy archive -name '*.lua' 2>/dev/null")
  H.assert.ok(pipe ~= nil, "cannot list sources")
  for path in pipe:lines() do
    if path ~= "scripts/config.lua" and not path:match("^scripts/i18n/") then
      out[#out + 1] = path
    end
  end
  pipe:close()
  H.assert.ok(#out >= 200,
              ("the source list is real (%d files)"):format(#out))
  return out
end

-- Every EXECUTABLE line of every source, concatenated once.
--
-- BLOCK COMMENTS ARE STRIPPED TOO, and that is not tidiness. Dropping only
-- lines that begin `--` leaves the BODY of a long-bracket comment in the text,
-- and this repo's comments are long and name settings keys constantly --
-- including this spec's own PERTURBATIONS list, which names the key the gate
-- below invents. `[MEASURED 2026-08-08]` perturbation 4 PASSED for exactly
-- that reason: an unread key added to config.lua was "found" in a comment
-- describing the test for unread keys. A sweep that counts prose as a reader
-- cannot find a dead key, which is the one thing it is for.
local function executable_text()
  local buf = {}
  for _, path in ipairs(all_lua_sources()) do
    local fh = io.open(path, "r")
    if fh then
      local in_block = false
      for line in fh:lines() do
        if in_block then
          local close = line:find("%]%]")
          if close then in_block = false; buf[#buf + 1] = line:sub(close + 2) end
        else
          local open = line:find("%-%-%[%[")
          if open then
            local head = line:sub(1, open - 1)
            local rest = line:sub(open + 4)
            local close = rest:find("%]%]")
            if close then
              buf[#buf + 1] = head .. rest:sub(close + 2)
            else
              in_block = true
              buf[#buf + 1] = head
            end
          elseif not line:match("^%s*%-%-") then
            -- A trailing `-- comment` on a code line is left alone: it is
            -- rare for a key to appear only there, and cutting at `--` would
            -- mangle a string containing it.
            buf[#buf + 1] = line
          end
        end
      end
      fh:close()
    end
  end
  return table.concat(buf, "\n")
end

H.test("settings: every key config.lua declares is reached by something",
function()
  local rows_by_key = {}
  for _, r in ipairs(ROWS) do if r.key then rows_by_key[r.key] = true end end
  local text = executable_text()
  local checked, orphans = 0, {}
  for key in pairs(DECLARED) do
    checked = checked + 1
    if not rows_by_key[key] and not EXEMPT[key] then
      -- A word-boundary match: `counter_attack` must not be satisfied by
      -- `counter_attack_button`, which is a different, live key.
      if not text:find("[^%w_]" .. key .. "[^%w_]") then
        orphans[#orphans + 1] = key
      end
    end
  end
  H.assert.ok(checked >= 100, ("keys checked: %d"):format(checked))
  table.sort(orphans)
  H.assert.eq(#orphans, 0,
    ("config.lua declares %d key(s) with no menu row and no reader: %s -- " ..
     "delete them, or name them in this spec's EXEMPT table with the reason")
    :format(#orphans, table.concat(orphans, ", ")))
end)

H.test("settings: gate -- the reader sweep catches a key nothing reads",
function()
  -- Make it fail once. The sweep above passing on a clean tree is
  -- indistinguishable from a sweep whose pattern matches nothing.
  local text = executable_text()
  -- Built by concatenation on purpose: written as a literal it would appear in
  -- THIS file, which the sweep reads, and the gate would fail for the one
  -- reason that proves nothing.
  local invented = "a_key_nothing" .. "_reads_zzz"
  H.assert.eq(text:find("[^%w_]" .. invented .. "[^%w_]"), nil,
              "the invented key must not be found")
  H.assert.ok(text:find("[^%w_]display_hud[^%w_]") ~= nil,
              "a key that IS read must be found -- otherwise the sweep is inert")
end)

-- ------------------------------------------------- the defaults resolution --

H.test("settings: Defaults prefers config.lua over the widget's argument",
function()
  local saved = training_settings
  training_settings = { display_movelist = true }
  H.assert.eq(Defaults.of(training_settings, "display_movelist", 1), false,
              "config.lua's declared false must win over the widget's 1")
  training_settings = saved
end)

H.test("settings: Defaults falls back for a table that is not the settings",
function()
  local saved = training_settings
  training_settings = {}
  local other = { display_movelist = true }
  H.assert.eq(Defaults.of(other, "display_movelist", "fallback"), "fallback",
              "a widget bound elsewhere must not inherit a settings default")
  H.assert.eq(Defaults.of(training_settings, "not_a_declared_key", 7), 7)
  training_settings = saved
end)

H.test("settings: Defaults reads a COPY, not the live settings table",
function()
  -- THE ALIASING TRAP. app.lua:52 binds the live global to
  -- config.default_training_settings and training_data.lua merges the JSON
  -- into it, so that table stops holding defaults the moment the game starts.
  -- Reading it would make reset a silent no-op.
  local saved = training_settings
  training_settings = config.default_training_settings
  local before = Defaults.declared.display_movelist
  training_settings.display_movelist = "user changed this"
  H.assert.eq(Defaults.of(training_settings, "display_movelist", nil), before,
              "the declared default must survive a write to the live table")
  training_settings.display_movelist = before
  training_settings = saved
  H.assert.ok(Defaults.declared ~= config.default_training_settings,
              "declared_defaults must be a different table")
end)

H.test("settings: a checkbox reset can never produce a truthy number",
function()
  -- The destructive half of A1: navigation.lua saves immediately after reset,
  -- so a `0` written here reached training_settings.json.
  local checkbox = require("scripts.ui.menu.widgets.checkbox")
  local saved = training_settings
  training_settings = {}
  local obj = { some_undeclared_key = true }
  local w = checkbox("row", obj, "some_undeclared_key", 0, "")
  w:reset()
  H.assert.eq(obj.some_undeclared_key, false,
              "a `0` fallback must reset to false, not to a truthy 0")
  H.assert.eq(type(obj.some_undeclared_key), "boolean")
  training_settings = saved
end)

H.test("settings: a list reset refuses an out-of-range declared default",
function()
  local list = require("scripts.ui.menu.widgets.list")
  local saved = training_settings
  training_settings = {}
  local obj = { k = 3 }
  local w = list("row", obj, "k", { "a", "b" }, 2)
  obj.k = 99
  w:reset()
  H.assert.eq(obj.k, 2, "reset must land on a drawable index")
  training_settings = saved
end)
