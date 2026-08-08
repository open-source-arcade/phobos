--[[
  Minimal dependency-free test harness (Lua 5.1 / LuaJIT).

  No busted, no luarocks -- just enough to run pure project modules
  off-emulator. Specs register cases with H.test(name, fn) and assert via
  H.assert.*; the runner (scripts/tests/run.lua) requires the specs then
  calls H.run().
]]

local H = { tests = {}, passed = 0, failed = 0, failures = {} }

function H.test(name, fn)
  H.tests[#H.tests + 1] = { name = name, fn = fn }
end

-- Compact one-line rendering of a value (arrays shown as {a,b,c}).
local function fmt(v)
  if type(v) == "table" then
    local parts = {}
    for i = 1, #v do parts[i] = tostring(v[i]) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return tostring(v)
end
H.fmt = fmt

local A = {}

function A.eq(actual, expected, msg)
  if actual ~= expected then
    error((msg or "eq") .. ": expected " .. fmt(expected) .. ", got " .. fmt(actual), 2)
  end
end

--[[ Shallow ARRAY (sequence) equality -- and it refuses anything else, loudly.

  `[MEASURED 2026-08-08]` A.same compares `#actual` against `#expected` and then
  walks 1..#expected. Handed two tables keyed by STRING -- a macro row
  `{ p1 = ..., p2 = ..., drawn = ... }` is the case that found this -- both
  lengths are 0, the loop never runs, and THE CALL PASSES FOR ANY TWO TABLES.
  It is the shape CLAUDE.md's "a check that cannot fail reads exactly like a
  passing one" is about, and it read as a passing round-trip assertion in a
  brand-new spec: masking the decoded direction to three bits left all 24 cases
  green because the six A.same calls that were supposed to catch it were inert.

  Instrumenting every A.same call in the suite found 268 calls, 50 of them in
  this vacuous shape and ALL FIFTY IN THE ONE NEW SPEC -- so the existing 218
  are genuine sequence comparisons and this guard costs them nothing. It fires
  only on the exact vacuous case: both operands empty as sequences, at least one
  non-empty as a hash. `A.same({}, {})` is still a legitimate "both empty".

  Use A.deep for structures. Fixing only the spec would have left the harness
  making the vacuous thing the easiest thing to reach for, which is the half of
  the scrub_spec lesson that is easy to skip.
]]
function A.same(actual, expected, msg)
  local label = msg or "same"
  if type(actual) ~= "table" or type(expected) ~= "table" then
    error(label .. ": both operands must be tables", 2)
  end
  if #actual == 0 and #expected == 0
     and (next(actual) ~= nil or next(expected) ~= nil) then
    error(label .. ": A.same is SEQUENCE equality and both operands have no "
      .. "array part, so this comparison can never fail. Use A.deep for "
      .. "keyed tables.", 2)
  end
  if #actual ~= #expected then
    error(label .. ": length " .. #actual .. " ~= " .. #expected
      .. " (" .. fmt(actual) .. " vs " .. fmt(expected) .. ")", 2)
  end
  for i = 1, #expected do
    if actual[i] ~= expected[i] then
      error(label .. ": differ at index " .. i
        .. " (" .. fmt(actual) .. " vs " .. fmt(expected) .. ")", 2)
    end
  end
end

--[[ Recursive structural equality, for tables keyed by anything.

  Reports the PATH to the first difference (`p1.buttons[3]`) rather than dumping
  both tables, because fmt() renders only the array part and two rows that
  differ in one boolean render identically as `{}` -- a diff message that cannot
  show the difference sends the reader looking in the wrong place.

  Compares in both directions, so a key present in `actual` and absent from
  `expected` fails too; a one-way walk passes when the codec invents a field.
]]
local function deep_diff(a, b, path)
  if type(a) ~= type(b) then
    return path .. ": " .. type(b) .. " expected, got " .. type(a)
  end
  if type(a) ~= "table" then
    if a ~= b then
      return path .. ": expected " .. tostring(b) .. ", got " .. tostring(a)
    end
    return nil
  end
  for k, bv in pairs(b) do
    local sub = deep_diff(a[k], bv, path .. "." .. tostring(k))
    if sub then return sub end
  end
  for k in pairs(a) do
    if b[k] == nil then
      return path .. "." .. tostring(k) .. ": present, expected absent"
    end
  end
  return nil
end

function A.deep(actual, expected, msg)
  local d = deep_diff(actual, expected, "")
  if d then error((msg or "deep") .. ": " .. d, 2) end
end

function A.ok(cond, msg)
  if not cond then error(msg or "expected a truthy value", 2) end
end

H.assert = A

function H.run()
  for _, tc in ipairs(H.tests) do
    local ok, err = pcall(tc.fn)
    if ok then
      H.passed = H.passed + 1
      print("  ok   " .. tc.name)
    else
      H.failed = H.failed + 1
      H.failures[#H.failures + 1] = { name = tc.name, err = err }
      print("  FAIL " .. tc.name .. "  --  " .. tostring(err))
    end
  end
  print(string.format("\n%d passed, %d failed", H.passed, H.failed))
  return H.failed == 0
end

return H
