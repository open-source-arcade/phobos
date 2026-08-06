--[[
  Savestate library: a manifest of named, tagged savestates plus the file
  operations that keep the manifest and the .fs blobs in step.

  The manifest (savestate-library.json, schema v1) lives in the SAME
  directory that holds savestates/ -- keys are filenames relative to
  <dir>/savestates/. The .fs blobs are regenerable (the char-select
  driver can rebuild the whole baseline set in one sweep); the manifest
  is the part that is NOT regenerable -- names, tags, notes -- so the
  manifest is committed and the blobs stay gitignored.

  Pure Lua 5.1: no emulator globals, no LuaFileSystem. Listing a
  directory needs the host (fs.* from the fbneo-rr patch, gated behind
  capabilities.has_fs); everything here works with stock io/os only, so
  the library ships and runs before that patch lands.

  WHERE `dir` COMES FROM, and the note this used to carry was wrong by
  2026-08-06. It said:

    - dev harnesses (cwd = dev-scripts/):     Library.open{ dir = "." }
    - production    (cwd = scripts/):         Library.open{ dir = "../dev-scripts" }

  The first line stopped being true when the probes moved out of dev-scripts/
  into scripts/probes/<subject>/, three levels deeper. `dir = "."` then named
  scripts/probes/css/, which holds no manifest -- and Lib:load() answers a
  missing manifest with a fresh EMPTY one by design (first run has no file yet),
  so both css probes read an empty library and neither said anything. One
  reported "the library was never built"; the other quietly catalogued into a
  manifest nobody would ever read. [MEASURED 2026-08-06]

  Probes must pass the RESOLVER -- `Library.open{ dir = Dev.library_dir }`, the
  function itself, not its result -- which finds this directory by its manifest
  at every depth and re-resolves per call. See Library.open below for why the
  function form and not a string. Production (cwd = scripts/) may still pass
  the literal "../dev-scripts".

  Every mutator autosaves: the manifest is single-writer by construction
  (one emulator, one script), so write-through is simpler and safer than
  a dirty flag someone forgets to flush.

  Sidecar rule (pinned by reading fbneo-rr src/burner/luasav.cpp, which
  does sprintf("%s.luasav", filename) on the FULL filename): a savestate
  "x.fs" may have Lua-callback data beside it as "x.fs.luasav". rename()
  and remove() carry the sidecar along so the pair never splits.
]]

local jsonFile = require 'scripts.utilities.json'

local Library = {}

Library.SCHEMA_VERSION = 1
Library.GAME = "vsavj"
Library.MANIFEST_NAME = "savestate-library.json"

-- Same canon the savestate sweep uses for character names:
-- "Q-Bee" -> "qbee". Strips EVERYTHING non-alphanumeric.
function Library.canon(s)
  return (tostring(s):lower():gsub("[^%w]", ""))
end

-- ISO-8601 UTC ("!" = UTC in os.date), the manifest's `created` /
-- `last_verified` format.
function Library.iso_now()
  return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

-- User-facing name -> savestate filename. Unlike canon(), word breaks
-- survive as underscores ("My Setup 2" -> "my_setup_2.fs") so filenames
-- stay readable. Returns nil when nothing usable remains -- the caller
-- must treat that as "refuse to save", not as a default name.
function Library.filename_for(name)
  local base = tostring(name or ""):lower()
    :gsub("%s+", "_")
    :gsub("[^%w_%-]", "")
    :gsub("_+", "_")
    :gsub("^_+", ""):gsub("_+$", "")
  if base == "" then return nil end
  return base .. ".fs"
end

-- ---------------------------------------------------------------------
-- Instance
-- ---------------------------------------------------------------------

local Lib = {}
Lib.__index = Lib

--[[ `dir` may be a STRING or a FUNCTION returning one, and the function form is
  not a convenience -- it is the fix for a bug the string form cannot avoid.

  A savestate producer straddles the two working directories FBNeo gives it: it
  opens the manifest at LOAD time, where cwd is the script's own directory, and
  writes the manifest back from inside a CALLBACK, where cwd is the checkout
  root (scripts/dev/harness.lua, "THE PROCESS HAS TWO WORKING DIRECTORIES").
  A relative dir resolved once is therefore correct for exactly one half of the
  run: `Library.open{dir = Dev.library_dir()}` at load time yields
  "../../../dev-scripts", and touch_verified() then writes that from the
  checkout root, where it names nothing.

  Passing the RESOLVER (`Library.open{dir = Dev.library_dir}`, no call) makes
  every path re-resolve at use time, which is the same rule state_path already
  follows and for the same reason. The string form is unchanged and is still
  right for a caller that lives in one cwd.
]]
function Library.open(opts)
  local d = type(opts) == "table" and opts.dir
  assert((type(d) == "string" and d ~= "") or type(d) == "function",
    "Library.open{dir=...} requires a directory, or a function returning one")
  local self = setmetatable({ dir = d }, Lib)
  self:load()
  return self
end

-- Resolve `dir` NOW. A function that returns nothing is a resolver that could
-- not find the library, and must not silently become the string "nil" -- that
-- spelling would create a directory-shaped path that every io.open then
-- reports as a missing file rather than as an unresolved root.
function Lib:base()
  if type(self.dir) == "function" then
    local ok, d = pcall(self.dir)
    assert(ok and type(d) == "string" and d ~= "",
      "Library: the dir resolver returned no directory")
    return d
  end
  return self.dir
end

function Lib:manifest_path()
  return self:base() .. "/" .. Library.MANIFEST_NAME
end

function Lib:state_path(file)
  return self:base() .. "/savestates/" .. file
end

function Lib:sidecar_path(file)
  return self:state_path(file) .. ".luasav"
