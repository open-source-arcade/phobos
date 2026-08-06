--[[
  INVESTIGATION: can Lua read the program ROM at all?

      lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/investigate_rom_read.lua \
        --log investigate_rom_read.log --marker ROM_READ_DONE --timeout 120

  THE ASSUMPTION UNDER EVERYTHING. rom-anim.lua walks animations by reading
  the 68k program ROM through memory.readbyte/word/dword. That assumption was
  never tested -- it was inferred from the animation POINTER at 0xFF841C
  working, which is RAM, not ROM.

  The browser reports "frame did not decode" for indices that decode perfectly
  offline against the same addresses, and 772/772 of them decode there. So
  either the Lua memory API does not reach ROM, reaches it at a different
  address, or returns the raw encrypted bytes rather than the decrypted image
  Ghidra holds. Those need different fixes and look identical from the panel.

  This compares live reads against bytes taken from the flat image, at
  addresses spanning code, tables and animation data. It is the cheapest
  possible test of the largest unverified assumption in the stack.

  If every probe fails, ROM is unreachable and the browser must be fed a
  generated database instead of walking live. If some pass, the mapping is
  partial and the boundary is the finding. If bytes come back consistently
  WRONG rather than absent, we are reading the encrypted image.

  NOW ALSO CHECKING THE SHIFT CORRECTION. The first run of this probe found
  the Ghidra image drifts from the hardware by +0x1C and +0xF4 in two regions.
  Anakaris's corrected address is included to confirm the correction works,
  and four addresses across the +0xF4 region because Jedah and Lei-Lei STILL
  do not load while decoding perfectly offline against the corrected image.
  Either live memory diverges from that image up there, or there is a fourth
  region -- and those need different fixes.

  Log lands at scripts/probes/engine/investigate_rom_read.log.

  EXPECT: ONE check -- Dev.check(run, matched > 0). That is a floor, not a
  result: 1 of 12 passes it. It exists only to fail on the design-deciding
  case (nothing matches anywhere, so rom-anim.lua cannot walk ROM live and
  the browser needs a generated database). THE SUMMARY IS NOT THE ANSWER.
  Judge the "# N/12 readable, M/12 matched" line and the per-address column.

  As of the committed run -- scripts/investigate_rom_read.log, 2026-07-28
  (pre-move location; a fresh run writes beside this file): `[MEASURED]`

      # 12/12 readable, 7/12 matched the Ghidra image
      SUMMARY: 1 passed, 0 failed

  and the split is the finding, not the total:

      MATCH    all three Demitri addresses (0x12C362, 0x12C2FE, 0x134B0A)
      MATCH    all four +0xF4 addresses (AU 0x1D9118, LE 0x217360,
               LI 0x22FA58, JE 0x248D5C) -- so the +0xF4 correction is right
               and Jedah/Lei-Lei not loading is a bug in the Lua walk, not
               in the address
      DIFFERS  0x18AFEC and 0x18B008, the +0x1C region. 0x18B008 is off in
               its LAST BYTE ONLY (want ...19 7B A0, got ...19 7B BC), which
               is a wrong sprite-list pointer rather than a wrong region
      DIFFERS  0x0282D4 and 0x008E6C -- the only two probes below 0x100000

  THE TWO BELOW 0x100000 ARE NOT A MAPPING FAILURE. At 0x008E6C the run got
  `3E 1F B6 4E`, which is exactly the value docs/game-loop.md §0's `[ROM]`
  table lists as the RAW image at that address (decrypted there is
  0x00000000). So the read reaches ROM and returns a different VIEW than the
  Ghidra image holds. Below 0x100000 the two views disagree in 1,044,428 of
  1,048,576 bytes, so "DIFFERS" there is expected and carries no information
  about reachability. `[MEASURED]` + `[OPEN]`: which view exactly, is not
  settled -- docs/move-record-notes.md:3487 states the rule the other way
  round ("memory.read* below 0x100000 returns the OPCODE view", citing
  verify_threshold_rom_read.lua). Both agree the bytes are not the Ghidra
  image's; they disagree on the label. Do not cite either as settled.

  FAIL LOOKS LIKE:
    * "# 0/12 readable" and `SUMMARY: 0 passed, 1 failed`, with every line
      reading READ FAILED. ROM is unreachable from Lua and rom-anim.lua
      cannot work as written. This is the case the single check exists for.
    * a REGRESSION the check cannot see: any of the three Demitri addresses
      or the four +0xF4 addresses flipping MATCH -> DIFFERS while the
      SUMMARY still reports 1 passed. Compare the M/12 figure against 7/12
      above, address by address, before concluding anything.
    * 12/12 matched. That would mean the below-0x100000 view changed under
      this repo -- possible, it has changed from fbneo-rr mid-session
      before, but confirm against tools/ghidra_rom.py --data before acting.
]]

local Dev = require 'scripts.dev.harness'

