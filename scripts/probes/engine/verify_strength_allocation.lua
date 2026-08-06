--[[
  WHERE IS BUTTON STRENGTH RESOLVED IN THE `_Attempt` PATH?

  ANSWERED STATICALLY, 2026-08-06 -- gate 1, not a probe. This file VERIFIES a
  known answer live; it did not discover it. Prefix is `verify_` for that
  reason. The answer, in one line:

    Strength is resolved DOWNSTREAM of the recogniser, inside the move's
    HANDLER, by a single routine shared by the whole cast:
    CHAR_SPCL_StrengthAllocation-P_Check (0x02904A) / -K_Check (0x029062).
    It reads the raw button bits and writes Player+0x102
    (MemoryMap.Player.INCOMING_MOVE_STRENGTH). [ROM]

  ------------------------------------------------------------------------
  THE ROM PATH, END TO END  [ROM]
  ------------------------------------------------------------------------

  `Special_Attempt_Handlers` (0x0BD57A) indexes ONE entry per MOTION, so
  Demitri has exactly one DE_ChaosFlare_Attempt (0x02FF7C) covering L, M, H and
  ES. Each entry is:

      lea.l   0x300(a6), a4        this move's motion-tracker slot
      jsr     INPUT_236+P_Check    the MOTION recogniser (0x029DCA)
      bne.w   DE_SPCL_ChaosFlare   the handler -- reached ONLY on a match

  1. THE RECOGNISER CANNOT SEE STRENGTH. Every INPUT_*_Check is a two-
     instruction shim -- `lea <descriptor>(pc), a3 / bra CheckArcInput` -- and
     the descriptor is 8 bytes: some direction words, then a BUTTON-GROUP MASK,
     then 0x00. Read the P and K descriptors of the same motion side by side
     and they differ in exactly ONE byte, the mask (dumped with
     `python3 tools/ghidra_rom.py --data 0x02A616 0x02A690`):

         0x02A616  236+P   00 04 00 06 00 12  0F  00
         0x02A61E  236+K   00 04 00 06 00 12  F0  00
         0x02A626  214+P   00 04 00 05 00 11  0F  00
         0x02A62E  214+K   00 04 00 05 00 11  F0  00

     0x0F is ALL THREE punches, 0xF0 ALL THREE kicks. One descriptor serves LP,
     MP and HP; nothing in it can tell them apart. Note 263+PP (0x02A646) also
     carries 0x0F -- even the "two-button" motions do not check the button
     COUNT here.

     ** Read the descriptors with `--data`, not `--code`. ** They are reached
     through a3, so they are a DATA-view read; the opcode view returns a
     different image below 0x100000 and prints plausible-looking garbage
     (`81 D4 AA A8 ...`). The PC-relative tables at 0x02909E below are the
     opposite case and need `--code`. Getting this backwards yields bytes that
     look like data and are not.

  2. THE HANDLER RESOLVES IT. DE_SPCL_ChaosFlare (0x030026) does its own
     guards, then:

         move.b  #0x00, 0x106(a6)     INCOMING_MOVE_VALUE -- WHICH move
         jsr     0x02904A             StrengthAllocation -- WHICH strength
         jmp     0x02984C             CHAR_ES-SPCL_ReduceMeter

  3. THE RESOLVER (0x02904A, P) reads the buttons and indexes a table:

         tst.b   0x3b4(a6)            INPUT_LOCK_2 -- bail if not human-driven
         move.b  0x126(a6), d0        INPUT_PRESSED
         or.b    0x128(a6), d0        OR INPUT_RELEASED  <-- see note below
         andi.w  #0x07, d0            punch bits only  (K path: #0x70, lsr #3)
         beq     rts
         add.w   d0, d0
         move.b  0x2909e(pc,d0.w), d1     strength
         move.b  0x2909f(pc,d0.w), d2     ES pair-code
         bmi     store                    d2 < 0 -> single button, no ES
         tst.b   0x109(a6)                METER_STOCKS
         bne     store
         lsr.b   #1, d2 / andi #3, d2     no meter: downgrade
         move.b  0x290ae(pc,d2.w), d1
         moveq   #0xFE, d2
       store:
         move.b  d1, 0x102(a6)        INCOMING_MOVE_STRENGTH
         move.b  d2, 0x107(a6)        ES pair-code / 0xFF / 0xFE

     The table (`python3 tools/ghidra_rom.py --code 0x02909E 0x0290B2`) is
     `00 FF 00 FF 02 FF 06 00 04 FF 06 02 06 04 06 06` then `00 00 02 00`:

       buttons        bits  d0   strength(+0x102)  +0x107
       LP             0x01   2   0x00              0xFF
       MP             0x02   4   0x02              0xFF
       HP             0x04   8   0x04              0xFF
       LP+MP          0x03   6   0x06 (ES)         0x00
       LP+HP          0x05  10   0x06 (ES)         0x02
       MP+HP          0x06  12   0x06 (ES)         0x04
       LP+MP+HP       0x07  14   0x06 (ES)         0x06

     So L/M/H = 0/2/4 and ES = 6. With METER_STOCKS == 0 an ES request is
     downgraded through `00 00 02 00` to the WEAKEST button pressed (LP+MP->L,
     LP+HP->L, MP+HP->M, LP+MP+HP->L) and +0x107 becomes 0xFE. The kick path
     shares the same table: `andi #0x70 / lsr #3` lands kicks on the same
     indices punches reach via `andi #0x07 / add.w`.

     THE `or.b 0x128(a6)` IS NOT A TYPO AND IS EASY TO MISREAD. The RELEASED
     edge is folded in beside the PRESSED edge, so a button let go on the tick
     the motion completes still counts toward the strength. Any probe that
     samples only INPUT_PRESSED will disagree with the game on release frames.

  4. SUPERS DO NOT USE THIS. DE_EX_MidnightBliss (0x0300C4) and
     DE_EX_DemonBillion (0x0300A8) set ACTION_STATE and INCOMING_MOVE_VALUE
     directly and never call 0x02904A. The resolver is the SPECIAL path
     (including the ES upgrade of a special). Stating it as "how VSAV picks
     attack strength" in general would be wrong.

  ------------------------------------------------------------------------
  IT IS CAST-WIDE, NOT A DEMITRI RULE  [ROM]
  ------------------------------------------------------------------------

  128 call sites reach the two resolvers -- 78 for the P variant, 50 for K --
  and every one of the 17 `Special_Attempt_Handlers` blocks contains at least
  one, Hyper-Zabel's single guard-cancel entry included. Counted by scanning
  the decrypted image for `jsr`/`jmp` to 0x02904A and 0x029062 and binning the
  hits by block:

      Bulleta 8  Demitri 6  Gallon 10  Victor 8  Zabel 7  Morrigan 9
      Anakaris 9  Felicia 7  Bishamon 11  Aulbath 7  Sasquatch 8
      Hyper-Zabel 1  Q-Bee 9  Lei-Lei 5  Lilith 7  Jedah 8  Oboro 8

  MO_SPCL_SoulFist (0x039920) has the identical shape to Demitri's -- guards,
  `move.b #0x04, 0x106(a6)`, `jsr 0x02904A`, `jmp 0x02984C` -- which is why
  this probe runs BOTH characters rather than publishing Demitri's rule as the
  cast's. Prejump is the standing reminder: 14 characters at 4 ticks and
  Anakaris at 3, and a single capture would have missed it.

  ------------------------------------------------------------------------
  WHY THIS PROBE WATCHES THE HANDLER AND NOT THE RECOGNISER
  ------------------------------------------------------------------------

  `bp_variant.lua` asked "does the same address fire for both buttons" and that
  question cannot be answered at the `_Attempt` address, because those
  addresses are the input CHECK: they run every frame whatever is pressed.
  Measured on a free rig 2026-08-06 (commit 5327bdb), Morrigan:

      hits       ground=3598 air=3589
      coincident ground=948  air=948

  Nine specials really came out, so the run was not vacuous -- and the
  coincidence counts came back IDENTICAL. Coincidence-with-a-special measures
  "was this check running", not "did this check MATCH", because both entries'
  checks run on every frame a special comes out. Morrigan is the sharpest case:
  her ground and air Soul Fist entries (0x03981A, 0x039828) call the SAME
  recogniser, 0x029DCA. Two non-discriminating metrics, one level apart.
  `[MEASURED 2026-08-06]`

  THE HANDLER IS THE DISCRIMINATOR. It sits behind the `bne`, so it executes
  only when the motion actually matched. This probe therefore counts BOTH and
  asserts they behave differently -- the entry must fire while nothing is
  pressed, the handler must not. That pair is the internal control that stops
  this file quietly repeating bp_variant's mistake.

  ------------------------------------------------------------------------
  RUN
  ------------------------------------------------------------------------

  Demitri (default), Chaos Flare:

    lemalta test --alongside \
      --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/verify_strength_allocation.lua \
      --log strength_allocation.log --marker STRENGTH_ALLOC_DONE --timeout 300

  Morrigan, Soul Fist -- the second character, and the run that decides whether
  this is a cast rule or Demitri's:

    VSAV_STRENGTH_CHAR=morrigan lemalta test --alongside \
      --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/verify_strength_allocation.lua \
      --log strength_allocation-morrigan.log --marker STRENGTH_ALLOC_DONE --timeout 300

  The log lands beside this script, at
  scripts/probes/engine/strength_allocation.log (or -morrigan). The rig must be
  EMPTY first -- `lemalta status`; a second instance stalls inside Dev.begin's
  settle and looks exactly like a hang here.

  ------------------------------------------------------------------------
  PASS  --  `SUMMARY: 27 passed, 0 failed`
  ------------------------------------------------------------------------

  and, in the body, these five lines with these values:

    # lp   strengths={0x00} bits={0x01} ...
    # mp   strengths={0x02} bits={0x02} ...
    # hp   strengths={0x04} bits={0x04} ...
    # lp2  strengths={0x00} bits={0x01} ...
    # idle entry=<large> handler=0 specials=0

  The verdict is those five lines, not the pass count. Specifically:

    * 0x00 / 0x02 / 0x04 for LP / MP / HP is the ROM table at 0x02909E
      confirmed live. A SINGLE value per phase matters as much as which value:
      two values in one phase means something other than the button is moving
      the strength.
    * `lp2` identical to `lp` is THE CONTROL. Without it a difference between
      LP and HP means nothing, because run-to-run variation would look the
      same. If lp2 disagrees with lp, discard the LP-vs-HP comparison entirely.
    * `idle handler=0` next to a LARGE `idle entry=` count is the other
      control, and it is the one that distinguishes this probe from
      bp_variant's non-answer. Both numbers are needed: the entry count proves
      the hooks were live and firing, the handler zero proves the handler is
      selective. `entry=0` means the hooks were dead and EVERY number below is
      meaningless, not that the game was quiet.

  FAIL LOOKS LIKE, in descending order of how easy it is to misread:

    * `specials=0` in any input phase -- the driven qcf produced no move, so
      the strengths are whatever was left in +0x102 from before. This reads
      exactly like a clean result if you only look at the strength line, which
      is why it is checked first and per phase.
    * `idle entry=0` -- registerexec never fired. Nothing was measured.
    * `idle handler>0` -- the handler ran with nothing pressed. Either the
      motion tracker carried in from the savestate, or the handler is not the
      discriminator this file claims. Do not paper over it; it invalidates the
      reframing above.
    * `alloc_p1=0` -- 0x02904A never ran on P1's struct (a6 != P1_BASE), so
      the bits this probe read are not the bits the game read.
    * `lp` and `hp` reporting the SAME strength -- the real refutation. It
      would mean strength is NOT resolved on this path and something upstream
      fixed it before the handler ran. Expected shape if that were true:
      identical strengths, identical bits, handler still firing. That is a
      publishable result, reported as a FAIL.
    * strengths like `{0x06}` where `{0x00}` is expected -- an ES was taken,
      i.e. two buttons registered when one was driven. Check the bits line;
      bits=0x05 not 0x01 says the driver held two buttons, not that the ROM
      table is wrong.
]]

