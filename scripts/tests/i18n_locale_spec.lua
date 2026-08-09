--[[
  THE CHECK THAT MAKES A LOCALE FAIL LOUDLY INSTEAD OF QUIETLY.

    lua scripts/tests/run.lua        # run from the repo root

  PASS: the whole suite green, including the `i18n:` cases below. A wrong
  result is recognisable -- every failure names the locale, the key path and
  what disagrees, e.g.

    i18n: strings_fr.lua is STALE -- menu.labels.LANGUAGE is "Langue" in
    locales/fr.lua and "Language" in the generated file. Run
    `lua tools/build_locales.lua` from scripts/.

  WHY EACH CASE IS HERE. The i18n system has no per-key runtime fallback --
  strings.lua swaps the WHOLE catalog table on a language switch (see its
  header, and vsav_test_menu_spec's note). The English fallback happens at
  BUILD time: tools/build_locales.lua deep-merges locales/<code>.lua over
  strings_en.lua and writes strings_<code>.lua. Everything below guards a
  step of that pipeline where a mistake is INVISIBLE at runtime:

  1. THE ROSTER IS COMPLETE. scripts/i18n/languages.lua names the shipped
     locales; each needs a generated catalog, and each non-English one needs
     an overrides source. A roster entry with no catalog picks English
     silently (load_locale pcalls and falls back), so the language "works"
     and is simply never translated.

  2. THE GENERATED CATALOGS ARE FRESH. This is the case that earns the file.
     Editing strings_en.lua or an overrides file WITHOUT re-running
     build_locales.lua leaves the committed strings_<code>.lua stale, and
     nothing at runtime can tell -- the stale file is complete and valid, it
     just says the old thing. The spec re-does the merge in memory and
     compares.

  3. KEY PARITY. Every generated catalog carries exactly English's key set.
     A missing key renders as the literal string "nil" in the menu, because
     there is no per-key fallback to catch it.

  4. AN OVERRIDE KEY THAT ENGLISH DOES NOT HAVE IS DEAD. This is the blind
     spot the build CANNOT catch: merge() happily ADDS an unknown key, so a
     typo in locales/fr.lua ("LANGAUGE") writes a key nothing reads while the
     real key stays English. The file parses, the build succeeds, the round
     trip passes, and the string is simply never translated.

  5. THE LANGUAGE CHOOSER MATCHES THE ROSTER. menu.choices.LANGUAGE is what
     the menu and the first-run picker draw, and its INDEX is the persisted
     setting (config.lua's `language`). A list shorter than the roster makes
     the last language unselectable; a different order re-points every saved
     setting at the wrong language.

  6. CHOICE LISTS ARE THE SAME LENGTH IN EVERY LOCALE. A short list silently
     makes the last option unreachable -- the failure vsav_test_menu_spec
     documents for the test menu, generalised to every list in the catalog.

  7. EVERY `S.<section>.<KEY>` A SOURCE FILE NAMES EXISTS IN ENGLISH. A call
     site referencing a key that was renamed or never added draws "nil".
     Read out of the sources, not listed here, so adding a call site cannot
     go unchecked.

  EXEMPTIONS ARE A NAMED LIST, NOT A FILTER IN A LOOP -- a list you can read
  is a backlog; a filter is a blind spot. See DYNAMIC_SECTIONS below.

  PERTURBATIONS CONFIRMED TO FAIL (2026-08-08, each applied and reverted):
  see the block at the bottom of this file, beside the cases they break.
]]

local H = require("harness")
local A = H.assert

local ROSTER = require("scripts.i18n.languages")

local EN_PATH = "scripts/i18n/strings_en.lua"
local function locale_src(code) return "scripts/i18n/locales/" .. code .. ".lua" end
local function catalog_path(code) return "scripts/i18n/strings_" .. code .. ".lua" end

-- Sections indexed with a RUNTIME key (S.menu.choices[some_var]), so a static
-- scan cannot name the key and case 7 must not try. Each line is a claim you
-- can check by grepping the module named beside it.
local DYNAMIC_SECTIONS = {
  ["menu.choices"]      = "list.lua / tree.lua index this by the row's list name",
  ["menu.labels"]       = "tree.lua indexes this by the row's label key",
  ["menu.descriptions"] = "tree.lua indexes this by the row's description key",
  ["vsavscriptv2.move_names"] = "keyed by character id at runtime",
}

-- Reserved control keys on the catalog returned by strings.lua. They are
-- functions, not sections, and are absent from the generated files.
local RESERVED = { refresh = true, current = true }

-- ------------------------------------------------------------------ helpers --

local function read(path)
  local fh = io.open(path, "r")
  -- NOT a skip. A sweep whose input is missing must fail loudly, or it reports
  -- "nothing to check" and reads exactly like a pass.
  A.ok(fh ~= nil, "cannot read " .. path .. " (run specs from the repo root)")
  local s = fh:read("*a")
  fh:close()
  return s
end

local function load_table(path)
  local chunk, err = loadfile(path)
  A.ok(chunk ~= nil, "cannot load " .. path .. ": " .. tostring(err))
  local ok, t = pcall(chunk)
  A.ok(ok and type(t) == "table", path .. " did not return a table")
  return t
end

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, val in pairs(v) do r[k] = deepcopy(val) end
  return r
end

-- Same rule build_locales.lua uses. Kept deliberately identical: if the two
-- ever disagree, case 2 reports a staleness that regenerating cannot fix,
-- which is the signal that THIS copy is the wrong one.
local function merge(base, over)
  for k, v in pairs(over) do
    if type(v) == "table" and type(base[k]) == "table" then
      merge(base[k], v)
    else
      base[k] = v
    end
  end
end

-- Collect every leaf path in a table as "a.b.C" -> value.
local function flatten(t, prefix, out)
  out = out or {}
  prefix = prefix or ""
  for k, v in pairs(t) do
    local path = (prefix == "") and tostring(k) or (prefix .. "." .. tostring(k))
    if type(v) == "table" then
      flatten(v, path, out)
    else
      out[path] = v
    end
  end
  return out
end

local function sorted_keys(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks)
  return ks
end

-- Load once; every case below reads these.
local EN = load_table(EN_PATH)
local EN_FLAT = flatten(EN)

local NON_EN = {}
for _, entry in ipairs(ROSTER) do
  if entry.code ~= "en" then NON_EN[#NON_EN + 1] = entry.code end
end

-- ------------------------------------------------------------------ case 1 --

H.test("i18n: every language in the roster has the files it needs", function()
  A.ok(#ROSTER >= 2, "the roster must name at least English and one translation")

  local problems = {}
  local seen = {}
  for i, entry in ipairs(ROSTER) do
    A.ok(type(entry.code) == "string" and entry.code ~= "",
      "roster entry " .. i .. " has no code")
    A.ok(type(entry.name) == "string" and entry.name ~= "",
      "roster entry " .. i .. " (" .. tostring(entry.code) .. ") has no display name")
    A.ok(not seen[entry.code], "roster names " .. tostring(entry.code) .. " twice")
    seen[entry.code] = true

    local cat = io.open(catalog_path(entry.code), "r")
    if cat then cat:close() else
      problems[#problems + 1] = entry.code ..
        " has no " .. catalog_path(entry.code) ..
        " (run `lua tools/build_locales.lua` from scripts/)"
    end

    if entry.code ~= "en" then
      local src = io.open(locale_src(entry.code), "r")
      if src then src:close() else
        problems[#problems + 1] = entry.code ..
          " has no overrides source " .. locale_src(entry.code)
      end
    end
  end

  A.eq(table.concat(problems, "; "), "",
    "every roster language has a generated catalog and an overrides source")
end)

-- ------------------------------------------------------------------ case 2 --

H.test("i18n: every generated catalog is fresh (rebuild changes nothing)", function()
  local problems = {}
  for _, code in ipairs(NON_EN) do
    local want = deepcopy(EN)
    merge(want, load_table(locale_src(code)))
    local got = load_table(catalog_path(code))

    local wf, gf = flatten(want), flatten(got)
    local n = 0
    for _, path in ipairs(sorted_keys(wf)) do
      if gf[path] ~= wf[path] and n < 3 then
        problems[#problems + 1] = ("strings_%s.lua is STALE -- %s is %q in the merge and %q in the generated file")
          :format(code, path, tostring(wf[path]), tostring(gf[path]))
        n = n + 1
      end
    end
    for _, path in ipairs(sorted_keys(gf)) do
      if wf[path] == nil and n < 3 then
        problems[#problems + 1] = ("strings_%s.lua has %s, which the merge does not produce")
          :format(code, path)
        n = n + 1
      end
    end
  end
  A.eq(table.concat(problems, "; "), "",
    "each strings_<code>.lua matches locales/<code>.lua merged over English -- " ..
    "if not, run `lua tools/build_locales.lua` from scripts/")
end)

-- ------------------------------------------------------------------ case 3 --

H.test("i18n: every locale carries exactly English's key set", function()
  local problems = {}
  for _, code in ipairs(NON_EN) do
    local flat = flatten(load_table(catalog_path(code)))
    local missing, extra = 0, 0
    for _, path in ipairs(sorted_keys(EN_FLAT)) do
      if flat[path] == nil then
        missing = missing + 1
        if missing <= 3 then
          problems[#problems + 1] = code .. " is missing " .. path ..
            " (renders as the literal \"nil\" -- there is no per-key fallback)"
        end
      end
    end
    for _, path in ipairs(sorted_keys(flat)) do
      if EN_FLAT[path] == nil then
        extra = extra + 1
        if extra <= 3 then
          problems[#problems + 1] = code .. " has " .. path .. ", which English does not"
        end
      end
    end
  end
  A.eq(table.concat(problems, "; "), "", "no locale is missing or inventing a key")
end)

-- ------------------------------------------------------------------ case 4 --

H.test("i18n: no overrides file names a key English does not have", function()
  -- The build cannot catch this: merge() ADDS the unknown key, so a typo
  -- writes a key nothing reads while the real one stays English.
  local problems = {}
  for _, code in ipairs(NON_EN) do
    local flat = flatten(load_table(locale_src(code)))
    for _, path in ipairs(sorted_keys(flat)) do
      if EN_FLAT[path] == nil then
        problems[#problems + 1] = locale_src(code) .. " defines " .. path ..
          ", which is not in strings_en.lua -- a typo here is silent"
      end
    end
  end
  A.eq(table.concat(problems, "; "), "",
    "every translated key corresponds to a real English key")
end)

-- ------------------------------------------------------------------ case 5 --

H.test("i18n: the language chooser matches the roster, in order", function()
  local list = EN.menu.choices.LANGUAGE
  A.ok(type(list) == "table", "menu.choices.LANGUAGE must be a list")
  A.eq(#list, #ROSTER,
    "menu.choices.LANGUAGE has " .. #list .. " entries and the roster has " ..
    #ROSTER .. " -- a short list makes the last language unselectable")
  local problems = {}
  for i, entry in ipairs(ROSTER) do
    if list[i] ~= entry.name then
      problems[#problems + 1] = ("index %d is %q in the chooser and %q in the roster")
        :format(i, tostring(list[i]), tostring(entry.name))
    end
  end
  A.eq(table.concat(problems, "; "), "",
    "the chooser's order IS the persisted setting value -- it must match the roster")
end)

-- ------------------------------------------------------------------ case 6 --

H.test("i18n: every choice list is the same length in every locale", function()
  -- Walk English's array-valued tables and compare each locale's.
  local lists = {}
  local function walk(t, prefix)
    for k, v in pairs(t) do
      if type(v) == "table" then
        local path = (prefix == "") and tostring(k) or (prefix .. "." .. tostring(k))
        if #v > 0 then lists[path] = #v else walk(v, path) end
      end
    end
  end
  walk(EN, "")
  A.ok(next(lists) ~= nil, "found no choice lists at all -- the walk is broken")

  local function at(t, path)
    local cur = t
    for part in path:gmatch("[^%.]+") do
      if type(cur) ~= "table" then return nil end
      cur = cur[part]
    end
    return cur
  end

  local problems = {}
  for _, code in ipairs(NON_EN) do
    local cat = load_table(catalog_path(code))
    for _, path in ipairs(sorted_keys(lists)) do
      local got = at(cat, path)
      if type(got) ~= "table" then
        problems[#problems + 1] = code .. "." .. path .. " is not a list"
      elseif #got ~= lists[path] then
        problems[#problems + 1] = ("%s.%s has %d entries, English has %d -- the last option is unreachable")
          :format(code, path, #got, lists[path])
      end
    end
  end
  A.eq(table.concat(problems, "; "), "", "no locale shortens or lengthens a choice list")
end)

-- ------------------------------------------------------------------ case 7 --

H.test("i18n: every S.<section>.<KEY> a source names exists in English", function()
  local pipe = io.popen("find scripts -name '*.lua' 2>/dev/null")
  A.ok(pipe ~= nil, "cannot list sources")
  local sources = {}
  for path in pipe:lines() do
    -- The catalogs and the loader are the definition, not a consumer.
    if not path:match("^scripts/i18n/") and not path:match("^scripts/tests/") then
      sources[#sources + 1] = path
    end
  end
  pipe:close()
  A.ok(#sources >= 100,
    "only found " .. #sources .. " sources -- the scan is not seeing the tree")

  local problems = {}
  local checked = 0
  for _, path in ipairs(sources) do
    local src = read(path)
    -- Only files that actually bind the catalog to `S`.
    if src:match("local%s+S%s*=%s*require") then
      for section, key in src:gmatch("S%.([%w_]+)%.([%w_]+)") do
        if not RESERVED[section] then
          local sect = EN[section]
          if type(sect) ~= "table" then
            problems[#problems + 1] = path .. " names S." .. section ..
              ", which is not a section in strings_en.lua"
          elseif sect[key] == nil and not DYNAMIC_SECTIONS[section .. "." .. key] then
            problems[#problems + 1] = path .. " names S." .. section .. "." .. key ..
              ", which strings_en.lua does not define (draws \"nil\")"
          end
          checked = checked + 1
        end
      end
    end
  end
  A.ok(checked >= 200,
    "only resolved " .. checked .. " catalog references -- the scan is not matching")
  A.eq(table.concat(problems, "; "), "",
    "every catalog key a source names is defined in English")
end)

--[[
  PERTURBATIONS CONFIRMED TO FAIL (2026-08-08). Each was applied, the suite
  run, and reverted -- recorded so a future reader can re-run them rather
  than trust this paragraph. Baseline: 1741 passed, 0 failed.

    1. `scripts/i18n/locales/fr.lua`: change LANGUAGE = "Langue" to
       "La Langue" and do NOT run build_locales.lua.
       -> case 2 FAILS: `strings_fr.lua is STALE -- menu.labels.LANGUAGE is
          "La Langue" in the merge and "Langue" in the generated file`.
          This is the one that earns the file: nothing else in the repo can
          tell a stale catalog from a fresh one.

    2. `scripts/i18n/locales/fr.lua`: misspell the key as LANGAUGE.
       -> case 4 FAILS: `scripts/i18n/locales/fr.lua defines
          menu.labels.LANGAUGE, which is not in strings_en.lua`. Case 2 also
          fails (the merge changed). Without case 4 this is INVISIBLE: the
          build succeeds, the round trip passes, and the label stays English
          for as long as nobody looks.

    3. `scripts/i18n/strings_en.lua`: drop "French" from menu.choices.LANGUAGE.
       -> case 5 FAILS: `menu.choices.LANGUAGE has 4 entries and the roster
          has 5 -- a short list makes the last language unselectable`. Cases
          2, 3 and 6 fail too.

    4. `scripts/ui/game-scale.lua`: rename the reference to
       S.game_scale.FIT_TO_WINDOW_TYPO.
       -> case 7 FAILS, naming the file and the key. That call site would
          otherwise have drawn the literal "nil".

    5. `mv scripts/i18n/strings_fr.lua` out of the tree.
       -> case 1 FAILS naming the missing file, and cases 2, 3 and 6 fail on
          the unreadable input rather than reporting "nothing to check".
]]