local PROBES = {
  { addr = 0x12C362, want = { 0x07, 0x00, 0x00, 0x00, 0x00, 0x13, 0x4B, 0x0A }, what = "DE_idle frame record" },
  { addr = 0x12C2FE, want = { 0x00, 0x64, 0x01, 0x88, 0x02, 0xAC, 0x00, 0x64 }, what = "DE_anim_table" },
  { addr = 0x134B0A, want = { 0x00, 0x02, 0x00, 0x21, 0x00, 0x08, 0x00, 0x2F }, what = "DE_idle sprite-list" },
  { addr = 0x18AFEC, want = { 0x07, 0x00, 0x00, 0x00, 0x00, 0x19, 0x7B, 0xA0 }, what = "AN index 0 anim" },
  { addr = 0x197BA0, want = { 0x00, 0x02, 0x00, 0x29, 0x00, 0x16, 0x00, 0x2C }, what = "AN sprite-list" },
  { addr = 0x0282D4, want = { 0x60, 0x00, 0x60, 0x00, 0x00, 0x00, 0x20, 0x00 }, what = "gfx bank table" },
  { addr = 0x008E6C, want = { 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00 }, what = "frameskip patterns" },

  -- The +0x1C region, corrected. Anakaris is the character that first showed
  -- the shift, so his corrected address is the check that the correction works.
  { addr = 0x18B008, want = { 0x07, 0x00, 0x00, 0x00, 0x00, 0x19, 0x7B, 0xA0 }, what = "AN idx0 (+0x1C corrected)" },

  -- The +0xF4 region. Jedah and Lei-Lei still do not load, and they decode
  -- perfectly OFFLINE against the corrected image -- so either live memory
  -- diverges from that image up here, or there is a fourth shift region.
  -- These four span the region and will say which.
  { addr = 0x1D9118, want = { 0x07, 0x00, 0x00, 0x00, 0x00, 0x1E, 0x22, 0x44 }, what = "AU idx0 (+0xF4)" },
  { addr = 0x217360, want = { 0x08, 0x00, 0x00, 0x00, 0x00, 0x22, 0x34, 0x66 }, what = "LE idx0 (+0xF4)" },
  { addr = 0x22FA58, want = { 0x06, 0x00, 0x00, 0x00, 0x00, 0x23, 0xCA, 0x44 }, what = "LI idx0 (+0xF4)" },
  { addr = 0x248D5C, want = { 0x05, 0x00, 0x00, 0x00, 0x00, 0x25, 0xC0, 0x78 }, what = "JE idx0 (+0xF4)" },
}

local run = Dev.begin{
  title = "can Lua read the 68k program ROM, and does it match the Ghidra image?",
  log = "investigate_rom_read.log",
  marker = "ROM_READ_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local function hex(t)
  local o = {}
  for i, v in ipairs(t) do o[i] = string.format("%02X", v) end
  return table.concat(o, " ")
end

local matched, read_ok = 0, 0
for _, p in ipairs(PROBES) do
  local got, ok = {}, true
  for i = 0, 7 do
    local o, v = pcall(memory.readbyte, p.addr + i)
    if not o or v == nil then ok = false break end
    got[i + 1] = v
  end
  if not ok then
    log(("# 0x%06X  %-24s READ FAILED"):format(p.addr, p.what))
  else
    read_ok = read_ok + 1
    local same = true
    for i = 1, 8 do if got[i] ~= p.want[i] then same = false break end end
    if same then matched = matched + 1 end
    log(("# 0x%06X  %-24s %s"):format(p.addr, p.what, same and "MATCH" or "DIFFERS"))
    if not same then
      log(("#            want %s"):format(hex(p.want)))
      log(("#            got  %s"):format(hex(got)))
    end
  end
end

log(("# %d/%d readable, %d/%d matched the Ghidra image")
      :format(read_ok, #PROBES, matched, #PROBES))

-- Reported, not asserted, EXCEPT the one that decides the design: if nothing
-- matches, walking ROM live is not viable and the browser needs a generated
-- database. That is a fact worth failing on.
Dev.check(run, matched > 0,
          "at least one ROM address reads back as the Ghidra image has it")
if matched == #PROBES then
  log("# ROM is fully readable and matches. rom-anim.lua's assumption holds,")
  log("# so 'frame did not decode' is a bug in the Lua walk, not in access.")
elseif matched == 0 and read_ok > 0 then
  log("# Readable but WRONG everywhere -- this is a different image. Likely")
  log("# the raw encrypted ROM rather than the decrypted one Ghidra holds.")
elseif read_ok == 0 then
  log("# ROM is not reachable from Lua at all. rom-anim.lua cannot work as")
  log("# written; the browser needs a pre-generated database instead.")
else
  log("# PARTIAL. The boundary between what reads and what does not is the")
  log("# finding -- compare the addresses above.")
end
Dev.finish(run)