local Dev       = require 'scripts.dev.harness'
local BP        = require 'scripts.core.breakpoints'
local MemoryMap = require 'scripts.state.memory-map'

local P       = MemoryMap.Player
local P1_BASE = MemoryMap.P1_BASE

-- 0x02904A is NOT in scripts/state/breakpoint-catalog.lua and will not be:
-- the catalogue is character-scoped and generated from per-character labels,
-- and this routine is shared by all 17 blocks. Hooked by address, with the
-- annotation label written down beside it so it is greppable either way.
local STRENGTH_ALLOC_P = 0x02904A    -- CHAR_SPCL_StrengthAllocation-P_Check

-- +0x107 is the ES pair-code the resolver writes beside the strength. It is
-- NOT in memory-map.lua; Ghidra calls it "Flag for a K-check special or super
-- move", which the bytes contradict -- the P path writes it too, from the same
-- table. Logged as an observation, deliberately not asserted on.
local ES_PAIR_CODE = 0x107

local TARGETS = {
  demitri = {
    code = "DE", savestate = "demitri", move = "Chaos Flare (qcf+P)",
    entry   = "DE_ChaosFlare_Attempt",   -- 0x02FF7C -- the input CHECK
    handler = "DE_SPCL_ChaosFlare",      -- 0x030026 -- the branch target
  },
  morrigan = {
    code = "MO", savestate = "morrigan", move = "Soul Fist (qcf+P)",
    entry   = "MO_SoulFist_Attempt",     -- 0x03981A
    handler = "MO_SPCL_SoulFist",        -- 0x039920
  },
}

