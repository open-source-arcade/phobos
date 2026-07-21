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

-- Shallow array (sequence) equality.
function A.same(actual, expected, msg)
  local label = msg or "same"
  if type(actual) ~= "table" or type(expected) ~= "table" then
    error(label .. ": both operands must be tables", 2)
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
