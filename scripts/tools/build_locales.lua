--[[
  Offline locale precompiler for the i18n system.

  Run from the scripts/ directory:

      lua tools/build_locales.lua

  For each language in LANGS, deep-merges scripts/i18n/locales/<code>.lua
  (translation overrides, partial) over strings_en.lua (canonical
  English) and writes the complete, standalone scripts/i18n/strings_<code>.lua
  that the runtime loader (strings.lua) requires. English (strings_en.lua)
  is authored by hand and is not generated.

  Data is pure (strings / numbers / booleans / nested tables / arrays --
  no functions or cycles), so a straightforward deterministic serializer
  round-trips it exactly. A self-test verifies each generated file loads
  back deep-equal to the merged table before it is considered good.
]]

-- Languages to generate, from the shared roster (i18n/languages.lua), minus
-- English -- strings_en.lua is hand-authored and is the merge base, so
-- generating it would overwrite the source with itself.
local LANGS = {}
for _, entry in ipairs(dofile("i18n/languages.lua")) do
	if entry.code ~= "en" then LANGS[#LANGS + 1] = entry.code end
end

local HEADER = [[
-- GENERATED FILE -- do not edit by hand.
-- Regenerate with: lua tools/build_locales.lua
-- Source: strings_en.lua (English) + locales/<code>.lua (overrides).
]]

local function deepcopy(v)
	if type(v) ~= "table" then return v end
	local r = {}
	for k, val in pairs(v) do r[k] = deepcopy(val) end
	return r
end

local function merge(base, over)
	for k, v in pairs(over) do
		if type(v) == "table" and type(base[k]) == "table" then
			merge(base[k], v)
		else
			base[k] = v
		end
	end
end

local function deep_equal(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for k, v in pairs(a) do
		if not deep_equal(v, b[k]) then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end

local function is_ident(k)
	return type(k) == "string" and k:match("^[%a_][%w_]*$") ~= nil
end

local function serialize(v, indent)
	local t = type(v)
	if t == "string" then
		return string.format("%q", v)
	elseif t == "number" or t == "boolean" then
		return tostring(v)
	elseif t == "table" then
		local n = #v
		local count = 0
		for _ in pairs(v) do count = count + 1 end
		local is_array = (count == n)
		local ni = indent .. "\t"
		local parts = {}
		if is_array then
			for i = 1, n do
				parts[#parts + 1] = ni .. serialize(v[i], ni)
			end
		else
			local keys = {}
			for k in pairs(v) do keys[#keys + 1] = k end
			table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
			for _, k in ipairs(keys) do
				local kr = is_ident(k) and k or ("[" .. string.format("%q", k) .. "]")
				parts[#parts + 1] = ni .. kr .. " = " .. serialize(v[k], ni)
			end
		end
		if #parts == 0 then return "{}" end
		return "{\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "}"
	end
	error("cannot serialize type " .. t)
end

local en = dofile("i18n/strings_en.lua")

for _, code in ipairs(LANGS) do
	local merged = deepcopy(en)
	local ok, over = pcall(dofile, "i18n/locales/" .. code .. ".lua")
	if ok and type(over) == "table" then
		merge(merged, over)
	else
		print("  (no/invalid overrides for " .. code .. "; using English base)")
	end

	local body = HEADER .. "\nreturn " .. serialize(merged, "") .. "\n"
	local path = "i18n/strings_" .. code .. ".lua"
	local f = assert(io.open(path, "w"))
	f:write(body)
	f:close()

	-- self-test: reload and confirm exact round-trip
	local reloaded = dofile(path)
	assert(deep_equal(reloaded, merged) and deep_equal(merged, reloaded),
		"round-trip mismatch for " .. path)
	print("wrote " .. path .. " (round-trip OK)")
end

print("done")
