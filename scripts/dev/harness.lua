--[[
  Shared scaffolding for dev-script harnesses.

  Seven harness scripts (three written today, four already in fbneo-rr's
  dev-scripts/) each hand-rolled the same three things: joypad-key discovery, a
  quarter-circle input program, and a log helper. That duplication was the small
  problem.

  The expensive one was the absence of PRECONDITIONS. Three runs today reported
  confident conclusions from a rig where the assumed character wasn't loaded and
  no input ever landed:

    * A hand-written char_id table said P1 was Morrigan. The authoritative
      mapping in scripts/utilities/game_memory.lua says 0x01 is Demitri and 0x05
      is Morrigan -- the run had Demitri, so Morrigan's handlers were armed while
      Demitri's inputs were driven.
    * The driven quarter-circle produced no special at all: ACTION_SUB_STATE
      never reached 0x0E and meter never moved. The comparison it fed was
      therefore meaningless, but it still printed a verdict.

  So this module leads with assertions that abort loudly, and reuses
  game_memory.get_character rather than restating the id table. A harness that
  cannot verify its own preconditions should stop, not produce numbers.
]]

local MemoryMap  = require 'scripts.state.memory-map'
local gameMemory = require 'scripts.utilities.game_memory'
local GamePhase  = require 'scripts.state.game-phase'

local Harness = {}

-- Character name -> the two-letter code used by the breakpoint catalogue and
-- the annotation labels (MO_ShadowBlade_Attempt). Names come from
-- game_memory's CHARACTER_NAMES, so this maps between the two vocabularies
-- rather than introducing a third.
Harness.CODE_FOR = {
  ["Bulleta"] = "BU", ["Demitri"] = "DE", ["Gallon"] = "GA", ["Victor"] = "VI",
  ["Zabel"] = "ZA",   ["Morrigan"] = "MO", ["Anakaris"] = "AN", ["Felicia"] = "FE",
  ["Bishamon"] = "BI", ["Aulbath"] = "AU", ["Sasquatch"] = "SA", ["Q-Bee"] = "QB",
  ["Lei-Lei"] = "LE", ["Lilith"] = "LI",  ["Jedah"] = "JE",   ["Oboro"] = "OB",
}

-- ---------------------------------------------------------------------
-- Logging
-- ---------------------------------------------------------------------

-- Returns log(msg). FBNeo chdir()s to the script's own directory, so a relative
-- name lands beside the harness -- which is where lemalta's --log resolves it.
function Harness.logger(filename)
  local fh = io.open(filename, "w")
  return function(s)
    if fh then fh:write(s .. "\n"); fh:flush() end
    print(s)
  end
end

-- ---------------------------------------------------------------------
-- The run: declare preconditions, then measure
-- ---------------------------------------------------------------------
--
-- A precondition that only logs is half a verb. lemalta polls the harness log
-- for a completion marker and, when it finds one, parses
-- "SUMMARY: <n> passed, <n> failed" to decide pass/fail. So a failed
-- precondition should emit BOTH and stop -- otherwise the harness runs on
-- against a rig it already knows is wrong, and lemalta sits through the whole
-- timeout before reporting nothing useful.
--
--   local run = Harness.begin{
--     log = "bp_variant.log", marker = "BP_VARIANT_DONE",
--     require = { character = {[1] = "MO"}, in_match = true, inputs = true },
--   }
--   if not run then return end          -- aborted; marker + SUMMARY already written
--
-- Returns a run table on success, or nil having already written the failure.

local function emit_summary(log, marker, passed, failed)
  log(string.format("SUMMARY: %d passed, %d failed", passed, failed))
  log(marker)
end