local which  = (os.getenv("VSAV_STRENGTH_CHAR") or "demitri"):lower()
local TARGET = TARGETS[which] or TARGETS.demitri

-- Expected strength per button, straight off the ROM table at 0x02909E.
-- `bits` is what the resolver should see in INPUT_PRESSED|INPUT_RELEASED & 7.
local PHASES = {
  {name = "idle", button = nil,  strength = nil,  bits = nil},
  {name = "lp",   button = "lp", strength = 0x00, bits = 0x01},
  {name = "mp",   button = "mp", strength = 0x02, bits = 0x02},
  {name = "hp",   button = "hp", strength = 0x04, bits = 0x04},
  {name = "lp2",  button = "lp", strength = 0x00, bits = 0x01},  -- THE CONTROL
}

local WARMUP = 60    -- released, uncounted: lets the previous phase's move end
local WINDOW = 500   -- counted; the qcf program cycles every 46 frames

local run = Dev.begin{
  title = string.format(
    "Where is button strength resolved? %s / %s -- handler, not recogniser",
    TARGET.code, TARGET.move),
  log = (which == "demitri") and "strength_allocation.log"
                             or ("strength_allocation-" .. which .. ".log"),
  marker = "STRENGTH_ALLOC_DONE",
  savestate = TARGET.savestate,
  require = {
    character = {[1] = TARGET.code},
    in_match  = true,
    inputs    = true,
  },
}
if not run then return end        -- aborted; SUMMARY + marker already written

