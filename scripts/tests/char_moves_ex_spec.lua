--[[
  Guards the `isEX` flag and the ROM-handler citations in
  scripts/state/char-moves/*.lua.

      lua scripts/tests/run.lua

  WHY THIS EXISTS. `isEX` marks the metered SUPER versions of a move, and on
  2026-08-06 it had ZERO consumers anywhere in scripts/ -- it is pure
  description, which means nothing in the running program can notice when it
  is wrong. It WAS wrong: Bishamon's Oni Kubi (0x0C) and Zabel's Hell Gate
  (0x0C) are both metered supers and neither carried the flag. Nothing here
  caught that. tools/attempt_tables_from_rom.py did, by joining this table to
  the ROM on the handler address written in each move's `notes` and comparing
  against the handler's own Ghidra label (BI_EX_OniKubi-HandGrab,
  ZA_EX_HellGate).

  So the one property this repo can check OFFLINE, and the property that join
  depends on, is that the citation is there and is well formed. A super whose
  `notes` names no handler address is invisible to the ROM cross-check: it
  cannot disagree, so it always "agrees", which is exactly the shape of a
  check that cannot fail.

  ES IS NOT EX AND MUST NOT BE CONFLATED. EX is the metered super. ES is the
  two-button version of an ORDINARY special and it also costs meter, so meter
  does not discriminate between them. `isEX` means super, and nothing here
  should ever be read as "costs meter".

  WHAT A WRONG RESULT LOOKS LIKE, per check:

    * "every isEX move cites a ROM handler address" failing names the file and
      the move. It means a super was flagged by hand with no address in its
      notes, so tools/attempt_tables_from_rom.py --check will silently skip it
      -- the count of agreeing moves drops and nothing goes red. A note that
      explicitly DEFERS ("See the 0x10 entry's note") counts as cited;
      anakaris 0x1E is the one entry that does, and it says why.
    * "handler addresses are five hex digits in the 0x02xxxx..0x05xxxx code
      window" failing means a citation is malformed or points outside the
      special-move handler region. Every per-character block lives between
      Bulleta's 0x02DF84 and Oboro's 0x05359C. FIVE digits specifically: that
      is what the Python join matches (`0x[0-9A-Fa-f]{5}\b`), so a six-digit
      RAM address like 0xFF8579 in the same prose is correctly ignored by
      both sides, and this check must ignore it the same way or it reports a
      disagreement that does not exist.
    * "a handler is never both a super and a special" failing means one
      character cites the same ROM address from an isEX move and a non-isEX
      move. One routine cannot be both, so one of the two flags is wrong.
      This is the check that would have caught Bishamon's Oni Kubi had the
      file cited its handler from a second entry.
    * "the ROM-audited super counts still hold" failing means a correction was
      reverted. These counts are NOT a restatement of char-moves: each is the
      number of DISTINCT `_EX_`/`_CommaEX_` handlers that character's
      recogniser block branches to, read out of the ROM by
      tools/attempt_tables_from_rom.py. Demitri 3, Lei-Lei 3 are controls that
      were already correct; Zabel 4 and Bishamon 3 are the two that were
      wrong, so a check that zeroed everything would still fail on the
      controls.

  WHAT THIS DELIBERATELY DOES NOT CHECK. anakaris.lua uses move value 0x1C
  twice (Pit of Blame and P. Salvation) and the name "Pharoah Magic" across
  two ids -- both are KNOWN, are documented in that file's own header at line
  25, and are not this spec's business. A check that fails on documented data
  trains the reader to ignore it.

  Nothing here touches the emulator; char-moves files are plain data tables,
  so `memory` is never stubbed.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local CHARS = {"anakaris", "aulbath", "bishamon", "bulleta", "demitri",
               "felicia", "gallon", "jedah", "leilei", "lilith",
               "morrigan", "qbee", "sasquatch", "victor", "zabel"}

-- The window every per-character recogniser block and every special-move
-- handler falls inside: Bulleta's block head 0x02DF84 up to the end of
-- Oboro's at 0x05359C. A citation outside it is not a handler address.
local HANDLER_LO, HANDLER_HI = 0x02D000, 0x054000

local function moves(ch) return require("scripts.state.char-moves." .. ch) end

-- Pull every EXACTLY-five-hex-digit literal out of a notes string. The files
-- write handler addresses bare ("0x4190E"), and that is what the Python join
-- matches. `%x+` then a length test rather than five `%x` in a row: the
-- latter takes the first five digits of a SIX-digit RAM address such as
-- 0xFF8579 and reports a bogus 0xFF857, which is how this check first failed.
local function cited(notes)
  local out = {}
  for hex in tostring(notes or ""):gmatch("0x(%x+)") do
    if #hex == 5 then out[#out + 1] = tonumber(hex, 16) end
  end
  return out
end

-- A note may cite no address of its own if it defers to another entry.
local function defers(notes)
  return tostring(notes or ""):match("See the 0x%x+ entry") ~= nil
end

H.test("char-moves: every isEX move cites a ROM handler address", function()
  local missing = {}
  local n = 0
  for _, ch in ipairs(CHARS) do
    for _, m in ipairs(moves(ch)) do
      if m.isEX then
        n = n + 1
        if #cited(m.notes) == 0 and not defers(m.notes) then
          missing[#missing + 1] = ch .. " " .. tostring(m.name)
        end
      end
    end
  end
  -- Non-vacuity: if the sweep found no isEX moves at all it would pass by
  -- saying nothing, which is what a broken loader looks like.
  ok(n >= 30, "swept " .. n .. " isEX moves, expected at least 30")
  eq(table.concat(missing, ", "), "", "isEX moves with no handler citation")
end)

H.test("char-moves: cited handler addresses land in the handler window",
function()
  local bad = {}
  local n = 0
  for _, ch in ipairs(CHARS) do
    for _, m in ipairs(moves(ch)) do
      for _, a in ipairs(cited(m.notes)) do
        n = n + 1
        if a < HANDLER_LO or a > HANDLER_HI then
          bad[#bad + 1] = string.format("%s %s 0x%05X", ch, tostring(m.name), a)
        end
      end
    end
  end
  ok(n >= 100, "swept " .. n .. " citations, expected at least 100")
  eq(table.concat(bad, ", "), "", "citations outside 0x02D000..0x054000")
end)

H.test("char-moves: a handler is never both a super and a special", function()
  local clashes = {}
  local n = 0
  for _, ch in ipairs(CHARS) do
    local super, plain = {}, {}
    for _, m in ipairs(moves(ch)) do
      for _, a in ipairs(cited(m.notes)) do
        if m.isEX then super[a] = m.name else plain[a] = m.name end
      end
    end
    for a, sname in pairs(super) do
      n = n + 1
      if plain[a] then
        clashes[#clashes + 1] = string.format("%s 0x%05X (%s / %s)",
                                              ch, a, sname, plain[a])
      end
    end
  end
  ok(n >= 25, "compared " .. n .. " super handlers, expected at least 25")
  eq(table.concat(clashes, ", "), "", "handlers cited as both super and special")
end)

H.test("char-moves: the ROM-audited super counts still hold", function()
  -- Distinct `_EX_`/`_CommaEX_` handlers each block branches to, read from
  -- the ROM by tools/attempt_tables_from_rom.py --check on 2026-08-06.
  -- Zabel and Bishamon are the two that were corrected; the other two are
  -- controls that were already right, so a bug in this check that zeroed
  -- everything would still fail.
  local ROM_SUPERS = {demitri = 3, zabel = 4, bishamon = 3, leilei = 3}
  for ch, want in pairs(ROM_SUPERS) do
    local n = 0
    for _, m in ipairs(moves(ch)) do
      if m.isEX then n = n + 1 end
    end
    eq(n, want, ch .. " isEX count")
  end
end)