-- ---------------------------------------------------------------------
-- Locating savestates
-- ---------------------------------------------------------------------
--
-- THE PROCESS HAS TWO WORKING DIRECTORIES, AND WHICH ONE YOU GET DEPENDS ON
-- WHEN YOU ASK. Both halves of this were measured, not reasoned about
-- (scripts/probes/savestate/verify_savestate_paths.lua pins the first, and the second was
-- established by an offscreen probe that io.open'd the same seven spellings at
-- script-load time and again from inside a frameskip callback):
--
--   * At LOAD time, cwd is the script's own directory. FBNeo chdir()s there
--     before running a script, and scripts/ is a symlink (fbneo-rr/scripts ->
--     phobos/scripts). Wine resolves ".." lexically against the DOS cwd string
--     rather than through the symlink's physical target, so
--     "../dev-scripts/savestates/" names fbneo-rr's directory, not phobos's.
--     Both exist -- fbneo-rr's is a symlink to phobos's -- so it works.
--
--   * From inside a CALLBACK (the frameskip tick stream, where every per-rep
--     savestate reload happens), cwd is the CHECKOUT ROOT. FBNeo does not hold
--     the script's directory beyond the load. Every "../"-prefixed spelling
--     above fails there; "dev-scripts/savestates/" is the one that works.
--
-- That difference silently broke every reload after the first: the path was
-- resolved once at load time and reused per rep, so reps 2..N loaded nothing
-- and measured the tail of rep 1 while reporting success. Hence two rules
-- here. Roots cover BOTH cwds, and resolution happens at CALL time, never
-- cached -- a path resolved in one context is not a fact about the other.
--
-- Absolute paths work from either (verified for POSIX and DOS spellings), so
-- VSAV_SAVESTATE_DIR is the escape hatch for a checkout laid out differently;
-- the env does reach the emulator through Wine.
--
-- AND THERE IS A THIRD VARIABLE: HOW DEEP THE SCRIPT ITSELF SITS. Because the
-- load-time cwd is the SCRIPT'S OWN directory, every "../" spelling above is
-- really "../" times the script's depth below the checkout root. This list used
-- to be six literals, all written for a script at `scripts/`, which was true of
-- every probe until they moved into `scripts/probes/<subject>/` -- two levels
-- deeper, so every one of them missed by exactly two.
--
-- That failure is quiet in the worst way: `savestate` is optional in
-- Dev.begin, so a probe that cannot find its state does not stop, it measures
-- whichever character happened to already be loaded. Same shape as the
-- two-cwd bug above, same cost.
--
-- So the roots are GENERATED for every depth we could plausibly be run from
-- rather than enumerated for one. Depth 0 is the checkout root (the callback
-- cwd), 1 is `scripts/`, 3 is `scripts/probes/<subject>/`; the extra rungs are
-- free, since a root that does not exist simply fails its readable() probe.
Harness.STATE_DEPTH = 5