local log = run.log
local entry_bp, handler_bp = BP.get(TARGET.entry), BP.get(TARGET.handler)
Dev.check(run, entry_bp ~= nil and handler_bp ~= nil,
          "both catalogue entries resolve (" .. TARGET.entry .. ", "
          .. TARGET.handler .. ")")
if not (entry_bp and handler_bp) then Dev.finish(run); return end

log(string.format("# entry   %-30s @ 0x%06X  (input CHECK -- runs every frame)",
                  TARGET.entry, entry_bp.address))
log(string.format("# handler %-30s @ 0x%06X  (branch target -- the discriminator)",
                  TARGET.handler, handler_bp.address))
log(string.format("# alloc   %-30s @ 0x%06X  (shared by all 17 blocks)",
                  "CHAR_SPCL_StrengthAllocation-P_Check", STRENGTH_ALLOC_P))

-- ---------------------------------------------------------------------
-- Counters. `cur` is nil during warmup so hooks record nothing there.
-- ---------------------------------------------------------------------
for _, p in ipairs(PHASES) do
  p.entry, p.handler, p.alloc, p.alloc_p1, p.specials = 0, 0, 0, 0, 0
  p.strengths, p.observed_bits, p.es_codes = {}, {}, {}
  if p.button then p.driver = Dev.new_driver(run.keys, Dev.qcf_program(p.button)) end
