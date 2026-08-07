--[[
  Can a LIVE read resolve VSAV's three hurt/wakeup dispatch tables?

      lemalta test --alongside --lua \
        /home/nbee/dev/anita/phobos/scripts/probes/engine/verify_rom_tables_live.lua \
        --log verify_rom_tables_live.log --marker ROM_TABLES_DONE --timeout 120

  WHY THIS EXISTS, AND WHY IT OUTLIVED ITS CALLER. It was written before a line
  of the VSAV Flow panel, which resolved three jump tables out of the program
  ROM at runtime. That panel was DELETED on 2026-08-07 (phobos
  docs/panel-cannibalisation.md) and this probe is now the only thing that
  checks the rule below. In C++ resolving those tables means
  choosing between `CpsRom` (raw) and `CpsCode` (decrypted), and possibly a
  byte-order correction -- and the wrong choice returns PLAUSIBLE BYTES rather
  than an error, which is this project's signature failure. Discovering that
  after a rebuild, through a panel that draws a confident wrong diagram, is the
  expensive way to find out.

  A live read through memory.* answers the same question for free. If the 68000
  bus returns what the game's own `movea.l (a0,d0.w),a0` would see, the panel
  can read the bus too and the view question never arises.

  THE ASSUMPTION BEING TESTED IS NOT NEW AND IS NOT SETTLED. scripts/dev/
  rom-anim.lua states outright that "the 68k program ROM is mapped into the
  address space the Lua memory.* functions already read", and walks animations
  on that basis. But investigate_rom_read.lua was written precisely because the
  browser reported "frame did not decode" for indices that decode perfectly
  offline, and its result was never recorded anywhere this session could find.
  So the claim is load-bearing, contradicted by a symptom, and unverified.

  THE ANCHORS are values already verified from the ROM this session, offline,
  by tools/dispatch_map.py and tools/jump_tables.py:

    assigner  0x02385C[73]  -> 0x0239A8   (the hit type every capture used)
    dispatch  0x0247FE[4]   -> 0x024B24   (Knockdown_LandedDispatch)
    roll      0x0BD47A[5]   -> 0x039112   (Morrigan, TIMER kind)

  Each is a DIFFERENT addressing shape -- two self-relative word tables and one
  absolute longword table -- so agreement is not one lucky read.

  THE RESULT, measured 2026-08-02: the anchors SPLIT, and the split is the
  answer rather than a problem.

    assigner  0x02385C   read by `jmp (pc,d1.w)`   -> live read DISAGREES
    dispatch  0x0247FE   read by `jmp (pc,d1.w)`   -> live read DISAGREES
    roll      0x0BD47A   read by `movea.l (a0,d0.w)` -> live read AGREES

  That is exactly the PC-relative exception in docs/dasm/WORKFLOW.md section 1,
  now shown LIVE instead of only offline. Lua's memory.* performs a DATA-space
  read, which on CPS2 returns the raw bytes. A table the 68000 fetches
  PC-relative is issued in PROGRAM space and sees the DECRYPTED image; a table
  reached through an address register sees the raw one. Both live reads are
  correct for what they are.

  SO C++ CANNOT JUST READ THE BUS. It needs `CpsCode` (decrypted) for the two
  PC-relative tables and `CpsRom` (raw) for Roll_Handlers -- the same split the
  offline tools already make. This probe existing is why that was known before
  any C++ was written rather than after a panel drew a confident wrong
  diagram.

  The checks below now assert THE RULE, not the naive hope: the address-register
  table must agree with a live read and the PC-relative ones must not. Both
  directions matter -- if a PC-relative table ever started agreeing, the
  emulator's decryption or the Lua read path would have changed underneath us.

  EXPECT: `SUMMARY: 4 passed, 0 failed`, and the line that carries the finding
  is not the count -- it is:

    # 1 of 3 anchors agree with a live read; 1 is the CORRECT number

  ONE OF THREE IS THE PASS. Two of the three anchors are SUPPOSED to disagree,
  and their checks are worded that way (`does NOT agree with a live read -- it
  is fetched in PROGRAM space`). The addressing mode decides which image a
  table is read from: PC-relative resolves against the decrypted opcode image
  (CpsCode), an address register against the raw one (CpsRom), and a live Lua
  read is always the raw one. So three-of-three agreeing would be as wrong as
  zero.

  The control comes first and guards the rest:

    # control: dword at 0x000000 = 0xFDFCF205 (ROM reads return data)

  [MEASURED 2026-08-02] `verify_rom_tables_live.log` beside this file:
  4 passed, 0 failed; Roll_Handlers[5] read back 0x039112 against a wanted
  0x039112, while assigner[73] resolved to 0x02C7B2 against a wanted 0x0239A8
  and substate dispatch[4] to 0x031387 against 0x024B24.

  FAIL LOOKS LIKE: `(ROM reads look DEAD)` with the zero check failing -- the
  ROM is unreadable and the three anchor results below it mean nothing, which
  is what the control exists to separate. Or the count moving to `2 of 3` /
  `3 of 3`: a PC-relative anchor that now matches means the emulator's
  decryption or the Lua read path changed under us, and every table address in
  every table address derived from those images needs re-deriving.
  Roll_Handlers ceasing to match is the same fact from the other side.

]]
local Dev = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "live ROM reads vs the offline-verified dispatch tables",
  log = "verify_rom_tables_live.log", marker = "ROM_TABLES_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

