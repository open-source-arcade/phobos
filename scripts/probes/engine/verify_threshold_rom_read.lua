--[[
  Does a RUNTIME memory read below 0x100000 return the DATA view?

  scripts/playground_moves.lua reads each character's near/far thresholds
  straight out of the ROM, from the addresses the dispatch itself indexes.
  Those tables live below 0x100000, where the opcode and data views of the
  CPS2 program ROM differ in 1,044,428 of 1,048,576 bytes -- and which view
  a live memory.read* returns there was never established. scripts/dev/
  rom-anim.lua reads ROM at runtime, but only ABOVE 0x100000 where the two
  views agree, so it does not settle this.

  If the read is wrong the panel shows plausible garbage rather than
  failing, which is the whole reason to check before trusting it.

  Ground truth, from tools/box_tables_from_rom.py --inventory:

      Demitri punches  0x02FB40  28 / 32 / 36
      Demitri kicks    0x02FBBE  40 / 52 / 60

  and the first two of those are independently published on the community
  wiki (5MP flips at 32, 5HP at 36), so this is not circular.

      lemalta test --alongside --lua scripts/probes/engine/verify_threshold_rom_read.lua \
        --log verify_threshold_rom_read.log --marker THRESH_ROM_DONE --timeout 120

  Log lands at scripts/probes/engine/verify_threshold_rom_read.log.

  EXPECT A FAIL. THAT IS THE SETTLED ANSWER, NOT A BROKEN RUN. One check,
  aggregating all three cases, and it has been red since it was written.
  Committed run: scripts/verify_threshold_rom_read.log, 2026-07-30 (the
  pre-move location; a fresh run writes beside this file). `[MEASURED]`

      # 0x02FB40  Demitri punches (LP/MP/HP) got 23475/44916/384
      #                                      want 28/32/36     MISMATCH
      # 0x02FBBE  Demitri kicks (LK/MK/HK)   got 20458/59918/47954
      #                                      want 40/52/60     MISMATCH
      # 0x048624  Q-Bee punches              got 63220/16633/26314
      #                                      want 36/36/32     MISMATCH
      SUMMARY: 0 passed, 1 failed

  followed by the "must NOT read thresholds live" advice block. The
  consequence is recorded in docs/move-record-notes.md: memory.read* below
  0x100000 does not return the data view, so scripts/state/move-data.lua's
  generated curves stay the right answer on the Lua side and the panel reads
  from them rather than from ROM.

  NON-VACUITY is structural rather than a separate check, and it works: the
  got/want columns are printed for every case, so a read that never happened
  shows as `got -1/-1/-1` rather than as silence. -1 is the pcall-failure
  sentinel and means something different from a wrong number -- unreachable
  address, not wrong image. Do not read the two as the same failure.

  Nothing here is timed and nothing is sampled on the frameskip clock; there
  is no savestate and no tick denominator to get wrong.

  FAIL LOOKS LIKE -- meaning, a result to DISBELIEVE rather than celebrate:
  `SUMMARY: 1 passed, 0 failed` with three MATCH lines. That would mean the
  Lua binding's view below 0x100000 changed under this repo. It is possible
  (it has changed from fbneo-rr mid-session before), but confirm against
  `python3 tools/box_tables_from_rom.py --inventory` before retiring
  move-data.lua's generated table on the strength of it. Also distinct, and
  not the same finding: `got -1/-1/-1` on all three, which is unreachability
  rather than the wrong view. `[OPEN]` exactly which view is returned --
  docs/game-loop.md §0 and docs/move-record-notes.md label it differently.
]]

local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "does a runtime ROM read below 0x100000 give the data view?",
  log = "verify_threshold_rom_read.log",
  marker = "THRESH_ROM_DONE",
  require = {},                 -- no savestate: the ROM is the ROM
}
if not run then return end
local log = run.log

local CASES = {
  { addr = 0x02FB40, want = { 28, 32, 36 }, what = "Demitri punches (LP/MP/HP)" },
  { addr = 0x02FBBE, want = { 40, 52, 60 }, what = "Demitri kicks (LK/MK/HK)" },
  { addr = 0x048624, want = { 36, 36, 32 }, what = "Q-Bee punches" },
}

local all_ok = true
for _, c in ipairs(CASES) do
  local got = {}
  for i = 1, 3 do
    local ok, v = pcall(memory.readword, c.addr + (i - 1) * 2)
    got[i] = ok and v or -1
  end
  local match = got[1] == c.want[1] and got[2] == c.want[2] and got[3] == c.want[3]
  all_ok = all_ok and match
  log(("# 0x%06X  %-26s got %d/%d/%d  want %d/%d/%d  %s"):format(
    c.addr, c.what, got[1], got[2], got[3],
    c.want[1], c.want[2], c.want[3], match and "MATCH" or "MISMATCH"))
end

Dev.check(run, all_ok,
  "runtime ROM reads below 0x100000 return the DATA view (thresholds match)")

if not all_ok then
  log("#")
  log("# The panel must NOT read thresholds live. Fall back to a generated")
  log("# table -- box_tables_from_rom.py gains --lua, following")
  log("# scripts/state/breakpoint-catalog.lua's generated-file convention.")
end

Dev.finish(run)
