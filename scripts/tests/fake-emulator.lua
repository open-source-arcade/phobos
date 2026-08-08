--[[
  A stand-in for the emulator's Lua environment, so the real training
  modules can be loaded and driven off-emulator.

  Why this exists: the same stub block -- memory, emu, joypad, gui, gd,
  a globals skeleton -- was hand-written four separate times in throwaway
  scripts while chasing a per-frame allocation problem, each copy subtly
  different. Duplication that consistent is a missing fixture.

  What it unlocks: the middle tier of the test pyramid. Until now there
  were two, with nothing between them -- fast unit specs over pure
  modules, and full lemalta runs against a real emulator that take
  minutes and need a ROM. Neither can answer "is the wiring right?",
  which is where most of the awkward bugs actually live. With this plus
  scripts/app.lua (which returns rather than looping), a spec can require
  the entire application and drive frames.

  Deliberately NOT a simulator. Memory reads return a settable value,
  draws are counted, inputs are whatever a test says they are. It answers
  "does this wire up and run without exploding, and what did it call?",
  not "does Morrigan's crouching hard kick have 4 frames of startup".

  USE (always install and restore inside a test body -- every spec is
  loaded before any test runs, so installing at require time would
  clobber, and be clobbered by, whichever spec loaded last):

      local Fake = require("scripts.tests.fake-emulator")
      H.test("...", function()
        local env = Fake.install()
        ... exercise ...
        env.restore()
      end)
]]

local Fake = {}

-- SAVED AND RESTORED BY NAME, never by walking the saved table. `pairs()` never
-- visits a key whose value is nil, and offline EVERY name below starts nil --
-- so a restore loop written as `for name, v in pairs(saved)` restores nothing
-- and leaks the stub into `_G` for every spec that runs afterwards. That is the
-- exact defect fixed in timeline_spec.lua and tape_spec.lua on 2026-08-08; the
-- ipairs-over-GLOBAL_NAMES form in `restore` below is what makes it impossible
-- here. `[MEASURED 2026-08-08]`
--
-- `vsav`, `rewind`, `margin` and `spec` are the fork's own bindings. Nothing in
-- `install()` writes them -- a spec that wants the shell calls `Fake.shell()` --
-- but they are listed so that when one does, it is restored.
local GLOBAL_NAMES = {
  "memory", "emu", "joypad", "gui", "gd", "savestate", "sound", "input",
  "globals", "serialize", "training_settings", "training_settings_file",
  "player_objects", "last_dummy_dict", "alloc_profile", "display_hud",
  "display_movelist", "bit", "fba", "mame", "imgui", "canvas",
  "vsav", "rewind", "margin", "spec",
}
Fake.GLOBAL_NAMES = GLOBAL_NAMES

-- LuaJIT's bit library, in pure Lua 5.1.
--
-- The emulator runs LuaJIT, where `bit` is built in; the test runner is
-- plain Lua 5.1, where it does not exist -- and cps2-hitboxes.lua does
-- bit math on sprite addresses at load time, so without this the
-- application cannot even be required off-emulator. Correctness matters
-- more than speed here: 32 iterations per op is irrelevant in a test and
-- keeps the semantics exact (unsigned 32-bit, wrapping).
local function u32(x) return math.floor(x) % 4294967296 end

local function bitwise(a, b, op)
  a, b = u32(a), u32(b)
  local result, place = 0, 1
  for _ = 1, 32 do
    local abit, bbit = a % 2, b % 2
    if op(abit, bbit) == 1 then result = result + place end
    a, b = (a - abit) / 2, (b - bbit) / 2
    place = place * 2
  end
  return result
end

local function to_signed(x)
  x = u32(x)
  if x >= 2147483648 then return x - 4294967296 end
  return x
end

local BitLib = {}
function BitLib.band(a, b, ...)
  local r = bitwise(a, b, function(x, y) return (x == 1 and y == 1) and 1 or 0 end)
  for i = 1, select("#", ...) do r = BitLib.band(r, (select(i, ...))) end
  return to_signed(r)
end
function BitLib.bor(a, b, ...)
  local r = bitwise(a, b, function(x, y) return (x == 1 or y == 1) and 1 or 0 end)
  for i = 1, select("#", ...) do r = BitLib.bor(r, (select(i, ...))) end
  return to_signed(r)
