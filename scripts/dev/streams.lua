--[[
  Tagged observation streams from emulator Lua runs.

  Every probe used to invent its own '#'-comment text lines, so correlating
  anything meant regex-parsing bespoke logs. This module gives harness runs
  one structured channel instead: S:emit(tag, data) appends one NDJSON line

    {"f":1234,"run":"css_pick_both-20260726-181000","t":"css.move","d":{...}}

  - "f" is the frame number (join key for correlating streams WITHIN a run),
  - "run" identifies the run (join key for comparing ACROSS runs),
  - "t" is an arbitrary dotted tag ("hitbox", "ram.ff8403", "css.move"),
  - "d" is the record payload.

  NDJSON because it is crash-safe (one line per record, flushed), tail-able
  mid-run, and trivial for jq/Python to consume. The human narrative stays
  in the harness .log; lemalta's SUMMARY/marker contract is untouched.

  Raw streams are evidence, not knowledge: they land beside the harness log,
  are gitignored, and only what a reducer distills from them gets committed
  (the css_grid_map.lua flow is the model). Off-emulator tests:
  scripts/tests/streams_spec.lua.
]]

local Streams = {}
Streams.__index = Streams

-- ---------------------------------------------------------------------
-- Minimal JSON encoder. Deterministic (object keys sorted) so identical
-- records serialize identically -- diffs and tests stay exact. Handles
-- what observation records need: nil/boolean/number/string, arrays,
-- nested string-keyed tables. Non-finite numbers become null rather than
-- emitting text JSON parsers reject.
-- ---------------------------------------------------------------------

local encode

local ESCAPES = {
  ['\\'] = '\\\\', ['"'] = '\\"',
  ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
}

local function encode_string(s)
  s = s:gsub('[%z\1-\31\\"]', function(c)
    return ESCAPES[c] or string.format('\\u%04x', c:byte())
  end)
  return '"' .. s .. '"'
end

local function encode_number(n)
  if n ~= n or n == math.huge or n == -math.huge then return "null" end
  return string.format("%.14g", n)
end

local function is_array(t)
  local n = 0
  for k in pairs(t) do
    if type(k) ~= "number" then return false end
    n = n + 1
  end
  return n == #t
end

local function encode_table(t)
  if is_array(t) then
    local parts = {}
    for i = 1, #t do parts[i] = encode(t[i]) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    -- tostring'd lookup so a rare mixed-key table still serializes; the
    -- string key wins when both 5 and "5" exist (do not do that).
    local v = t[k]
    if v == nil then v = t[tonumber(k)] end
    parts[#parts + 1] = encode_string(k) .. ":" .. encode(v)
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

encode = function(v)
  local ty = type(v)
  if v == nil then return "null"
  elseif ty == "boolean" then return v and "true" or "false"
  elseif ty == "number" then return encode_number(v)
  elseif ty == "string" then return encode_string(v)
  elseif ty == "table" then return encode_table(v)
  else return encode_string(tostring(v)) end
end

Streams.encode = encode -- exposed for tests and reducers

-- ---------------------------------------------------------------------
-- The stream object
-- ---------------------------------------------------------------------

-- Streams.open{path=, run_id=, frame_fn=}
--   path     "stdout" prints "STREAM <line>" (demuxable by a runner);
--            anything else is a file appended to (one run = one file is
--            the convention, via a run-stamped name).
--   run_id   stamped into every record; caller supplies it so tests stay
--            deterministic.
--   frame_fn called per emit for the "f" field; defaults to 0 -- pass
--            function() return run.frame end from a harness run.
-- A path that cannot be opened WARNS ONCE via print and becomes a no-op:
-- losing observability must not kill the run being observed.
function Streams.open(opts)
  local self = setmetatable({
    run_id = opts.run_id or "unidentified",
    frame_fn = opts.frame_fn or function() return 0 end,
    emitted = 0,
  }, Streams)
  if opts.path == "stdout" then
    self.stdout = true
  else
    self.fh = io.open(opts.path, "a")
    if not self.fh then
      print("# WARNING streams: cannot open " .. tostring(opts.path) .. "; emits will be dropped")
    end
  end
  return self
end

function Streams:emit(tag, data)
  if not self.fh and not self.stdout then return false end
  local line = string.format('{"f":%s,"run":%s,"t":%s,"d":%s}',
    encode_number(self.frame_fn() or 0),
    encode_string(self.run_id),
    encode_string(tag),
    encode(data))
  if self.stdout then
    print("STREAM " .. line)
  else
    self.fh:write(line .. "\n")
    -- Flushed per record: a crashed emulator must not swallow the frames
    -- that explain the crash. Observation volume is low; revisit with a
    -- flush_every option only if a stream ever becomes per-frame-hot.
    self.fh:flush()
  end
  self.emitted = self.emitted + 1
  return true
end

function Streams:close()
  if self.fh then self.fh:close(); self.fh = nil end
end

return Streams