end

local cur = nil

-- `bit` and `cpu` are FBNeo globals (scripts/state/cps2-hitboxes.lua and
-- scripts/probes/blockstun/investigate_blockstun_trace_v2.lua rely on them).
-- Check them HERE rather than discovering it inside a registerexec callback:
-- an error thrown in a hook leaves alloc_p1 at 0, which is indistinguishable
-- from "the resolver never ran on P1" -- a silent zero dressed as a finding.
-- Note `pcall(cpu.getregister, ...)` does NOT protect against a nil `cpu`;
-- the index happens before the call.
if type(bit) ~= "table" or type(bit.band) ~= "function"
   or type(cpu) ~= "table" or type(cpu.getregister) ~= "function" then
  Dev.check(run, false,
    "`bit` and `cpu.getregister` are both available -- needed to mask the "
    .. "punch bits and to tell whose struct the resolver ran on")
  Dev.finish(run); return
end

BP.on(TARGET.entry,   function() if cur then cur.entry   = cur.entry   + 1 end end)
BP.on(TARGET.handler, function() if cur then cur.handler = cur.handler + 1 end end)

-- Read the SAME two bytes the resolver reads, from the SAME struct, at the
-- moment it reads them -- rather than sampling P1 on the tick boundary and
-- hoping. a6 identifies whose struct it is: without that check a P2 call would
-- be counted as P1's and the bits would be someone else's.
memory.registerexec(STRENGTH_ALLOC_P, function()
  if not cur then return end
  cur.alloc = cur.alloc + 1
  local oka6, a6 = pcall(cpu.getregister, "a6")
  if not (oka6 and a6 == P1_BASE) then return end
  cur.alloc_p1 = cur.alloc_p1 + 1
  local pressed  = memory.readbyte(P1_BASE + P.INPUT_PRESSED)
  local released = memory.readbyte(P1_BASE + P.INPUT_RELEASED)
  -- OR, then mask to the punch bits -- exactly `or.b 0x128 / andi.w #7`.
  local bits = bit.band(bit.bor(pressed, released), 0x07)
  cur.observed_bits[bits] = (cur.observed_bits[bits] or 0) + 1
end)

local watch = Dev.new_move_watch(1)

-- ---------------------------------------------------------------------
local function set_summary(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks)
  for i, k in ipairs(ks) do ks[i] = string.format("0x%02X", k) end
  return "{" .. table.concat(ks, ",") .. "}"
end

local function only(t, want)
  local n, seen = 0, nil
  for k in pairs(t) do n = n + 1; seen = k end
  return n == 1 and seen == want
end

-- Both of these REQUIRE non-empty sets, and that is the point rather than a
-- detail. `not same_set(lp, hp)` alone passes when both phases recorded
-- NOTHING -- two empty sets are trivially "different" -- so a run that drove no
-- move at all would report the headline answer as confirmed. Empty is never
-- evidence here, in either direction.
local function same_set(a, b)
  if next(a) == nil or next(b) == nil then return false end
  for k in pairs(a) do if b[k] == nil then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function distinct(a, b)
  return next(a) ~= nil and next(b) ~= nil and not same_set(a, b)
end

-- ---------------------------------------------------------------------
local phase_i, phase_frame = 1, 0

