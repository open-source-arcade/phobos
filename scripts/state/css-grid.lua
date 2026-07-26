--[[
  Learned map of the character-select cursor grid.

  The CSS grid cannot be routed from assumptions: every direction wraps
  (no walls anywhere), and movements are not inverses -- 0x01+down->0x06
  but 0x06+up->0x03, the staggered-arc layout (css_map_probe,
  css_pick_both). So instead of hardcoding a topology, walkers LEARN edges
  as they move and persist them here for every later run to route over.

  An "edge" is what one tap cycle produces (TAP frames held, then settle),
  not necessarily one visual grid step -- consistent cadence in the walkers
  keeps that meaning stable. Edges are only recorded when the cursor MOVED;
  a tap that didn't move could be a dropped input, so absence stays
  "unknown" rather than becoming a self-loop that poisons routing.

  The persisted file is plain Lua (`return { [0x00] = { right = 0x0C, ...`)
  so it diffs readably and loads with loadfile -- no parser, no deps.
  Off-emulator tests: scripts/tests/css_grid_spec.lua.

  RE cross-reference: the table IS the ROM's -- extracted from
  0x0211E4 (character_select_neighbors, 16 slots x 8 direction-ids, one
  copy per player) via tools/ghidra/DumpBytes.py + css_grid_from_rom.py.
  All 43 empirically learned edges matched it exactly; the ROM encodes
  "does not move" as self-loops (0x0B+down, 0x0F+up), and also defines
  four DIAGONAL movements (ids 4-7) that walkers do not press yet. This
  module still learns at runtime, but a GRID CHANGED against the
  extracted map is a real finding, not exploration.
]]

local Grid = {}
Grid.__index = Grid

Grid.DIRECTIONS = {"right", "down", "left", "up"}

local function absorb(self, data)
  for from, dirs in pairs(data) do
    self.edges[from] = {}
    for dir, to in pairs(dirs) do self.edges[from][dir] = to end
  end
end

-- Load a persisted map, or start empty if the file doesn't exist yet.
-- `path` is resolved by the caller's cwd (FBNeo chdirs to the script's
-- directory, the test suite runs from the repo root -- pass accordingly).
function Grid.load(path)
  local self = setmetatable({path = path, edges = {}, misses = {}, dirty = false}, Grid)
  local chunk = loadfile(path)
  if chunk then
    local ok, data = pcall(chunk)
    if ok and type(data) == "table" then absorb(self, data) end
  end
  return self
end

-- The committed, ROM-extracted map as a require -- resolvable from any
-- cwd (training mode runs from scripts/, dev harnesses from dev-scripts/).
-- Edges are deep-copied so runtime learning never mutates the shared
-- module table. No path: save() is a no-op; a divergence surfaces as the
-- caller's GRID CHANGED log instead of a silent file write.
function Grid.load_default()
  local self = setmetatable({path = nil, edges = {}, misses = {}, dirty = false}, Grid)
  local ok, data = pcall(require, 'scripts.state.css-grid-map')
  if ok and type(data) == "table" then absorb(self, data) end
  return self
end

-- Record slot+direction -> slot. Returns "new" for a fresh edge,
-- "changed" when it overwrites a DIFFERENT landing (evidence the grid is
-- not as stable as believed -- callers should log that loudly), nil when
-- it confirms what was already known.
function Grid:learn(from, dir, to)
  local dirs = self.edges[from]
  if not dirs then dirs = {}; self.edges[from] = dirs end
  local old = dirs[dir]
  if old == to then return nil end
  dirs[dir] = to
  self.dirty = true
  return old == nil and "new" or "changed"
end

-- Some taps genuinely move nothing (0x0B+down on the randomizer box), and
-- some just drop. Callers report both here; after MISS_LIMIT misses a
-- direction stops being offered for exploration THIS SESSION. Misses are
-- never persisted -- a dropped input must not fossilize into a permanent
-- self-loop in the map. Discovered the hard way: fixed-order exploration
-- retried 0x0B+down until the whole tap budget died.
Grid.MISS_LIMIT = 2

function Grid:note_miss(from, dir)
  local m = self.misses[from]
  if not m then m = {}; self.misses[from] = m end
  m[dir] = (m[dir] or 0) + 1
  return m[dir]
end

-- First direction from `slot` that is neither known nor missed out, in
-- fixed order so exploration is deterministic. nil once all four are
-- known or given up on.
function Grid:unexplored(slot)
  local dirs, miss = self.edges[slot], self.misses[slot]
  for _, d in ipairs(Grid.DIRECTIONS) do
    if not (dirs and dirs[d]) and (not miss or (miss[d] or 0) < Grid.MISS_LIMIT) then
      return d
    end
  end
  return nil
end

-- BFS over KNOWN edges only. Returns the direction list of a shortest
-- known route (possibly {} when already there), or nil while the map
-- doesn't yet connect the two slots -- the caller should explore.
function Grid:route(from, to)
  if from == to then return {} end
  local prev, frontier = {}, {from}
  local seen = {[from] = true}
  while #frontier > 0 do
    local next_frontier = {}
    for _, slot in ipairs(frontier) do
      local dirs = self.edges[slot]
      if dirs then
        for _, d in ipairs(Grid.DIRECTIONS) do
          local landing = dirs[d]
          if landing and not seen[landing] then
            seen[landing] = true
            prev[landing] = {slot = slot, dir = d}
            if landing == to then
              local route, at = {}, to
              while prev[at] do
                table.insert(route, 1, prev[at].dir)
                at = prev[at].slot
              end
              return route
            end
            next_frontier[#next_frontier + 1] = landing
          end
        end
      end
    end
    frontier = next_frontier
  end
  return nil
end

function Grid:edge_count()
  local n = 0
  for _, dirs in pairs(self.edges) do
    for _ in pairs(dirs) do n = n + 1 end
  end
  return n
end

-- Deterministic serialization (sorted slots, fixed direction order) so
-- successive saves diff minimally. No-op while nothing changed, and
-- always a no-op for load_default() grids (no path to write to).
function Grid:save()
  if not self.dirty or not self.path then return false end
  local froms = {}
  for from in pairs(self.edges) do froms[#froms + 1] = from end
  table.sort(froms)
  local out = {
    "-- Learned CSS cursor grid: slot + direction -> slot.",
    "-- Written by scripts/state/css-grid.lua; edit by running a walker, not by hand.",
    "return {",
  }
  for _, from in ipairs(froms) do
    local parts = {}
    for _, d in ipairs(Grid.DIRECTIONS) do
      local to = self.edges[from][d]
      if to then parts[#parts + 1] = string.format("%s = 0x%02X", d, to) end
    end
    out[#out + 1] = string.format("  [0x%02X] = { %s },", from, table.concat(parts, ", "))
  end
  out[#out + 1] = "}"
  local fh = io.open(self.path, "w")
  if not fh then return false end
  fh:write(table.concat(out, "\n") .. "\n")
  fh:close()
  self.dirty = false
  return true
end

return Grid