end
function BitLib.bxor(a, b, ...)
  local r = bitwise(a, b, function(x, y) return (x ~= y) and 1 or 0 end)
  for i = 1, select("#", ...) do r = BitLib.bxor(r, (select(i, ...))) end
  return to_signed(r)
end
function BitLib.bnot(a) return to_signed(4294967295 - u32(a)) end
function BitLib.lshift(a, n) return to_signed(u32(a) * 2 ^ (n % 32)) end
function BitLib.rshift(a, n) return to_signed(math.floor(u32(a) / 2 ^ (n % 32))) end
function BitLib.arshift(a, n)
  local x = to_signed(a)
  return to_signed(math.floor(x / 2 ^ (n % 32)))
end
function BitLib.tobit(a) return to_signed(a) end
function BitLib.tohex(a, n) return string.format("%0" .. math.abs(n or 8) .. "x", u32(a)) end
Fake.bit = BitLib

-- Unknown leaf fields read as 0 rather than nil: the state readers do
-- arithmetic and comparisons on whatever they find, and a nil there
-- fails in a way that says nothing about the code under test.
local function zeros()
  return setmetatable({}, { __index = function() return 0 end })
end
Fake.zeros = zeros

-- Install stub globals. Returns an env handle: counters, knobs, and a
-- restore() that puts every global back exactly as it was.
function Fake.install(opts)
  opts = opts or {}
  local saved = {}
  for _, name in ipairs(GLOBAL_NAMES) do saved[name] = _G[name] end

  local env = {
    -- what the code under test did
    calls = { box = 0, text = 0, image = 0, line = 0, joypad_set = 0 },
    registered = {},          -- hook name -> function
    -- knobs a test can set
    memory_values = {},       -- address -> value (else `default_read`)
    default_read = opts.default_read or 0,
    inputs = {},              -- what joypad.get() reports
    frame = opts.frame or 1,
    screen_w = opts.screen_w or 384,
    screen_h = opts.screen_h or 224,
    romname = opts.romname or "vsav",
    keys = {},                -- what input.get() reports
    imgui = {                 -- what an ImGui panel drew this pass
      windows = {}, text = {}, ends = 0,
      visible = true,         -- what Begin() returns
      click = nil,            -- Button(label) returns true for this label
      toggle = {},            -- Checkbox(label) -> forced new value
      suspect_float_colour = 0,
    },
  }

  local function read(addr)
    local v = env.memory_values[addr]
    if v ~= nil then return v end
    return env.default_read
  end

  _G.memory = {
    readbyte = read, readword = read, readdword = read,
    readbytesigned = read, readwordsigned = read,
    writebyte = function(a, v) env.memory_values[a] = v end,
    writeword = function(a, v) env.memory_values[a] = v end,
    writedword = function(a, v) env.memory_values[a] = v end,
    registerexec = function() end,
    registerwrite = function() end,
    registerread = function() end,
    getregister = function() return 0 end,
  }

  _G.emu = {
    framecount = function() return env.frame end,
    screenwidth = function() return env.screen_w end,
    screenheight = function() return env.screen_h end,
    bufferwidth = function() return env.screen_w end,
    bufferheight = function() return env.screen_h end,
    -- Hook registrations are RECORDED, not run: a test asserts what the
    -- app bound, then drives those functions itself.
    registerstart  = function(fn) env.registered.start = fn end,
    registerbefore = function(fn) env.registered.before = fn end,
    registerafter  = function(fn) local p = env.registered.after; env.registered.after = fn; return p end,
    registerexit   = function(fn) env.registered.exit = fn end,
    -- frameadvance would yield in the real emulator; here it is a no-op
    -- so a test can call step() straight through without a coroutine.
    -- The macro layer picks its keymap by ROM name and hard-errors with
    -- "No module found for this emulator" if nothing matches, so the fake
    -- has to identify as the game this trainer targets.
    romname    = function() return env.romname end,
    parentname = function() return env.romname end,
    sourcename = function() return env.romname end,
    frameadvance = function() env.frame = env.frame + 1 end,
    pause = function() end,
    unpause = function() end,
    speedmode = function() end,
    registerfuncs = nil,
  }

  _G.joypad = {
    get = function() return env.inputs end,
    getdown = function() return env.inputs end,
    set = function(t) env.calls.joypad_set = env.calls.joypad_set + 1; env.last_set = t end,
  }

  _G.gui = {
    box = function() env.calls.box = env.calls.box + 1 end,
    text = function() env.calls.text = env.calls.text + 1 end,
    image = function() env.calls.image = env.calls.image + 1 end,
    drawline = function() env.calls.line = env.calls.line + 1 end,
    line = function() env.calls.line = env.calls.line + 1 end,
    drawbox = function() env.calls.box = env.calls.box + 1 end,
    register = function(fn) env.registered.gui = fn end,
    clearuncommitted = function() end,
    opacity = function() end,
    gdoverlay = function() env.calls.image = env.calls.image + 1 end,
    hirestext = function() env.calls.text = env.calls.text + 1 end,
    hiresbox = function() env.calls.box = env.calls.box + 1 end,
    hiresoverlay = function() env.calls.image = env.calls.image + 1 end,
    hiresresolution = function() return env.screen_w, env.screen_h end,
    hiresfont = function() end,
    font = function() end,
    registerhires = function(fn) env.registered.hires = fn end,
  }

  -- The image loader: real assets are read relative to cwd, which is the
  -- other reason the stack could not be loaded from an arbitrary
  -- directory. A stub sidesteps it entirely.
  _G.gd = {
    createFromPng = function() return { gdStr = function() return "PNG" end } end,
    createFromGd = function() return { gdStr = function() return "PNG" end } end,
    createFromPngStr = function() return { gdStr = function() return "PNG" end } end,
    createFromGdStr = function() return { gdStr = function() return "PNG" end } end,
    create = function() return { gdStr = function() return "PNG" end } end,
    -- Image manipulation used by the icon sheets (tech-hit-inputs.lua).
    -- No-ops: the fixture answers "does this wire up", not "is the icon
    -- cropped correctly" -- pixels are the emulator's business.
    copyResampled = function() end,
    copy = function() end,
    copyMerge = function() end,
  }

  -- AND AS A MODULE, not only as a global. `gd` is the one stub here that
  -- real code reaches through `require "gd"` (scripts/legacy/vsavscriptv2.lua)
  -- rather than off _G, and require consults package.loaded/preload -- it
  -- never sees an assignment to _G.gd.
  --
  -- This used to work by ACCIDENT and it is worth saying how, because the
  -- accident was load-bearing for months: the deleted scripts/ui/inputHistory.lua
  -- did `require "gd"` at module scope, and input_history_spec.lua preloaded a
  -- gd stub to get that far. That require populated package.loaded["gd"], the
  -- spec cleared package.preload but NOT package.loaded, and every later spec
  -- -- app_spec in particular -- silently ran on the leftover. Deleting that
  -- renderer broke five app_spec cases that had nothing to do with it.
  --
  -- Owned here now, and torn down in restore(), so no spec depends on the
  -- order specs happen to load in.

  _G.savestate = {
    create = function() return {} end,
    save = function() end,
    load = function() end,
    registersave = function(fn) env.registered.savestate_save = fn end,
    registerload = function(fn) env.registered.savestate_load = fn end,
  }
  _G.sound = { get = function() return {} end }
  -- Keyboard/hotkey polling. Returns "nothing pressed" unless a test
  -- sets env.keys, which is what hotkey-driven behaviour would key off.
  -- ImGui panels. Widget calls are RECORDED so a spec can assert what a
  -- panel drew, and the two binding quirks that bit real code are
  -- reproduced faithfully: TextColored takes 0-255 components (floats
  -- render near-black on the real thing), and Checkbox returns
  -- (changed, new_value) -- a panel that keeps only the first return has
  -- a toggle that snaps back every frame.
  _G.imgui = {
    register = function(fn) env.registered.imgui = fn end,
    Begin = function(name)
      env.imgui.windows[#env.imgui.windows + 1] = name
      return env.imgui.visible
    end,
    End = function() env.imgui.ends = env.imgui.ends + 1 end,
    Text = function(t) env.imgui.text[#env.imgui.text + 1] = tostring(t) end,
    TextColored = function(r, g, b, a, t)
      if r and (r > 0 and r <= 1) and (g or 0) <= 1 and (b or 0) <= 1 then
        env.imgui.suspect_float_colour = env.imgui.suspect_float_colour + 1
      end
      env.imgui.text[#env.imgui.text + 1] = tostring(t)
    end,
    Button = function(label)
      return env.imgui.click == label
    end,
    Checkbox = function(label, value)
      local forced = env.imgui.toggle[label]
      if forced ~= nil then return true, forced end
      return false, value
    end,
    Selectable = function() return false end,
    SliderInt = function(_, v) return false, v end,
    SliderFloat = function(_, v) return false, v end,
    InputText = function(_, v) return false, v end,
    SameLine = function() end,
    Separator = function() end,
    Spacing = function() end,
    SetNextWindowSize = function() end,
    SetNextWindowPos = function() end,
    GetMousePos = function() return 0, 0 end,
  }
  _G.canvas = {
    register = function(fn) env.registered.canvas = fn end,
    setsize = function() end, setposition = function() end,
    getsize = function() return 720, 840 end,
    getposition = function() return 0, 0 end,
  }

  _G.input = {
    get = function() return env.keys end,
    getcurrentinputform = function() return env.keys end,
    registerhotkey = function(n, fn) env.registered["hotkey" .. tostring(n)] = fn end,
  }
  -- Only install `bit` if the host lacks it: under LuaJIT the real one is
  -- faster and authoritative, and shadowing it would test the stub
  -- instead of the code.
  if _G.bit == nil then _G.bit = BitLib end
  -- FBNeo sets `fba`, and macro.lua branches on it to pick the ARCADE
  -- keymap path (macro.lua:204). Without it the single-emulator path
  -- runs, finds nothing in the deliberately-empty `single` table, and
  -- hard-errors "No module found for this emulator".
  _G.fba = true
  _G.mame = nil

  if opts.globals ~= false then
    _G.globals = Fake.globals()
  end

  local saved_gd_module = package.loaded["gd"]
  package.loaded["gd"] = _G.gd

  env.restore = function()
    package.loaded["gd"] = saved_gd_module
    for _, name in ipairs(GLOBAL_NAMES) do _G[name] = saved[name] end
  end
  return env
end

-- The globals god-object, in the shape the modules expect. Separate from
-- install() so a test can build one without the emulator stubs, or
-- replace pieces of it.
function Fake.globals()
  local g = { ui = zeros(), config = zeros(), state = zeros(),
              modules = zeros(), stats = {} }
  g.ui.gc_event = "gc_none"
  g.ui.show_menu = false
  -- options read as 1 (a valid list index) rather than 0, since several
  -- are used to index choice tables.
  g.config.options = setmetatable({}, { __index = function() return 1 end })
  g.state.game_state = zeros()
  g.state.dummy = zeros()
  g.state.pushboxes = { p1 = zeros(), p2 = zeros() }
  g.state.char_moves = { P1 = { reversals = {} }, P2 = { reversals = {} } }
  g.modules.getCharacter = function() return "Demitri" end
  return g
end

--[[ THE FORK'S OWN BINDINGS: `vsav`, `rewind` and `margin`.

  Separate from `install()` on purpose. Those three are what a STOCK FBNeo does
  not have, and half the training stack is written to notice their absence and
  degrade -- `PhaseStrip.draw` returns false without `vsav.publishedlanes`,
  `ScrubLive.ring` returns nil without `rewind.has`, `Margin.hidden_kinds`
  returns {} without `margin.layout`. A spec that got them for free could never
  exercise either side of that fork, and -- worse -- every early return is a
  path where the code AFTER it never runs. `ScrubLive.classify`'s bare-global
  crash (2026-08-08) lived entirely behind `if not ring then return nil end`:
  with no `rewind` installed, a spec calling it passes while asserting nothing.

  So a caller says which shell it wants, and the spec that drives the live draw
  path asserts the shell is actually present BEFORE asserting on the draw.

  Everything handed to a binding is RECORDED on the returned handle rather than
  dropped, because "was it published, and with what" is the question these
  specs exist to answer. Restore is `env.restore()` -- these names are in
  GLOBAL_NAMES, so `install()`'s restore already covers them.
]]
function Fake.shell(env, opts)
  opts = opts or {}
  local sh = {
    -- what a test hands the strip back through vsav.publishedlanes
    published   = { [0] = nil, [1] = nil },
    -- What the ring says it holds. `ring = false` means "this build has no
    -- rewind surface" -- an EXPLICIT nil test, not `opts.ring or {...}`, which
    -- silently reinstates the default for exactly the caller who asked for no
    -- ring. That bug wrote itself here on the first draft and made the
    -- no-rewind case in draw_path_spec assert on a rig that HAD a rewind ring.
    ring        = (opts.ring == nil) and { oldest = 1, newest = 120, count = 120 }
                  or opts.ring,
    -- what the shell reports back through margin.layout()
    hidden_kinds = opts.hidden_kinds or {},
    avail_w      = opts.avail_w or 1041,
    viewer_mode  = opts.viewer_mode or nil,
    -- what the code under test published
    config_calls = {}, legend_calls = {}, tape_calls = {}, seeks = {},
  }

  _G.vsav = {
    publishedlanes = function(player) return sh.published[player] end,
    publishlanes   = function() return true end,
    lanekinds      = function()
      return { none = 0, active = 1, recovery = 2, stun = 3 }
    end,
  }

  if sh.ring then
    _G.rewind = {
      has    = function(f)
        return f >= sh.ring.oldest and f <= sh.ring.newest
      end,
      oldest = function() return sh.ring.oldest end,
      newest = function() return sh.ring.newest end,
      count  = function() return sh.ring.count end,
      seek   = function(f) sh.seeks[#sh.seeks + 1] = f; return true end,
      seeknearest = function(f) sh.seeks[#sh.seeks + 1] = f; return f end,
    }
  end

  _G.margin = {
    layout = function()
      return { hidden_kinds = sh.hidden_kinds,
               avail = { w = sh.avail_w, h = 120 },
               viewer_mode = sh.viewer_mode,
               regions = {} }
    end,
    publishedconfig = function() return {} end,
    publishconfig = function(p) sh.config_calls[#sh.config_calls + 1] = p end,
    publish       = function(p) sh.legend_calls[#sh.legend_calls + 1] = p end,
    publishtape   = function(p) sh.tape_calls[#sh.tape_calls + 1] = p end,
  }

  if env then env.shell = sh end
  return sh
end

--[[ STRICT GLOBALS -- the generic catcher for the defect class C5 named.

  `ScrubLive.classify` referenced `PhaseFeed` as a BARE GLOBAL. Offline and on
  the emulator alike that reads nil, so the next index raised -- on every drawn
  frame, while the suite sat green at 1558, because a bare global is invisible
  to `luac -p`, to a linter this repo does not run, and to any spec that does
  not execute that exact line.

  A missing `local X = require ...` is not a typo class you can grep for: the
  name is spelled correctly everywhere, and the file even has the require --
  just inside one function. What IS mechanically detectable is the READ: a
  global that is not present in `_G` at the moment it is read.

  So this puts an `__index` on `_G` that RAISES on any absent-global read, and
  a caller wraps the code path it wants held to that standard:

      local strict = Fake.strict_globals{ "spec" }
      local ok, err = pcall(PhaseStrip.draw)
      strict.restore()
      H.assert.ok(ok, tostring(err))

  THE ALLOWLIST IS FOR NAMES READ TO TEST THEIR OWN ABSENCE -- `type(vsav) ==
  "table"` is a legitimate read of a global that may not exist, and this repo
  does it deliberately at every fork boundary. Those return nil as usual. Every
  OTHER absent name raises, naming itself.

  Restore puts the previous metatable back, whatever it was; `_G` normally has
  none, and a strict block that leaked one would break every later spec.
]]
function Fake.strict_globals(allow)
  local allowed = {}
  for _, n in ipairs(allow or {}) do allowed[n] = true end
  local prev_mt = getmetatable(_G)
  local handle = { allowed = allowed, reads = {} }
  setmetatable(_G, {
    __index = function(_, k)
      if allowed[k] then return nil end
      handle.reads[#handle.reads + 1] = k
      error("bare global read: '" .. tostring(k)
        .. "' is nil. A module-level `local " .. tostring(k)
        .. " = require ...` is missing, or the require is function-local while "
        .. "another function in the same file reads the same name.", 2)
    end,
  })
  handle.restore = function() setmetatable(_G, prev_mt) end
  return handle
end

-- Forget cached copies of the given modules so the next require rebuilds
-- them against the stubs currently installed. Module state is per-load,
-- so a spec that loads the app must not inherit another spec's copy.
function Fake.unload(...)
  local n = select("#", ...)
  for i = 1, n do
    local prefix = select(i, ...)
    for name in pairs(package.loaded) do
      if name == prefix or name:sub(1, #prefix + 1) == prefix .. "." then
        package.loaded[name] = nil
      end
    end
  end
end

return Fake