local function build_state_roots()
  local roots = {}
  -- The canonical store, nearest depth first. At each depth, two spellings:
  -- the in-checkout path (which at depth 1 lands on fbneo-rr's dev-scripts, a
  -- symlink to phobos's), and the sibling-checkout path for when cwd is inside
  -- fbneo-rr proper.
  for up = 0, Harness.STATE_DEPTH do
    local dots = string.rep("../", up)
    roots[#roots + 1] = dots .. "dev-scripts/savestates/"
    roots[#roots + 1] = dots .. "../phobos/dev-scripts/savestates/"
  end
  -- LAST RESORT, at every depth: the in-app savestate library
  -- (savestate-library.json), which catalogues its own copies of these files.
  -- A separate system with a separate owner -- the app writes here -- so it
  -- comes after every canonical spelling, never interleaved with them. The
  -- ordering is pinned by a spec: interleaving would silently start reading
  -- someone else's copies whenever both happened to exist.
  for up = 0, Harness.STATE_DEPTH do
    roots[#roots + 1] = string.rep("../", up) .. "savestates/vsavj/savestates/"
  end
  return roots
end

Harness.STATE_ROOTS = build_state_roots()

local function readable(path)
  local fh = io.open(path, "rb")
  if not fh then return false end
  fh:close()
  return true
end

-- Roots in probe order, with the env override ahead of everything. Built per
-- call rather than at require time so a test (or a caller) can set the env and
-- have it take effect, and so STATE_ROOTS stays the plain readable list above.
local function state_roots()
  local roots = {}
  local dir = os.getenv("VSAV_SAVESTATE_DIR")
  if dir and dir ~= "" then
    roots[1] = dir:sub(-1) == "/" and dir or (dir .. "/")
  end
  for _, r in ipairs(Harness.STATE_ROOTS) do roots[#roots + 1] = r end
  return roots
end

-- Accepts a bare character slug ("morrigan"), a bare filename
-- ("vsavj_p1_morrigan.fs"), or a path containing a separator (tried as written
-- first). Returns a path that is readable RIGHT NOW -- see the two-cwd note
-- above; do not cache the result across a callback boundary -- or nil plus an
-- error naming every candidate tried.
function Harness.state_path(name)
  if type(name) ~= "string" or name == "" then
    return nil, "savestate: expected a name, got " .. tostring(name)
  end

  local file = name
  local tried = {}
  if name:find("[/\\]") then
    -- An explicit path is honoured when it works. When it does not, it is far
    -- more likely to be the 26 scripts' hardcoded "../dev-scripts/savestates/…"
    -- being read from the wrong cwd than a genuinely absent file, so fall
    -- through to the roots with its basename rather than giving up.
    if readable(name) then return name end
    tried[1] = name
    file = name:match("([^/\\]+)$") or name
  elseif not name:find("%.fs$") then
    file = "vsavj_p1_" .. name .. ".fs"
  end

  for _, root in ipairs(state_roots()) do
    local candidate = root .. file
    if readable(candidate) then return candidate end
    tried[#tried + 1] = candidate
  end
  return nil, string.format("savestate '%s' not found; tried: %s",
                            file, table.concat(tried, ", "))
end

--[[ Where a picture from this run belongs: captures/<subject>/<name>.

  SAME TWO-CWD PROBLEM AS state_path, SAME ANSWER -- return an ABSOLUTE path
  and stop navigating. FBNeo chdir()s to the running script's directory, so a
  relative path lands beside the .lua, which is how a 3.3 MB BMP came to sit in
  scripts/probes/engine/. And `..` is not the way out: gui.savescreenshot
  refuses it, because Wine resolves `..` LEXICALLY and a `..` path is already
  how one sweep in this workspace measured a character that was never loaded.

  `subject` names a directory under captures/ and mirrors scripts/probes/<subject>/
  exactly, so a capture is findable from the probe that made it without a lookup
  table. Defaults to "manual".

  THE DIRECTORY MUST ALREADY EXIST. Lua has no mkdir, and os.execute under Wine
  is a different filesystem namespace from the one this function reasons about.
  captures/ is committed with its subdirectories for that reason -- see
  captures/README.md. An unknown subject is REFUSED rather than silently
  redirected to the root, because a capture written somewhere other than where
  the caller asked is worse than one that did not happen: it gets found later
  and attributed to the wrong run.

  Returns (path, nil), or (nil, err) naming what was tried.
]]
Harness.CAPTURE_SUBJECTS = {
  anim = true, blockstun = true, css = true, engine = true, hitbox = true,
  macro = true, manual = true, moves = true, physics = true,
  savestate = true, video = true, wakeup = true,
}

-- FOUND BY PROBING FOR A MARKER, not computed -- the same shape state_path
-- uses, for the same reason: the cwd depends on which script FBNeo chdir()'d
-- to, so the depth is not knowable in advance. captures/README.md is the
-- marker because it is committed and it is the file that explains the
-- directory, so it cannot drift away from what it marks.
--
-- The result is RELATIVE (a "../" chain). That is fine and it is what
-- STATE_ROOTS returns too -- io.open and fopen both handle it. It is only
-- unsafe when a SYMLINK sits in the chain, because Wine resolves ".."
-- lexically; captures/ is a real directory in this repo, and the savestate
-- incident that hazard comes from was a symlinked savestates/ being read
-- through, which is a different path and a different operation.
local function capture_root()
  local dir = os.getenv("VSAV_CAPTURE_DIR")
  if dir and dir ~= "" then
    return dir:sub(-1) == "/" and dir or (dir .. "/")
  end
  for up = 0, 6 do
    local root = string.rep("../", up) .. "captures/"
    if readable(root .. "README.md") then return root end
  end
  return nil
end

function Harness.capture_path(name, subject)
  if type(name) ~= "string" or name == "" then
    return nil, "capture: expected a name, got " .. tostring(name)
  end
  -- The NAME may not climb; the ROOT is allowed to, because that is how it is
  -- found. A caller passing "../../x" is trying to leave captures/, which is
  -- the one thing this function exists to prevent.
  if name:find("%.%.") or name:find("^/") then
    return nil, "capture: name must be a plain filename, got " .. name
  end
  subject = subject or "manual"
  if not Harness.CAPTURE_SUBJECTS[subject] then
    return nil, string.format(
      "capture: unknown subject '%s'; add it to captures/ AND to "
      .. "Harness.CAPTURE_SUBJECTS in the same change", subject)
  end
  local root = capture_root()
  if not root then
    return nil, "capture: could not locate the repo root; set VSAV_CAPTURE_DIR"
  end
  return root .. subject .. "/" .. name
end

--[[ Resolve, load, and report -- the single call site every probe should use.

  pcall's FIRST return is "did it raise", not "did it work". savestate.load
  does not raise on a bad path; it returns (false, err). A bare
  `pcall(savestate.load, p)` therefore reads the pcall status and treats every
  failed load as a success, which is precisely how a sweep once produced a full
  table of advantage numbers for a character that was never loaded.

  Builds predating the (ok, err) return give back no values at all, so nil
  means "this build cannot tell us" -- which must not be reported as failure.

  Returns (path, nil) on success, or (nil, err).
]]
function Harness.load_state(name)
  local path, perr = Harness.state_path(name)
  if not path then return nil, perr end
  local pok, ok, lerr = pcall(savestate.load, path)
  if not pok then
    return nil, "savestate.load raised: " .. tostring(ok)
  elseif ok == false then
    return nil, "savestate.load failed: " .. tostring(lerr)
  end
  return path
end

--[[ THE WRITE SIDE, which had no equivalent of state_path until 2026-08-06 --
  and three savestate-PRODUCING probes were broken by exactly that gap.

  state_path/load_state solve reading: probe a generated root list at CALL time,
  cover both cwds and every depth. Nothing solved WRITING, so the three probes
  that produce savestates each hand-built a relative path and handed it straight
  to savestate.save:

    make_pointblank_savestate  devtools.script_path() .. "../dev-scripts/savestates/"
    css_make_savestate         "savestates/" .. file
    capture_motion_savestate   "savestates/" .. OUT_FILE

  All three resolved to a directory that does not exist once the probes moved
  into scripts/probes/<subject>/ (the first names scripts/probes/dev-scripts/;
  the other two name savestates/ at the checkout root, and there is none).

  AND THE FAILURE IS SILENT, WHICH IS WHY IT SURVIVED. savestate.save's Lua
  binding calls BurnStateSave and returns 0 unconditionally, discarding the
  error BurnStateSave returns when fopen() fails because the parent directory is
  absent (fbneo-rr/src/burner/lua/lua_savestate.cpp; docs/savestate-api-handoff.md
  "Mystery 1"). savestate.save never raises either, so `pcall(savestate.save, p)`
  reports success for a save that never touched the disk. Every one of those
  three probes then wrote `Dev.check(run, ok, "saved …")` -- a check that cannot
  fail, reading as evidence, on a write that did not happen. [MEASURED 2026-08-06]
  `find . -name '*pointblank*'` returns only the script; the state it exists to
  produce has never existed.

  So: resolve through here, and JUDGE THE FILE, never the pcall.

  library_dir() finds the dev-scripts directory -- the one that owns BOTH
  savestates/ and savestate-library.json -- by probing for the manifest, the
  same shape capture_root() uses. The manifest is the right marker because it is
  committed and it is the file that defines the directory, so it cannot drift
  away from what it marks. The app's own savestates/vsavj/ store is deliberately
  NOT a candidate: it is a separate system with a separate owner, and a probe
  that started writing baselines into it would be corrupting someone else's
  library rather than failing.

  RE-RESOLVED AT CALL TIME, never cached, for the reason spelled out above
  state_path: at LOAD time cwd is the script's own directory (depth 3 for a
  probe), and inside a CALLBACK it is the checkout root. A savestate producer
  straddles both -- it opens the manifest at load time and writes it from a
  callback -- so a dir captured once is wrong for half the run. That is why
  Library.open also accepts this function itself rather than its result.
]]
Harness.LIBRARY_MARKER = "savestate-library.json"

function Harness.library_dir()
  -- Deliberately NOT VSAV_SAVESTATE_DIR: that one names the directory holding
  -- the .fs blobs, and the manifest lives one level ABOVE it. A checkout that
  -- sets one has said nothing about the other, so guessing a parent from it
  -- would invent a path rather than resolve one.
  local dir = os.getenv("VSAV_LIBRARY_DIR")
  if dir and dir ~= "" then
    return (dir:gsub("/+$", ""))
  end
  for up = 0, Harness.STATE_DEPTH do
    local dots = string.rep("../", up)
    for _, cand in ipairs{ dots .. "dev-scripts", dots .. "../phobos/dev-scripts" } do
      if readable(cand .. "/" .. Harness.LIBRARY_MARKER) then return cand end
    end
  end
  return nil
end

-- Where a savestate this run WRITES belongs. `file` must be a plain filename:
-- a save that lands somewhere other than the canonical store is worse than one
-- that did not happen, because it is found later and trusted.
-- Returns (path, nil) or (nil, err).
function Harness.save_path(file)
  if type(file) ~= "string" or file == "" then
    return nil, "save_path: expected a filename, got " .. tostring(file)
  end
  if file:find("[/\\]") or file:find("%.%.") then
    return nil, "save_path: expected a plain filename, got " .. file
  end
  local dir = Harness.library_dir()
  if not dir then
    return nil, "save_path: could not locate dev-scripts/" .. Harness.LIBRARY_MARKER
             .. "; set VSAV_LIBRARY_DIR"
  end
  return dir .. "/savestates/" .. file
end

-- Re-open a written savestate and confirm it is one. "FB1 " is BurnStateSave's
-- real header (fbneo-rr/src/burner/state.cpp). Returns (true, detail) or
-- (false, why) -- this, not pcall, is what a producer must check.
function Harness.verify_state_file(path)
  local fh = io.open(path, "rb")
  if not fh then return false, "no file at " .. tostring(path) end
  local head = fh:read(4)
  local size = fh:seek("end")
  fh:close()
  if not head or #head < 4 then return false, "empty or truncated: " .. tostring(path) end
  if head ~= "FB1 " then
    return false, ("bad header %q (want \"FB1 \") at %s"):format(head, path)
  end
  if not size or size < 64 then
    return false, ("suspiciously small: %s bytes at %s"):format(tostring(size), path)
  end
  return true, ("ok: %d bytes, FB1 header, at %s"):format(size, path)
end

--[[ Save a savestate and PROVE it landed. The single call site every producer
  should use, and the only one that can fail honestly.

  Three steps, and the first is the one that is easy to leave out:

    1. os.remove the destination FIRST. Without it a stale blob from an earlier
       run reads exactly like a successful capture -- and there is no mtime in
       stock Lua 5.1 to tell them apart, so freshness has to be arranged rather
       than measured. capture_motion_savestate's header asked the reader to
       check the mtime by hand for precisely this reason; now the probe cannot
       pass on a file it did not write.
    2. savestate.save, whose return tells us nothing (see above).
    3. re-open and verify. This is the whole check.

  The cost of step 1 is that a run whose writer is broken DELETES the file it
  failed to replace. That is deliberate: the blobs are regenerable and
  gitignored, and a loud absence is worth more than a stale file being measured
  for another six days. A caller sweeping many files should abort on the first
  failure rather than delete the rest -- css_make_savestate does.

  Returns (true, detail) or (false, why).
]]
function Harness.save_state_file(path)
  if type(path) ~= "string" or path == "" then
    return false, "save_state_file: expected a path, got " .. tostring(path)
  end
  pcall(os.remove, path)
  local existed = Harness.verify_state_file(path)
  if existed then
    return false, "could not clear the previous state at " .. path
             .. " -- a pass here would be indistinguishable from a stale file"
  end
  pcall(savestate.save, path)   -- return value is 0 either way; never read it
  return Harness.verify_state_file(path)
end

-- Savestate filename slug -> the character the state actually contains.
-- Spelled out rather than derived from CODE_FOR because the slugs are not
-- lowercased names: "qbee" is Q-Bee and "leilei" is Lei-Lei.
Harness.CHARACTER_IN_SLUG = {
  anakaris = "Anakaris", aulbath = "Aulbath", bishamon = "Bishamon",
  bulleta  = "Bulleta",  demitri = "Demitri", felicia  = "Felicia",
  gallon   = "Gallon",   jedah   = "Jedah",   leilei   = "Lei-Lei",
  lilith   = "Lilith",   morrigan = "Morrigan", qbee   = "Q-Bee",
  sasquatch = "Sasquatch", victor = "Victor",  zabel   = "Zabel",
  oboro    = "Oboro",
}

-- "…/vsavj_p1_morrigan_midjump.fs" -> "Morrigan", and equally the bare
-- "morrigan" that state_path also accepts. Returns nil for anything that does
-- not match the convention, so an unrecognised name synthesises no
-- precondition rather than a wrong one.
function Harness.character_in_state(name)
  if type(name) ~= "string" then return nil end
  local base = name:match("([^/\\]+)$") or name
  base = base:gsub("%.fs$", "")
  -- A variant suffix ("_midjump") still names the same character, so take the
  -- first token either way.
  local slug = base:match("vsavj_p1_([%a%-]+)") or base:match("^([%a%-]+)")
  return slug and Harness.CHARACTER_IN_SLUG[slug:lower()] or nil
end

function Harness.begin(opts)
  local log = Harness.logger(opts.log)
  local marker = opts.marker or "HARNESS_DONE"
  -- Shallow copy: the savestate block below may add a derived precondition,
  -- and mutating the caller's literal would surprise anyone reusing it.
  local req = {}
  for k, v in pairs(opts.require or {}) do req[k] = v end
  local failures = {}

  log("# " .. (opts.title or "harness"))

  -- Savestate FIRST, before any precondition is judged: a harness that can put
  -- the game into the state it needs beats one that can only complain. The
  -- character/phase checks below then verify the load actually did what was
  -- expected, rather than trusting it.
  if opts.savestate then
    local path, lerr = Harness.load_state(opts.savestate)
    if not path then
      failures[#failures + 1] = lerr
    else
      log("# loading savestate: " .. path)
      -- Let the load settle; reads taken on the same frame can still show the
      -- pre-load state.
      for _ = 1, (opts.savestate_settle or 2) do emu.frameadvance() end
    end

    -- Arm the character check from the filename when the caller did not state
    -- one. This guard existed all along; what it lacked was anyone remembering
    -- to set it, because naming vsavj_p1_morrigan.fs already feels like saying
    -- which character you meant. Now saying it once is enough.
    if not req.character then
      local want = Harness.character_in_state(opts.savestate)
      if want then
        req.character = { [1] = want }
        log("# derived precondition from filename: P1 must be " .. want)
      else
        log("# note: no character derivable from '" .. tostring(opts.savestate)
            .. "' -- add require.character to verify the load landed")
      end
    end
  end

  log("# players: " .. Harness.describe_players())
  log("# phase: " .. Harness.phase())

  if req.character then
    for player, want in pairs(req.character) do
      if not Harness.is_character(player, want) then
        failures[#failures + 1] = string.format(
          "P%d is %s, expected %s", player,
          tostring(Harness.character(player)), tostring(want))
      end
    end
  end

  if req.in_match and not Harness.in_match(req.in_match_player or 1) then
    failures[#failures + 1] = string.format(
      "not in a live match (phase is '%s') -- wrong savestate, or the game is "
      .. "on a menu", Harness.phase())
  end

  if req.on_css and not Harness.on_css() then
    failures[#failures + 1] = string.format(
      "not on the character-select screen (phase is '%s')", Harness.phase())
  end

  local keys
  if req.inputs then
    keys = Harness.discover_keys(log, req.input_player or 1)
    if next(keys) == nil then
      failures[#failures + 1] =
        "no joypad keys resolved -- the run would press nothing, which looks " ..
        "exactly like 'the move never triggers'"
    end
  end

  if #failures > 0 then
    log("# PRECONDITIONS FAILED:")
    for _, f in ipairs(failures) do log("#   - " .. f) end
    log("# Stopping. Measuring against a rig known to be wrong produces " ..
        "confident nonsense, which is worse than no result.")
    emit_summary(log, marker, 0, #failures)
    return nil
  end

  --[[ EVERY HARNESS RUNS AT NORMAL SPEED unless it opts out.

    The game skips drawing on a schedule set by the speed byte at 0xFF8116
    (frameskip.lua: skip = bit (counter % 32) of PATTERNS[speed % 16]; speed 0
    is the all-zero pattern, never skip). A measurement taken while frames are
    being skipped is measuring a different thing from one taken at full speed,
    and nothing in the log would say so.

    That is not hypothetical here. The frame-order probe reported
    Get_CPS2_Inputs firing 0.81 times per DRAWN frame -- less than once, which
    nothing explained -- and it ran without pinning the speed. Rates counted
    per drawn frame are meaningless if drawn frames are a varying subset of
    ticks.

    Held once at start and re-asserted by callers that care; the game rewrites
    this byte on round start and menu transitions. Pass normal_speed = false
    to opt out, and the log says which applied so a reader never has to guess
    which regime a number came from.
  ]]
  local SPEED_ADDR = MemoryMap.SYSTEM_BASE + 0x116
  local prior_speed = nil
  if opts.normal_speed ~= false then
    local okr, v = pcall(memory.readbyte, SPEED_ADDR)
    if okr then
      prior_speed = v
      if v ~= 0 then pcall(memory.writebyte, SPEED_ADDR, 0) end
      log(("# speed: forced to 0 (was %d) -- every tick is drawn"):format(v))
    else
      log("# speed: could not read 0xFF8116; frameskip regime UNKNOWN")
    end
  else
    local okr, v = pcall(memory.readbyte, SPEED_ADDR)
    log(("# speed: NOT pinned (currently %s) -- rates may reflect frameskip")
          :format(okr and tostring(v) or "?"))
  end

  --[[ INFINITE TIME.

    The round clock is a hidden deadline on every long capture. A knockdown
    battery, a per-character sweep or an idling panel driver can all outlive
    the round, and when the round ends the players stop being players: states
    reset, the savestate's situation is gone, and the tail of the recording is
    of something else entirely. That failure reads as "the data got weird near
    the end" rather than as a timeout, which is the expensive kind.

    Not new address knowledge -- MemoryMap.Match.ROUND_TIMER (0xFF8109) and the
    0x63 sentinel are already named, and scripts/trainers/roundTimer.lua writes
    exactly this. What is new is that it now applies by DEFAULT to every
    harness run, instead of each probe remembering.

    Written once here and re-assertable via Dev.hold(run) for long captures,
    because the game rewrites the byte on round start -- the same reason the
    speed pin above is described as "held once at start and re-asserted".
    Pass infinite_time = false to opt out (a probe measuring round-end
    behaviour genuinely wants the clock to run).
  ]]
  local TIMER_ADDR = MemoryMap.SYSTEM_BASE + MemoryMap.Match.ROUND_TIMER
  local freeze_timer = opts.infinite_time ~= false
  if freeze_timer then
    local okt = pcall(memory.writebyte, TIMER_ADDR, 0x63)
    log(okt and "# round timer: frozen at 0x63 (infinite time)"
             or "# round timer: could not write 0xFF8109 -- the round CAN expire")
  else
    log("# round timer: NOT frozen -- the round can expire mid-capture")
  end

  log("# preconditions ok")
  local run = {
    timer_addr = TIMER_ADDR, freeze_timer = freeze_timer,
    log = log, marker = marker, keys = keys,
    frame = 0, passed = 0, failed = 0,
    speed_addr = SPEED_ADDR, prior_speed = prior_speed,
    -- Initialized here rather than left to callers. Probe scripts each invented
    -- this latch themselves to stop finish() running twice off the tick
    -- callback, which means every one of them depended on a field the harness
    -- never promised.
    marker_emitted = false,
  }

  -- Optional structured observation channel (scripts/dev/streams.lua):
  -- streams = true derives <log>.ndjson beside the log; a string names the
  -- path explicitly. Records are frame-stamped from run.frame and tagged
  -- with a run id, so streams correlate within a run and across runs.
  if opts.streams then
    local Streams = require 'scripts.dev.streams'
    local spath = (type(opts.streams) == "string") and opts.streams
                  or (opts.log:gsub("%.log$", "") .. ".ndjson")
    local run_id = opts.run_id
                   or (opts.log:gsub("%.log$", "") .. "-" .. os.date("%Y%m%d-%H%M%S"))
    run.streams = Streams.open{
      path = spath, run_id = run_id,
      frame_fn = function() return run.frame end,
    }
    log("# streams: " .. spath .. " (run " .. run_id .. ")")
  end

  return run
end

-- Record a check inside the run, so the final SUMMARY reflects real assertions
-- rather than just "it reached the end".
-- Re-assert the environment the run was set up with. Both the game-speed pin
-- and the round-timer freeze are single writes at begin(), and the game
-- rewrites both bytes on round start and menu transitions -- so a capture that
-- outlives a round silently stops being pinned. Long-running probes and any
-- script that idles (a panel driver, a battery) should call this each tick.
--
-- Cheap and idempotent: two byte writes, only when they have drifted.
function Harness.hold(run)
  if not run then return end
  if run.speed_addr and run.prior_speed ~= nil then
    local ok, v = pcall(memory.readbyte, run.speed_addr)
    if ok and v ~= 0 then pcall(memory.writebyte, run.speed_addr, 0) end
  end
  if run.freeze_timer and run.timer_addr then
    local ok, v = pcall(memory.readbyte, run.timer_addr)
    if ok and v ~= 0x63 then pcall(memory.writebyte, run.timer_addr, 0x63) end
  end
end

function Harness.check(run, condition, description)
  if condition then
    run.passed = run.passed + 1
    run.log("# ok   " .. description)
  else
    run.failed = run.failed + 1
    run.log("# FAIL " .. description)
  end
  return condition
end

function Harness.finish(run)
  -- Put the speed back. A harness that leaves the game in a state nobody
  -- chose is a harness that quietly changes the next run's results.
  if run.prior_speed ~= nil and run.speed_addr then
    pcall(memory.writebyte, run.speed_addr, run.prior_speed)
  end
  if run.streams then
    run.log(string.format("# streams: %d record(s) emitted", run.streams.emitted))
    run.streams:close()
  end
  emit_summary(run.log, run.marker, run.passed, run.failed)
end

-- ---------------------------------------------------------------------
-- Preconditions -- assert before measuring
-- ---------------------------------------------------------------------

function Harness.base_for(player)
  return player == 2 and MemoryMap.P2_BASE or MemoryMap.P1_BASE
end

function Harness.character(player)
  return gameMemory.get_character(Harness.base_for(player))
end

function Harness.code(player)
  return Harness.CODE_FOR[Harness.character(player) or ""]
end

-- Both sides at once, for the log header. Knowing WHO is loaded turned out to
-- matter more than anything else a harness prints.
function Harness.describe_players()
  return string.format("P1=%s (%s)  P2=%s (%s)",
    tostring(Harness.character(1)), tostring(Harness.code(1)),
    tostring(Harness.character(2)), tostring(Harness.code(2)))
end

-- True only when `player` is the named character. `want` accepts either the
-- full name ("Morrigan") or the two-letter code ("MO").
function Harness.is_character(player, want)
  local name = Harness.character(player)
  if not name then return false end
  return name == want or Harness.CODE_FOR[name] == want
end

-- Abort the harness rather than measure the wrong thing. Returns false (never
-- throws) so a caller can also handle it, but the message is the point.
function Harness.require_character(log, player, want)
  if Harness.is_character(player, want) then return true end
  log(string.format(
    "# PRECONDITION FAILED: P%d is %s, expected %s. %s",
    player, tostring(Harness.character(player)), tostring(want),
    Harness.describe_players()))
  log("# Refusing to continue -- results against the wrong character are noise.")
  return false
end

-- Phase predicates delegate to scripts/state/game-phase.lua, which the live
-- trainer uses too -- these are facts about the game, not about testing, and
-- having two copies is how they drift.
function Harness.in_match(player) return GamePhase.in_match(player) end
function Harness.on_css()         return GamePhase.on_css() end
function Harness.phase()          return GamePhase.name() end

-- ---------------------------------------------------------------------
-- Did a move actually come out?
-- ---------------------------------------------------------------------

-- ACTION_SUB_STATE == 0x0E is a special move (memory-map.lua). Watching this is
-- what finally proved the driven inputs were dead -- a breakpoint hit count
-- cannot tell you that, because it counts the check, not the move.
Harness.SPECIAL = 0x0E

function Harness.new_move_watch(player)
  local base = Harness.base_for(player or 1)
  return {
    base = base, prev = nil, entries = 0, frames = 0,
    meter_lo = nil, meter_hi = nil,
  }
end

function Harness.move_watch_tick(w)
  local sub = memory.readbyte(w.base + MemoryMap.Player.ACTION_SUB_STATE)
  local meter = memory.readword(w.base + MemoryMap.Player.METER)
  if sub == Harness.SPECIAL then
    w.frames = w.frames + 1
    if w.prev ~= Harness.SPECIAL then w.entries = w.entries + 1 end
  end
  if not w.meter_lo or meter < w.meter_lo then w.meter_lo = meter end
  if not w.meter_hi or meter > w.meter_hi then w.meter_hi = meter end
  w.prev = sub
  return w
end

function Harness.move_watch_summary(w)
  return string.format("specials=%d (%d frames)  meter=%d..%d",
    w.entries, w.frames, w.meter_lo or -1, w.meter_hi or -1)
end

-- ---------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------

-- Discover the real joypad key names instead of guessing them: a mismatch would
-- otherwise press nothing at all, which looks exactly like "the move doesn't
-- trigger this address". Returns a role->keyname table, empty if unavailable.
-- Body extracted to scripts/utilities/joypad-keys.lua so the char-select
-- driver can use it without requiring the dev harness; this wrapper keeps
-- every existing call site and spec working unchanged.
local joypadKeys = require 'scripts.utilities.joypad-keys'
function Harness.discover_keys(log, player)
  return joypadKeys.discover(log, player)
end

-- An input program is a list of {frames, {roles...}} steps, looped.

--[[ A quarter-circle-forward finished with ONE NAMED BUTTON.

  The motion is the same for every strength -- that is the whole point, and it
  is a fact about the ROM rather than a convenience here. `Special_Attempt_Handlers`
  (0x0BD57A) indexes ONE entry per motion, so Demitri's single
  DE_ChaosFlare_Attempt (0x02FF7C) serves L, M, H and ES alike; the descriptor
  its recogniser carries masks the whole button GROUP (0x0F punch / 0xF0 kick,
  0x02A616ff), never a single strength. Strength is resolved downstream by
  CHAR_SPCL_StrengthAllocation-P_Check (0x02904A). [ROM]

  So a probe that wants to vary strength must vary only the final button, and
  keep the four motion steps byte-identical between runs -- otherwise a
  difference in the result is attributable to the motion rather than the
  button, which is the comparison being made. Parameterising it here rather
  than copying the literal into each probe is what keeps that guarantee.

  `button` is a role name from scripts/utilities/joypad-keys.lua (lp/mp/hp,
  lk/mk/hk). Roles the discovered key table lacks are dropped by Harness.drive,
  so a typo presses NOTHING and looks exactly like "the move never came out" --
  hence the assert.
]]
local PUNCH_KICK_ROLES = {
  lp = true, mp = true, hp = true, lk = true, mk = true, hk = true,
}
function Harness.qcf_program(button)
  assert(PUNCH_KICK_ROLES[button],
    "qcf_program needs an attack role (lp/mp/hp/lk/mk/hk), got " ..
    tostring(button))
  return {
    {4, {"down"}}, {4, {"down", "right"}}, {4, {"right"}},
    {4, {"right", button}},
    {30, {}},
  }
end

--[[ 623 + button -- forward, down, down-forward, then the attack.

  Same shape and the same guarantee as qcf_program, and it exists for the same
  reason: a probe that needs TWO distinct motions to tell them apart needs the
  second one defined once, not copied. The pattern table in ROM
  (`623P_input` at 0x02A636, words `0002 0004 0016`) is forward, down,
  down-forward -- which is what this presses, in that order.

  Like qcf_program this assumes the player is facing RIGHT. Directions are
  facing-normalised inside the game (see 0x0221C8) but joypad roles are not.
]]
function Harness.dp_program(button)
  assert(PUNCH_KICK_ROLES[button],
    "dp_program needs an attack role (lp/mp/hp/lk/mk/hk), got " ..
    tostring(button))
  return {
    {4, {"right"}}, {4, {"down"}}, {4, {"down", "right"}},
    {4, {"down", "right", button}},
    {30, {}},
  }
end

Harness.PROGRAMS = {
  -- quarter-circle-forward + punch, with a gap so each repetition is a fresh
  -- motion rather than one long held input. Expressed through qcf_program so
  -- there is exactly one definition of the motion.
  qcf_punch = Harness.qcf_program("lp"),
  dp_punch = Harness.dp_program("lp"),
  idle = { {60, {}} },
}

function Harness.new_driver(keys, program)
  return {keys = keys, program = program, step = 1, step_frame = 0}
end

-- Call once per frame. Presses nothing (explicitly) when the program is idle,
-- so an "idle baseline" phase really is idle rather than merely unattended.
function Harness.drive(d)
  local s = d.program[d.step]
  if not s then d.step, d.step_frame = 1, 0; s = d.program[1] end
  local set = {}
  for _, role in ipairs(s[2]) do
    if d.keys[role] then set[d.keys[role]] = true end
  end
  pcall(joypad.set, set)
  d.step_frame = d.step_frame + 1
  if d.step_frame >= s[1] then d.step, d.step_frame = d.step + 1, 0 end
end

function Harness.release_all()
  pcall(joypad.set, {})
end

-- ---------------------------------------------------------------------
-- Phase gates
-- ---------------------------------------------------------------------

-- The explicit, greppable escape hatch from state-gating.
--
-- CLAUDE.md's "Don't settle-and-hope" rule exists because a frame-count settle
-- silently measured the wrong window twice: a 60-frame settle outlasted the
-- ~40-frame jump it was meant to capture, and a match-start sample sat inside
-- the round-start freeze. Both produced clean, confident, meaningless output.
--
-- A raw integer settle is anonymous -- it looks like any other number in the
-- probe. Spelling it `Dev.after_ticks(10)` makes choosing one a deliberate,
-- searchable decision (`grep after_ticks scripts/`), and makes it render as
-- itself in a timeline dry run rather than hiding inside a predicate.
function Harness.after_ticks(n)
  assert(type(n) == "number" and n >= 0, "after_ticks needs a tick count")
  return {
    ticks = n,
    desc = ("after_ticks(%d)"):format(n),
    pred = function(ctx) return ctx.phase_tick >= n end,
  }
end

return Harness
