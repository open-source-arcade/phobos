--[[
  INVESTIGATION: can Lua read the program ROM at all?

      lemalta test --lua /home/nbee/dev/anita/phobos/scripts/investigate_rom_read.lua \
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