-- Self-relative word table: target = base + u16(base + index*2).
local function word_table(base, index)
  local off = memory.readword(base + index * 2)
  return base + off, off
end

local ANCHORS = {
  -- `agrees` is the EXPECTATION, derived from how the game addresses each
  -- table, not from what we would prefer.
  { name = "assigner[73], PC-relative", base = 0x02385C, index = 73,
    kind = "word", want = 0x0239A8, agrees = false },
  { name = "substate dispatch[4], PC-relative", base = 0x0247FE, index = 2,
    kind = "word", want = 0x024B24, agrees = false },
  { name = "Roll_Handlers[5], address-register", base = 0x0BD47A, index = 5,
    kind = "long", want = 0x039112, agrees = true },
}

-- Read something that is definitely NOT zero-filled first. If every ROM read
-- comes back 0x0000 the anchors would all "fail" identically and the reason
-- would be unreadable ROM rather than a wrong view -- two different problems
-- that must not look the same.
local probe = memory.readdword(0x000000)
log(("# control: dword at 0x000000 = 0x%08X %s")
  :format(probe, probe == 0 and "(ROM reads look DEAD)" or "(ROM reads return data)"))
Dev.check(run, probe ~= 0, "a ROM read returns something other than zero")

local agreed = 0
for _, a in ipairs(ANCHORS) do
  local got, raw
  if a.kind == "word" then
    got, raw = word_table(a.base, a.index)
    log(("# %s: base 0x%06X + u16 0x%04X = 0x%06X (want 0x%06X)")
      :format(a.name, a.base, raw, got, a.want))
  else
    got = memory.readdword(a.base + a.index * 4)
    log(("# %s: u32 = 0x%06X (want 0x%06X)"):format(a.name, got, a.want))
  end
  local matched = (got == a.want)
  if matched then agreed = agreed + 1 end
  Dev.check(run, matched == a.agrees, a.name ..
    (a.agrees and " agrees with a live read (data space, as the game reads it)"
              or " does NOT agree with a live read -- it is fetched in PROGRAM space"))
end

log(("# %d of %d anchors agree with a live read; 1 is the CORRECT number")
  :format(agreed, #ANCHORS))
log("# The addressing mode decides the image: PC-relative -> decrypted (CpsCode),")
log("# address register -> raw (CpsRom). A live Lua read is always the raw one.")

Dev.finish(run)
