--[[
  Spec for scripts/savestate/library.lua -- the pure (off-emulator) part
  of the savestate library: manifest round-trip, filters, tag toggling,
  and the rename/remove rules that keep the .fs blob, its .luasav
  sidecar, and the manifest entry moving as one unit.

  Each test builds its OWN sandbox directory (fresh manifest, fresh fake
  blobs) rather than sharing one -- shared fixture state is how order-
  dependent specs are born. No emulator globals are involved, so nothing
  needs stubbing; the fake .fs files are plain io.open-written bytes.
]]

local H = require("harness")
local Library = require("scripts.savestate.library")

-- One process-unique root for this spec run; each test gets its own
-- subdirectory under it.
-- os.time() has one-second granularity and math.random is UNSEEDED in
-- Lua 5.1 -- it returns the same value every process -- so this name
-- collides for any two runs inside the same second. That is not
-- theoretical: running the suite repeatedly while iterating produced
-- exactly that, and the sandbox from the previous run made add/rename
-- tests fail on state they did not create. Each sandbox is therefore
-- wiped before use, which makes a collision harmless rather than
-- merely unlikely.
local ROOT = "/tmp/sslib_spec_" .. tostring(os.time()) .. "_" .. tostring(math.random(1e6))
local sandbox_n = 0

local function sandbox()
  sandbox_n = sandbox_n + 1
  local dir = ROOT .. "/t" .. sandbox_n
  os.execute("rm -rf '" .. dir .. "'")
  os.execute("mkdir -p '" .. dir .. "/savestates'")
  return dir
end

local function write_file(path, content)
  local f = assert(io.open(path, "wb"))
  f:write(content or "x")
  f:close()
end

local function file_exists(path)
  local f = io.open(path, "rb")
  if f then f:close(); return true end
  return false
end

-- A library with n fake catalogued states named s1.fs..sn.fs.
local function seeded(n)
  local dir = sandbox()
  local lib = Library.open{ dir = dir }
  for i = 1, (n or 0) do
    local file = "s" .. i .. ".fs"
    write_file(lib:state_path(file))
    lib:add(file, { source = "import" })
  end
  return lib, dir
end

-- ---------------------------------------------------------------------
-- Pure helpers
-- ---------------------------------------------------------------------

H.test("library: canon lowercases and strips non-alphanumerics", function()
  H.assert.eq(Library.canon("Q-Bee"), "qbee")
  H.assert.eq(Library.canon("Lei-Lei"), "leilei")
  H.assert.eq(Library.canon("Morrigan"), "morrigan")
end)

H.test("library: filename_for makes readable snake_case filenames", function()
  H.assert.eq(Library.filename_for("My Setup 2"), "my_setup_2.fs")
  H.assert.eq(Library.filename_for("  QB  oki!  "), "qb_oki.fs")
  H.assert.eq(Library.filename_for("a-b_c"), "a-b_c.fs")
end)

H.test("library: filename_for refuses names with nothing usable", function()
  H.assert.eq(Library.filename_for(""), nil)
  H.assert.eq(Library.filename_for("   "), nil)
  H.assert.eq(Library.filename_for("!!!"), nil)
  H.assert.eq(Library.filename_for(nil), nil)
end)

H.test("library: iso_now is ISO-8601 UTC shaped", function()
  local ts = Library.iso_now()
  H.assert.ok(ts:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$"),
    "expected ISO-8601 Zulu, got " .. tostring(ts))
end)

-- ---------------------------------------------------------------------
-- Manifest lifecycle
-- ---------------------------------------------------------------------