emu.registerafter(function()
  run.frame = run.frame + 1
  if run.frame % 120 == 0 then Dev.hold(run) end

  local p = PHASES[phase_i]
  if not p then return end

  if phase_frame < WARMUP then
    cur = nil
    Dev.release_all()
    Dev.move_watch_tick(watch)          -- keep prev accurate across the gap
  else
    cur = p
    if p.driver then Dev.drive(p.driver) else Dev.release_all() end
    local before = watch.entries
    Dev.move_watch_tick(watch)
    if watch.entries > before then      -- a special STARTED on this tick
      p.specials = p.specials + 1
      local s  = memory.readbyte(P1_BASE + P.INCOMING_MOVE_STRENGTH)
      local es = memory.readbyte(P1_BASE + ES_PAIR_CODE)
      p.strengths[s]  = (p.strengths[s] or 0) + 1
      p.es_codes[es]  = (p.es_codes[es] or 0) + 1
      -- observed_bits is filled by the alloc hook ONLY. Recording last_bits
      -- here too would let the previous phase's button leak into this one's
      -- set on the first move, which is exactly the kind of cross-phase bleed
      -- the lp/lp2 control is supposed to be able to detect.
    end
  end

  phase_frame = phase_frame + 1
  if phase_frame < WARMUP + WINDOW then return end

  log(string.format(
    "# %-4s entry=%d handler=%d alloc=%d alloc_p1=%d specials=%d "
    .. "strengths=%s bits=%s es=%s",
    p.name, p.entry, p.handler, p.alloc, p.alloc_p1, p.specials,
    set_summary(p.strengths), set_summary(p.observed_bits),
    set_summary(p.es_codes)))

  phase_i, phase_frame = phase_i + 1, 0
  cur = nil
  if PHASES[phase_i] then return end

  -- ------------------------------------------------------------------
  -- Verdict. 27 checks: 1 catalogue + 3 idle + 4x5 input + 3 cross.
  -- ------------------------------------------------------------------
  local idle = PHASES[1]

  -- The hooks were alive at all. Without this every zero below is ambiguous
  -- between "the game did not do it" and "we were not watching".
  Dev.check(run, idle.entry > 0,
    "idle: the _Attempt entry FIRES with nothing pressed -- hooks are live, "
    .. "and the entry is not a discriminator (bp_variant's 948/948)")
  Dev.check(run, idle.handler == 0,
    "idle: the HANDLER does not fire with nothing pressed -- it IS the "
    .. "discriminator")
  Dev.check(run, idle.specials == 0,
    "idle: no special came out with nothing pressed")

  for i = 2, #PHASES do
    local q = PHASES[i]
    -- NON-VACUITY FIRST. A phase with no move makes every line under it noise.
    local moved = Dev.check(run, q.specials > 0,
      q.name .. ": a special actually came out (" .. q.specials .. ")")
    Dev.check(run, q.handler > 0,
      q.name .. ": the shared handler ran -- one handler serves this button")
    Dev.check(run, q.alloc_p1 > 0,
      q.name .. ": StrengthAllocation ran on P1's struct (a6 == P1_BASE)")
    Dev.check(run, moved and only(q.strengths, q.strength),
      string.format("%s: INCOMING_MOVE_STRENGTH is exactly {0x%02X}, got %s",
        q.name, q.strength, set_summary(q.strengths)))
    Dev.check(run, only(q.observed_bits, q.bits),
      string.format("%s: the resolver saw exactly {0x%02X} punch bits, got %s",
        q.name, q.bits, set_summary(q.observed_bits)))
  end

  -- The control, and the answer.
  local lp, mp, hp, lp2 = PHASES[2], PHASES[3], PHASES[4], PHASES[5]
  Dev.check(run, same_set(lp.strengths, lp2.strengths),
    "CONTROL: two runs of the SAME button agree (" .. set_summary(lp.strengths)
    .. " vs " .. set_summary(lp2.strengths)
    .. ") -- without this, LP vs HP means nothing")
  Dev.check(run, distinct(lp.strengths, hp.strengths),
    "ANSWER: LP and HP produce DIFFERENT strengths, resolved after the "
    .. "recogniser matched")
  Dev.check(run,
    distinct(lp.strengths, mp.strengths) and distinct(mp.strengths, hp.strengths),
    "ANSWER: all three strengths are distinct (L/M/H = 0/2/4, table 0x02909E)")

  log("# character: " .. TARGET.code .. " -- a rule measured on one character "
      .. "is that character's until a second one agrees")
  Dev.finish(run)
  BP.disarm_all()
  pcall(memory.registerexec, STRENGTH_ALLOC_P, nil)
  emu.registerafter(nil)
end)