end

-- (Re)read the manifest from disk. A missing or malformed file yields a
-- fresh empty manifest rather than an error -- first run has no file yet.
function Lib:load()
  local obj = jsonFile.read_object_from_json_file(self:manifest_path())
  if type(obj) == "table" and type(obj.entries) == "table" then
    self.manifest = obj
  else
    self.manifest = {
      version = Library.SCHEMA_VERSION,
      game = Library.GAME,
      entries = {},
    }
  end
  return self
end

function Lib:save()
  return jsonFile.write_object_to_json_file(self.manifest, self:manifest_path())
end

function Lib:get(file)
  return self.manifest.entries[file]
end

-- Does the .fs blob itself exist? (The manifest can outlive a deleted
-- blob and vice versa; consumers that are about to load should ask.)
function Lib:probe_exists(file)
  local f = io.open(self:state_path(file), "rb")
  if f then f:close(); return true end
  return false
end

local function entry_has_tag(entry, tag)
  for _, t in ipairs(entry.tags or {}) do
    if t == tag then return true end
  end
  return false
end

-- Sorted array of {file=..., entry=...}. filter (optional table):
--   tag  = "x"  -> only entries carrying that tag
--   text = "x"  -> case-insensitive plain-text match on filename or note
-- Conditions AND together. Sorted by filename so menu indices are stable
-- across rebuilds.
function Lib:entries(filter)
  filter = filter or {}
  local needle = filter.text and filter.text:lower() or nil
  local out = {}
  for file, entry in pairs(self.manifest.entries) do
    local keep = true
    if filter.tag and not entry_has_tag(entry, filter.tag) then keep = false end
    if keep and needle then
      local hay = file:lower() .. " " .. tostring(entry.note or ""):lower()
      if not hay:find(needle, 1, true) then keep = false end
    end
    if keep then out[#out + 1] = { file = file, entry = entry } end
  end
  table.sort(out, function(a, b) return a.file < b.file end)
  return out
end

-- Register a savestate in the manifest. Refuses to clobber an existing
-- entry unless opts.overwrite -- re-running the baseline sweep is the
-- one caller that legitimately overwrites. Fills schema defaults so
-- callers only supply what they know. Does NOT touch the .fs blob; the
-- caller saves that (savestate.save is emulator-side, this module is not).
function Lib:add(file, entry, opts)
  if type(file) ~= "string" or file == "" then
    return nil, "add: filename required"
  end
  if self.manifest.entries[file] and not (opts and opts.overwrite) then
    return nil, ("add: %s already catalogued (pass overwrite to replace)"):format(file)
  end
  entry = entry or {}
  entry.tags = entry.tags or {}
  entry.note = entry.note or ""
  entry.created = entry.created or Library.iso_now()
  entry.source = entry.source or "in-game"
  self.manifest.entries[file] = entry
  self:save()
  return entry
end

function Lib:set_note(file, note)
  local entry = self.manifest.entries[file]
  if not entry then return nil, "set_note: no entry for " .. tostring(file) end
  entry.note = tostring(note or "")
  self:save()
  return entry
end

function Lib:set_tags(file, tags)
  local entry = self.manifest.entries[file]
  if not entry then return nil, "set_tags: no entry for " .. tostring(file) end
  entry.tags = tags or {}
  self:save()
  return entry
end

-- Returns true when the tag ended up ON, false when it ended up OFF.
function Lib:toggle_tag(file, tag)
  local entry = self.manifest.entries[file]
  if not entry then return nil, "toggle_tag: no entry for " .. tostring(file) end
  entry.tags = entry.tags or {}
  for i, t in ipairs(entry.tags) do
    if t == tag then
      table.remove(entry.tags, i)
      self:save()
      return false
    end
  end
  entry.tags[#entry.tags + 1] = tag
  self:save()
  return true
end

function Lib:touch_verified(file)
  local entry = self.manifest.entries[file]
  if not entry then return nil, "touch_verified: no entry for " .. tostring(file) end
  entry.last_verified = Library.iso_now()
  self:save()
  return entry
end

-- Rename entry + blob + sidecar as one unit. Refuses collisions on
-- EITHER side (an existing manifest entry or an existing file) -- a
-- rename that silently overwrites a savestate is a delete in disguise.
function Lib:rename(old, new)
  if old == new then return nil, "rename: same name" end
  local entry = self.manifest.entries[old]
  if not entry then return nil, "rename: no entry for " .. tostring(old) end
  if self.manifest.entries[new] then
    return nil, ("rename: %s is already catalogued"):format(new)
  end
  if self:probe_exists(new) then
    return nil, ("rename: %s already exists on disk"):format(new)
  end
  if self:probe_exists(old) then
    local ok, err = os.rename(self:state_path(old), self:state_path(new))
    if not ok then return nil, "rename: " .. tostring(err) end
  end
  -- Sidecar travels with its state file (see header for the naming rule).
  local sc = io.open(self:sidecar_path(old), "rb")
  if sc then
    sc:close()
    os.rename(self:sidecar_path(old), self:sidecar_path(new))
  end
  self.manifest.entries[new] = entry
  self.manifest.entries[old] = nil
  self:save()
  return entry
end

-- Drop the manifest entry; opts.delete_file also removes the blob and
-- its sidecar. Default keeps the blob -- forgetting a state is cheap and
-- reversible, deleting one is not.
function Lib:remove(file, opts)
  local entry = self.manifest.entries[file]
  if not entry then return nil, "remove: no entry for " .. tostring(file) end
  self.manifest.entries[file] = nil
  if opts and opts.delete_file then
    os.remove(self:state_path(file))
    os.remove(self:sidecar_path(file))
  end
  self:save()
  return entry
end

return Library