H.test("library: opens empty when no manifest exists", function()
  local lib = Library.open{ dir = sandbox() }
  H.assert.eq(#lib:entries(), 0)
  H.assert.eq(lib.manifest.version, Library.SCHEMA_VERSION)
  H.assert.eq(lib.manifest.game, Library.GAME)
end)

H.test("library: add fills defaults and autosaves (fresh open sees it)", function()
  local lib, dir = seeded(0)
  local entry = lib:add("morrigan.fs", {
    char_p1 = { id = 0x05, name = "Morrigan" },
    tags = { "baseline" },
  })
  H.assert.ok(entry, "add returned the entry")
  H.assert.eq(entry.source, "in-game", "source defaulted")
  H.assert.eq(entry.note, "", "note defaulted")
  H.assert.ok(entry.created:match("Z$"), "created stamped")

  local fresh = Library.open{ dir = dir }
  local got = fresh:get("morrigan.fs")
  H.assert.ok(got, "autosaved: a fresh open sees the entry")
  H.assert.eq(got.char_p1.name, "Morrigan")
  H.assert.same(got.tags, { "baseline" })
end)

H.test("library: add refuses to clobber unless overwrite", function()
  local lib = seeded(0)
  lib:add("x.fs", { note = "first" })
  local ok, err = lib:add("x.fs", { note = "second" })
  H.assert.eq(ok, nil, "duplicate add refused")
  H.assert.ok(err:find("already catalogued"), "err names the reason")
  H.assert.eq(lib:get("x.fs").note, "first", "original untouched")

  H.assert.ok(lib:add("x.fs", { note = "second" }, { overwrite = true }))
  H.assert.eq(lib:get("x.fs").note, "second")
end)

-- ---------------------------------------------------------------------
-- Listing and filtering
-- ---------------------------------------------------------------------

H.test("library: entries come back sorted by filename", function()
  local lib = Library.open{ dir = sandbox() }
  lib:add("c.fs", {})
  lib:add("a.fs", {})
  lib:add("b.fs", {})
  local files = {}
  for _, e in ipairs(lib:entries()) do files[#files + 1] = e.file end
  H.assert.same(files, { "a.fs", "b.fs", "c.fs" })
end)

H.test("library: entries filter by tag and by text", function()
  local lib = Library.open{ dir = sandbox() }
  lib:add("a.fs", { tags = { "oki" }, note = "corner setup" })
  lib:add("b.fs", { tags = { "combo" } })
  lib:add("c.fs", { tags = { "oki", "combo" } })

  local oki = lib:entries{ tag = "oki" }
  H.assert.eq(#oki, 2)
  H.assert.eq(oki[1].file, "a.fs")
  H.assert.eq(oki[2].file, "c.fs")

  local corner = lib:entries{ text = "CORNER" }
  H.assert.eq(#corner, 1, "text match is case-insensitive, hits notes")
  H.assert.eq(corner[1].file, "a.fs")

  local both = lib:entries{ tag = "combo", text = "b" }
  H.assert.eq(#both, 1, "tag and text AND together")
  H.assert.eq(both[1].file, "b.fs")
end)

-- ---------------------------------------------------------------------
-- Mutators
-- ---------------------------------------------------------------------

H.test("library: toggle_tag turns a tag on then off, autosaving both", function()
  local lib, dir = seeded(1)
  H.assert.eq(lib:toggle_tag("s1.fs", "oki"), true, "first toggle adds")
  H.assert.same(Library.open{ dir = dir }:get("s1.fs").tags, { "oki" })
  H.assert.eq(lib:toggle_tag("s1.fs", "oki"), false, "second toggle removes")
  H.assert.same(Library.open{ dir = dir }:get("s1.fs").tags, {})
end)

H.test("library: set_note / touch_verified update and persist", function()
  local lib, dir = seeded(1)
  lib:set_note("s1.fs", "midscreen")
  lib:touch_verified("s1.fs")
  local got = Library.open{ dir = dir }:get("s1.fs")
  H.assert.eq(got.note, "midscreen")
  H.assert.ok(got.last_verified and got.last_verified:match("Z$"), "last_verified stamped")
end)

H.test("library: mutators on unknown files fail loudly, not silently", function()
  local lib = seeded(0)
  for _, call in ipairs({
    function() return lib:set_note("ghost.fs", "x") end,
    function() return lib:set_tags("ghost.fs", {}) end,
    function() return lib:toggle_tag("ghost.fs", "x") end,
    function() return lib:touch_verified("ghost.fs") end,
    function() return lib:rename("ghost.fs", "y.fs") end,
    function() return lib:remove("ghost.fs") end,
  }) do
    local ok, err = call()
    H.assert.eq(ok, nil)
    H.assert.ok(err:find("ghost.fs", 1, true), "error names the file: " .. err)
  end
end)

-- ---------------------------------------------------------------------
-- Rename: entry + blob + sidecar move together
-- ---------------------------------------------------------------------

H.test("library: rename moves blob, sidecar, and manifest entry as one", function()
  local lib, dir = seeded(1)
  write_file(lib:sidecar_path("s1.fs"), "luasav")
  H.assert.ok(lib:rename("s1.fs", "renamed.fs"))
  H.assert.eq(lib:get("s1.fs"), nil, "old key gone")
  H.assert.ok(lib:get("renamed.fs"), "new key present")
  H.assert.eq(file_exists(lib:state_path("s1.fs")), false, "old blob gone")
  H.assert.eq(file_exists(lib:state_path("renamed.fs")), true, "blob moved")
  H.assert.eq(file_exists(lib:sidecar_path("s1.fs")), false, "old sidecar gone")
  H.assert.eq(file_exists(lib:sidecar_path("renamed.fs")), true, "sidecar moved")
  H.assert.ok(Library.open{ dir = dir }:get("renamed.fs"), "rename persisted")
end)

H.test("library: rename refuses manifest and on-disk collisions", function()
  local lib = seeded(2)
  local ok, err = lib:rename("s1.fs", "s2.fs")
  H.assert.eq(ok, nil, "refused: s2.fs is catalogued")
  H.assert.ok(err:find("catalogued"), err)

  write_file(lib:state_path("orphan.fs"))
  local ok2, err2 = lib:rename("s1.fs", "orphan.fs")
  H.assert.eq(ok2, nil, "refused: orphan.fs exists on disk (uncatalogued)")
  H.assert.ok(err2:find("on disk"), err2)

  H.assert.ok(lib:get("s1.fs"), "refused rename left the entry alone")
  H.assert.eq(lib:rename("s1.fs", "s1.fs"), nil, "same-name rename refused")
end)

-- ---------------------------------------------------------------------
-- Remove
-- ---------------------------------------------------------------------

H.test("library: remove drops the entry, keeps the blob by default", function()
  local lib, dir = seeded(1)
  H.assert.ok(lib:remove("s1.fs"))
  H.assert.eq(lib:get("s1.fs"), nil)
  H.assert.eq(lib:probe_exists("s1.fs"), true, "blob survives a forget")
  H.assert.eq(Library.open{ dir = dir }:get("s1.fs"), nil, "removal persisted")
end)

H.test("library: remove with delete_file takes blob and sidecar too", function()
  local lib = seeded(1)
  write_file(lib:sidecar_path("s1.fs"), "luasav")
  H.assert.ok(lib:remove("s1.fs", { delete_file = true }))
  H.assert.eq(lib:probe_exists("s1.fs"), false, "blob deleted")
  H.assert.eq(file_exists(lib:sidecar_path("s1.fs")), false, "sidecar deleted")
end)

H.test("library: probe_exists and state_path agree", function()
  local lib = seeded(1)
  H.assert.eq(lib:probe_exists("s1.fs"), true)
  H.assert.eq(lib:probe_exists("nope.fs"), false)
  H.assert.ok(lib:state_path("s1.fs"):find("/savestates/s1.fs", 1, true))
  H.assert.eq(lib:sidecar_path("s1.fs"), lib:state_path("s1.fs") .. ".luasav")
end)

--[[ A DIRECTORY THAT MOVES UNDER YOU.

  FBNeo gives a script two working directories: its own directory at load time,
  and the CHECKOUT ROOT inside every callback (scripts/dev/harness.lua, "THE
  PROCESS HAS TWO WORKING DIRECTORIES"). A savestate producer straddles both --
  it opens the manifest at load time and writes it back from a callback -- so a
  relative `dir` resolved once is correct for exactly one half of the run.

  That is not hypothetical. css_savestate_verify.lua reads the manifest at load
  time and stamps last_verified into it from a callback; with a fixed relative
  dir the read and the write name different places, and the stamp lands in a
  file nobody reads. So `dir` may be a RESOLVER, re-run per path.
]]
H.test("library: a function dir is re-resolved on every path, not captured once", function()
  local a, b = sandbox(), sandbox()
  local where = a
  local lib = Library.open{ dir = function() return where end }

  write_file(lib:state_path("s1.fs"))
  lib:add("s1.fs", { source = "import" })
  H.assert.ok(file_exists(a .. "/savestate-library.json"), "written under the first dir")

  -- The cwd changes under the running script; the same library object must
  -- follow it rather than keep pointing at where it was opened.
  where = b
  H.assert.eq(lib:state_path("s1.fs"), b .. "/savestates/s1.fs")
  lib:add("s2.fs", { source = "import" })
  H.assert.ok(file_exists(b .. "/savestate-library.json"), "and the next one under the second")
end)

H.test("library: a resolver that finds nothing raises instead of writing to \"nil/\"", function()
  -- Dev.library_dir returns nil when it cannot find dev-scripts. Concatenating
  -- that would build "nil/savestates/x.fs" -- a real-looking path that every
  -- io.open then reports as a merely-missing file, which is the unresolved
  -- root disguised as a missing blob.
  local lib = Library.open{ dir = function() return sandbox() end }
  lib.dir = function() return nil end
  H.assert.eq(pcall(function() return lib:state_path("s1.fs") end), false,
    "an unresolved root must be loud")
end)

H.test("library: a string dir still works exactly as before", function()
  local dir = sandbox()
  local lib = Library.open{ dir = dir }
  H.assert.eq(lib:state_path("s1.fs"), dir .. "/savestates/s1.fs")
  H.assert.eq(lib:manifest_path(), dir .. "/" .. Library.MANIFEST_NAME)
end)
