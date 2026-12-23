--[[
  Central, named memory-address map for the VSAV (CPS2) training mode.

  This consolidates addresses that were previously hand-typed as raw hex
  literals across ~27 script files (often the same field re-derived
  independently in each file, sometimes inconsistently -- see
  MemoryMap.KNOWN_ISSUES below). Names and meanings were reverse engineered
  from the existing inline comments and field names in dummyState.lua,
  guardCancel.lua, healthAndMeter.lua, autoguard.lua and timers.lua, which
  already knew what these bytes meant -- they just repeated the knowledge
  by value instead of by name.

  Usage:
    local MemoryMap = require 'scripts.state.memory-map'
    local dashing = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.IS_DASHING)) ~= 0
    local dashing2 = memory.readbyte(MemoryMap.addr(P2, MemoryMap.Player.IS_DASHING)) ~= 0
    -- or, if you already have a base address (e.g. from a player object):
    local y = memory.readword(player.base + MemoryMap.Player.Y_POS)

  This file only adds names -- it does not change behavior anywhere yet.
  Callers still need to be migrated over from raw hex literals.
]]

local MemoryMap = {}

-- ---------------------------------------------------------------------
-- Struct bases
-- ---------------------------------------------------------------------

-- P1 and P2 each get an identical, fixed-size copy of the "fighter" struct.
MemoryMap.P1_BASE = 0xFF8400
MemoryMap.P2_BASE = 0xFF8800

-- Confirmed via guardCancel.lua, which reaches P2's struct from a P1 address
-- by adding this stride: memory.readbyte(0xFF8558 + 0x400) reads P2's block
-- stun timer starting from P1's 0xFF8558. P2_BASE - P1_BASE == 0x400.
MemoryMap.PLAYER_STRIDE = MemoryMap.P2_BASE - MemoryMap.P1_BASE

-- Shared/system-level state that is not duplicated per player.
MemoryMap.SYSTEM_BASE = 0xFF8000

-- ---------------------------------------------------------------------
-- Per-player struct offsets (add to P1_BASE / P2_BASE, or use MemoryMap.addr)
-- ---------------------------------------------------------------------

MemoryMap.Player = {
  -- *** THIS IS NOT A DWORD FIELD. *** Reading it as one spans 0x004..0x007
  -- on a big-endian 68000, which means every "ACTION_STATE value" in this
  -- codebase is really a compound test over four separate bytes: [MEASURED]
  --
  --   [0x004]   [0x005 = BLOCKING_OR_HIT_FLAG]   [0x006 = ACTION_SUB_STATE]   [0x007 = LANDED_STATE]
  --             (Status 1)                       (Status 2)
  --
  -- Verified 7/7 against independently-read Status 1 / Status 2 bytes in the
  -- same samples (scripts/probes/wakeup/investigate_actionable_gap_state.lua, Phase 28).
  -- So the two sentinels long documented here decompose as:
  --
  --   dword == 0x02020400  ->  st1=2, st2=0x04 (Walk),                    landed=0
  --   dword == 0x02020200  ->  st1=2, st2=0x02 (Stand/Crouch Transition), landed=0
  --
  -- and the claim they were "distinguishable from this field alone" was
  -- wrong: BOTH occur during an ordinary BLOCKED hit. Measured on clean
  -- blocks with no knockdown and no hitstun anywhere in the run --
  -- 0x02020400 at lp t49 and hp t66, 0x02020200 at mp t62 and hp t49.
  --
  -- Consumers currently treating these as "in hitstun" / "waking up" can
  -- therefore false-positive while blocking. Do NOT patch this by choosing
  -- new dword constants; test Status 1 / Status 2 / LANDED_STATE as the
  -- separate bytes they are. That needs the real hit and wakeup combinations
  -- measured first -- the Phase 28 run contains neither. [OPEN]
  --
  -- Written as a batch by "Wake-Up Status" (0x024996); see
  -- docs/dasm/wakeup.asm.
  ACTION_STATE          = 0x004,

  FACING                 = 0x00B, -- byte: 1 == facing right, 0 == facing left
  THROW_STATE            = 0x009, -- word: 0x4 == "is throw", 0x6 == "get throw" (dummyState.lua)

  -- Secondary action id, read together with/near ACTION_STATE.
  --   byte == 0x0E -> special move                byte == 0x10 -> ES move
  --   byte == 0x12 -> EX move                      byte == 0x16 -> dark force startup
  --   byte == 0x0C -> PROXIMITY BLOCK ("Status 2 Value = C Proximity
  --                    Block", annotated at 0x02777C / 0x02778E / 0x02C4F0 /
  --                    0x02C514 / 0x05B0B4). This is the automatic guard the
  --                    game applies when an attack comes out in range -- it
  --                    is a real state, not an inference from the ambiguous
  --                    BLOCKING_OR_HIT_FLAG.
  --   byte == 0x1A -> dark force recovery           word == 0x0606 -> jump-in attack
  -- Also exposed as bare literals 0xFF8406 (P1) / 0xFF8806 (P2) in dummyState.lua
  -- for the proxy_block / block_state / dashing checks -- same address.
  ACTION_SUB_STATE       = 0x006,

  -- NOT A FLAG -- an 11-STATE MACHINE. [ROM]
  --
  -- 0x02244C reads this byte and jumps through an 11-entry table at 0x02245A.
  -- The states have been NAMED on the community wiki since the KyleW era; we
  -- rediscovered the table shape without checking, which is the mistake the
  -- top of CLAUDE.md is about. Ghidra label -> published meaning:
  --
  --   0x00 Status1_0    Normal          0x02 Status1_2   Hurt or Block
  --   0x04 Status1_4    Throw           0x06 Status1_6   Be Thrown
  --   0x08 Status1_8    Win Pose        0x0A Status1_a   Time Up Lose
  --   0x0C Status1_c    Trigger Opponent Win-pose
  --   0x0E (unlabelled) Intro           0x10 Status1_10  Cursed
  --   0x12 Status1_12   Time Up Win     0x14 (unlabelled, unnamed anywhere)
  --
  -- The table has ELEVEN slots (0x00..0x14); the wiki names ten. 0x14 is
  -- unnamed in the wiki AND unlabelled in the annotations. 0x0E is likewise
  -- unlabelled in Ghidra but named "Intro" by the wiki.
  --
  -- This was long described here as having a "block/hit ambiguity", which
  -- framed an eleven-way state machine as a two-way one. Blocking and being
  -- hit ARE both 0x02 and are separated by ACTION_STATE (0x02020400 == hit,
  -- 0x02020200 == waking) -- but that is one distinction inside one state,
  -- not the whole field.
  --
  -- *** The recovery window is NOT in a sibling state. *** A previous version
  -- of this comment said the ten unmodelled states were "the most likely home"
  -- of the window the timeline only ESTIMATES. They are throws, win poses,
  -- intros, curse and time-up -- none is a recovery state, and the wiki's own
  -- 0x164 entry says Status 1 STAYS at 0x02 and leaves it some ticks after
  -- pushback ends. So the window lives INSIDE state 0x02, and the place to
  -- look is its handler at 0x0237C6.
  --
  -- *** THE STATUS 2 SUB-TABLE IS AT 0x0237D6, NOT 0x022614. *** [ROM,
  -- corrected 2026-08-06] This line said 0x022614 and "14 entries"; the
  -- instructions say otherwise and they are two lines long:
  --
  --   0x0237C6  move.b 0x6(a6), d0            ; ghidra: "Status 2 value"
  --   0x0237CA  move.w 0x237d6(pc, d0.w), d1
  --   0x0237CE  jsr    0x237d6(pc, d1.w)
  --
  -- Same UNSCALED PC-relative idiom the MOVE_SUBSTATE dispatch at 0x0247FA
  -- uses. Anyone who went looking at 0x022614 found a different table.
  --
  -- (dummyState.lua's is_blocking_or_hit reads this as a bare literal:
  -- 0xFF8405 for P1, 0xFF8805 for P2.)
  BLOCKING_OR_HIT_FLAG   = 0x005,
  CHAR_SEL_CURSOR        = 0x003, -- byte, character-select cursor position (stage-select.lua, P1 only observed)

  -- Written together (both 0x01 to disable, both 0x00 to re-enable) by
  -- controller.lua's set_player_input_lock() -- locks a player out of
  -- giving input.
  INPUT_LOCK_1           = 0x200,
  INPUT_LOCK_2           = 0x3B4,

  HITFREEZE_TIMER        = 0x05C, -- byte ~= 0 (framedata.lua)
  -- NOT merely a landing flag. It is the phase index of whichever sub-state
  -- machine is running, and there are three, each a dispatch on THIS byte,
  -- selected by MOVE_SUBSTATE (+0x140) through the 0x0247FE table:
  --
  --   MOVE_SUBSTATE 2  (block)     -> 0x024A22, 4 phases (0/2/4/6)
  --   MOVE_SUBSTATE 4  (knockdown) -> 0x024B24, 8 phases (0..14)
  --   MOVE_SUBSTATE 48 (wakeup)    -> 0x025D4C, 4 phases  [unreachable]
  --
  -- "byte == 4 on landing" was true of the block machine and read as a
  -- general fact; a knockdown reaches 8, which is outside that machine
  -- entirely. Full decode in docs/wakeup-decoded.md.
  LANDED_STATE           = 0x007, -- byte, phase index (dummyNeutral.lua is_jumping())

  -- Selects the hurt/knockdown animation: 0x027EC0 reads this, indexes the
  -- byte table at 0x028D00, adds 1, and resolves the result through the
  -- per-character HURT-animation array at 0x0BCF7A. The wiki names it
  -- "Get-Hit Type"; recorded here because the knockdown path reads it twice.
  --
  -- IT IS ALSO THE HIT/BLOCK DISCRIMINATOR, AND IT IS THE ONLY ONE. [ROM]
  --
  --   0xFF  the defender BLOCKED
  --   else  a real hit type, and it SELECTS THE WHOLE REACTION
  --
  -- The attacker-side resolver writes it: `move.b #$FF, 0x54(a1)` at 0x0183FC
  -- on the block arm (Ghidra: "Get-Hit Value = Block"), and the hit arm two
  -- instructions later calls Increase_Combo_Counter_and_Apply_Hit_Type_Effect
  -- (0x01841C), which is where +0x144 (combo) and +0x18E ("Get-Hit Flag" = 1)
  -- are set. A1 is the DEFENDER there; A6 is the defender in the reaction
  -- machine that reads it back.
  --
  -- This RESOLVES the [OPEN] on ACTION_STATE above -- "how do you tell a block
  -- from a hit". Not by the 0x02020400 / 0x02020200 dwords: those differ only
  -- in Status 2 (+0x006), which is a PHASE COUNTER inside the shared hurt/block
  -- machine, so neither value can ever separate the two and both occur on a
  -- clean block. The separator is this byte, one comparison:
  --
  --   0x02381E / 0x02383C   cmpi.b #$FF, 0x54(a6)  ->  beq 0x02393A
  --
  -- (Ghidra glosses those two sites "Get-Hit Type = FF CHEAP FINISH", which is
  -- the same fact seen from the round-end side: a cheap finish is a round ended
  -- on a blocked hit.) Everything else is a jump through the 80-entry table at
  -- 0x02385C, indexed by this byte -- see MOVE_SUBSTATE below.
  GET_HIT_TYPE           = 0x054, -- byte; 0xFF == BLOCKED

  -- Knockdown CLASS, and the index into the launch-kinematics tables.
  -- 0x028386 does: 0x028756[+0x5A * 2] -> {launch record, bounce record},
  -- each a 16-byte record at 0x0287A0 of {X vel, X accel, Y vel, Y accel} --
  -- the same record format Jump_StartUp uses at 0x0BDB7A. 37 types, 50
  -- records. [VERIFIED] type 0 predicts a Demitri 2HK knockdown's airborne
  -- duration exactly: 34 launch + 11 bounce = 45 ticks, measured 45.
  KNOCKDOWN_TYPE         = 0x05A, -- byte

  -- The floor reference Y. 0x0273E2 integrates velocity into +0x14 and calls
  -- the player landed when Y velocity is negative AND +0x14's high word has
  -- fallen below this; the knockdown machine then snaps +0x14 to it.
  FLOOR_Y                = 0x03A, -- word

  -- The gate into the wakeup sub-state (48), and DEAD. 0x02495E tests it and
  -- 0x024962 is the only branch into "Wake-Up Status" (0x024996) in the whole
  -- image -- but nothing writes it non-zero: the sole store is inside a bulk
  -- clear, no wider write covers the byte, and no absolute write to
  -- 0xFF857A/0xFF897A exists. Kept named so the next person finds the
  -- explanation rather than re-deriving the search. See wakeup-decoded.md #7.
  WAKEUP_GATE            = 0x17A, -- byte, never set; sub-state 48 unreachable
  -- 0x01 toward, 0xFF away, 0x00 none. NOT write-only -- that was wrong, and
  -- the reads are the whole mechanism: Set_Player_Roll_Data (0x02986A) tests
  -- it FIRST and returns early when it is already non-zero, which is exactly
  -- why trainers/rolling.lua can force a roll by writing it. Also read by
  -- GroundRollCheck (0x027D3A, picks the down-time table) and by the
  -- per-character roll handler (Morrigan 0x039126 / 0x0391CA, picks the
  -- animation and the X-velocity sign). Same byte as the jump type; the wiki
  -- calls it "Jump Type/Ground-Roll Type". See wakeup-decoded.md #11.
  ROLL_DIRECTION         = 0x00A, -- byte, r/w (rolling.lua resolves the side)
  DISABLE_GROUND_ROLL    = 0x11B, -- byte, non-zero -> Set_Player_Roll_Data returns early
  GROUND_ROLL_FLAG       = 0x186, -- byte, set to 1 by the roll branch (0x039134 fwd / 0x039150 back)
  -- Set by Set_Player_Roll_Data from FACING vs ROLL_DIRECTION (0x0298DE /
  -- 0x029906). Its only known consumer is GroundRollCheck, choosing between
  -- the two ROLL down-time tables. Both read 9 for hit type 73, so a run
  -- against that hit cannot tell them apart.
  ROLL_FACING_NORM       = 0x1A8, -- byte, facing XOR roll direction; picks which of the two ROLL down-time tables GroundRollCheck reads
  -- The per-character roll handler is Roll_Handlers[CHAR_ID] (0x0BD47A). There
  -- are THREE implementations, not two: a TIMER kind arming a fixed slide in
  -- +0x26 (Morrigan, Lilith, Q-Bee); an ANIMATION kind exiting when
  -- ANIM_NEW_FLAG (+0x21) goes negative, one cycle of that character's own roll
  -- block (0x024EA4 shared by five, plus Gallon and Lei-Lei); and a PHYSICS
  -- kind that HOPS -- phase 0 loads Y velocity and gravity and the slide phase
  -- runs Physics_IntegrateAndGroundTest (0x0273E2) until it reports the floor
  -- (Bulleta, Demitri, Victor, Bishamon, Felicia).
  --
  -- The slide phase is NOT always LANDED_STATE 6: phase 0 picks its own
  -- successor, so Bishamon goes 0->4->6, Demitri 0->2->4, Lei-Lei slides in 2,
  -- and four characters have no phase 6 at all.
  --
  -- MEASURED for the whole cast 2026-08-02, every value predicted from ROM
  -- first: 24 ticks for Morrigan, Lilith, Q-Bee, Anakaris, Aulbath, Sasquatch,
  -- Jedah, Bulleta, Demitri and Victor; 20 for Zabel, Gallon and Lei-Lei; 28
  -- for Bishamon; 13 for Felicia, who hops TWICE. See wakeup-decoded.md #14-17,
  -- docs/dasm/roll.asm, tools/roll_handlers_from_rom.py.
  CPU_ROLL_LATCH         = 0x20D, -- byte, once-per-knockdown gate on the CPU/RNG roll path (0x0298A6)

  -- The 29-handler sub-state machine: dispatch at 0x0247FA, jump table at
  -- 0x0247FE, indexed by this byte UNSCALED (word offsets relative to the
  -- table itself, not by ordinal). All 28 even values 0..54 are written by an
  -- immediate somewhere, so every handler is reachable; 56 has no writer and
  -- aliases into another handler's body. Writers cluster in one contiguous
  -- case_-labelled block (0x0238FC..0x0243A6), so sub-states are assigned a
  -- level up rather than by the handlers.
  --
  -- Value 10 is the DOWNED/GETUP state, and it is where the tech roll runs.
  -- Its only entry point is still 0x027D5A (Ghidra "Air_Hit"), but the name
  -- misled twice: it was called the "rising/wakeup phase" from sprite counts,
  -- then "AIRBORNE-HIT" from the entry label. MEASURED: Morrigan is in it with
  -- AIR_STATE == 0, on the ground, for 26-56 ticks after a sweep. Its handler
  -- (0x024E5C) increments PURSUIT_COUNT and then dispatches PER CHARACTER
  -- through Roll_Handlers (0x0BD47A, CHAR_ID*4), which is where roll-vs-getup
  -- is decided. See wakeup-decoded.md #11 and docs/dasm/roll.asm.
  --
  -- 0x027D52's `move.l #0x02020200, 0x4(a6)` writes FOUR bytes, and the last
  -- IS LANDED_STATE -- so entering this state silently resets +0x007 to 0.
  --
  -- DISTINCT from ACTION_SUB_STATE (+0x006), which is a different machine
  -- with its own dispatch. How the two constrain each other is unestablished.
  -- Read it with tools/dispatch_map.py 0x0247FA.
  --
  -- WHAT DECIDES IT: it is a FUNCTION OF GET_HIT_TYPE (+0x054). [ROM 2026-08-06]
  --
  -- The 70 writer sites are not scattered logic -- 68 of them are the arms of
  -- ONE 80-entry jump table, inside the Status-1 == 2 machine's Status-2 == 0
  -- entry handler:
  --
  --   0x02383C  cmpi.b #$FF, 0x54(a6)      ; BLOCKED?
  --   0x023842  beq.w  0x02393A            ;   -> 18, then 2 if grounded
  --   0x023846  tst.w  0x156(a6)           ; CURSED?
  --   0x02384A  bne.w  0x023E8C            ;   -> 22
  --   0x02384E  move.b 0x54(a6), d0        ; otherwise the hit type
  --   0x023852  add.w  d0, d0
  --   0x023858  jmp    0x02385C(pc, d1.w)  ; 80 entries
  --
  -- So "which reaction am I locked into" is decided by the ATTACKER's move
  -- record, once, at contact. The defender's machine then REWRITES +0x054 as
  -- the hurt-animation index (e.g. 0x0239EA), which is why one byte serves as
  -- both selector and animation id, and why reading it late tells you the
  -- animation rather than the class.
  --
  -- NAMES, three verified here and the rest from a survey. Only the first two
  -- were disassembled end to end for this entry; treat the others as leads.
  --
  --   [ROM]   2   GROUND BLOCK. Fall-through at 0x02395A, reached from the
  --               0xFF sentinel when AIR_STATE is 0 (tst at 0x023954). The same
  --               straight line arms BLOCK_STUN_TIMER and TECH_HIT_TIMER to 14
  --               and picks anim 0x0C standing / 0x0D crouching.
  --   [ROM]  18   AIR BLOCK. 0x02393A writes 18 unconditionally and KEEPS it
  --               when AIR_STATE is non-zero; anim 0x0E.
  --   [ROM]   4   KNOCKDOWN, 10 DOWNED -- as decoded in wakeup-decoded.md.
  --   [OPEN] 22   CURSED reaction -- sole entry 0x023E8C, gated on CURSE_TIMER.
  --   [OPEN] 36 / 20  the two handlers that call Stagger-State/DizzyState
  --               (0x0260AC), from 0x025796 and 0x0252D8.
  --   [OPEN] 42   the item / ES-guard-cancel stun; 0x024256 loads +0x146 from
  --               the strength table at 0x02429C (60/60/60/30).
  --   [OPEN] 54   0x025F50, the richest unnamed handler -- Mass-Flag-Clearing,
  --               the combo lookup, THROW_INVULN_TIMER. Probably the
  --               throw-reception state; NOT asserted, no annotation says so.
  --   [OPEN] 0, 8 the two remaining stun states. attack-phases-decoded.md's
  --               pushback gate admits +0x140 in {0, 2, 8}, so 0/2/8 are the
  --               three states the pushback curve walks in.
  --
  -- The other 15 are reachable and unnamed. `tools/substate_graph.py --report`
  -- prints coverage and the writer site for each; only 4 of 28 have ever been
  -- OBSERVED live, so the ROM claim is much stronger than the measured one.
  MOVE_SUBSTATE          = 0x140, -- byte, the 0x0247FA dispatch

  X_POS                  = 0x010, -- word. MEASURED: range 117 on a walk, 0 on
                                  -- a jump and 0 standing still
                                  -- (investigate_position_fields.lua).
  -- MEASURED: range 76 on a jump, 0 on a walk, 0 standing still.
  --
  -- HEIGHT ABOVE GROUND, NOT SCREEN Y -- up is LARGER. Getting this backwards
  -- costs a whole experiment quietly: taking the minimum as the peak of a
  -- jump returns the GROUND value every time, which reads as "the field never
  -- moves" rather than as a sign error. That is exactly what happened in
  -- investigate_char_tables.lua, and the offset was blamed before the
  -- convention was.
  Y_POS                  = 0x014, -- word

  -- Animation pipeline. RE'd in the fbneo-rr fork via the objtap Cps2ObjDraw
  -- sprite tap, not from any training-mode code -- see that repo's
  -- docs/sprite-sheet-correlation-plan.md (Phase 3b-3h) and vsav-knowledge's
  -- data/animation-pipeline.json. Nothing in phobos reads these yet; they're
  -- recorded here because the Ghidra annotation bridge generates its RAM half
  -- from this file, so naming them here is what gets them into the debugger's
  -- annotations. Confirmed on BOTH players at the usual PLAYER_STRIDE.
  --
  -- ANIM_FRAME_PTR is the spine: a pointer into that character's own animation
  -- table that advances by 0x18 (one 24-byte entry) per displayed frame. Each
  -- entry's +0x04 is a longword to a sprite-list block, whose +0x05 is a piece
  -- count followed by 4-byte piece descriptors: [tile#(word)][size][ctrl],
  -- where size == ((height-1) << 4) | (width-1) in 16x16 tiles and ctrl is
  -- 0x20 flip X, 0x40 flip Y, 0x1F palette line [ROM 0x01B234].
  ANIM_FRAME_PTR         = 0x01C, -- longword, 219 changes / 217 (99%) lockstep with tile-set changes
  ANIM_TIMER             = 0x020, -- byte, advances ~every displayed frame -- the per-frame driver
  ANIM_NEW_FLAG          = 0x021, -- byte, flips when a new animation begins (36/36, 100%)
  -- +0x20..+0x23 ARE ONE LONG OF FRAME DATA. Animate_Frame's `move.l (a0), 0x20(a6)`
  -- (0x027EEC) copies the current frame record's first four bytes in one go, so the
  -- duration, the flags and these two are refreshed together whenever the animation
  -- cursor advances -- confirmed live by a write-hook (one writer, every firing on a
  -- frame boundary).
  ANIM_FRAME_B2          = 0x022, -- byte 2 of the frame record; an X displacement in some move code (0x040C98 adds it to X_POS)
  ANIM_FRAME_MARK        = 0x023, -- byte 3 of the frame record: a per-frame CUE with NO single global meaning -- the consuming state decides. Used one-shot: 603 reads against 204 clr.b consumptions and only ~13 direct writes, and the shared-engine consumers (0x026A3A, 0x026C5E) show the idiom exactly -- test, act, then clr.b to consume. It is NOT a boolean: 8 distinct values across hurt animations (96.9% zero) but 84 across the main table, read by 487 different routines. In the WAKEUP handlers it means "this phase ends here": Q-Bee's roll recovery and get-up run until it goes negative (0xFF), Felicia's get-up until it reaches zero, and reading the frames from ROM reproduces all three exactly (15, 16, 10). What specific values mean in ATTACK animations is [OPEN]

  -- FIELDS INSIDE THE 24-BYTE ANIMATION FRAME ENTRY that ANIM_FRAME_PTR points
  -- at -- NOT player-struct offsets. Grouped here because that is where a
  -- reader will look for them.
  --
  --   frame+0x0A  attack-box slot id      (MoveRecord selector; long known)
  --   frame+0x0B  GUARD KIND -- see below
  --   frame+0x12  throw-position record id
  --   frame+0x16  attack-sound id
  --
  -- +0x0B IS THE GUARD PREDICATE OF THE WHOLE GAME. [ROM 2026-08-07] A player
  -- blocks IF AND ONLY IF the animation frame they are currently DISPLAYING is
  -- a guard frame -- the block/hit decision is not a function of any state
  -- byte. `?_Get-Hit` (0x018230) reads it off the DEFENDER (a1) and branches:
  --
  --     0x0182F2  movea.l $1C(a1),a0     ; the defender's ANIM_FRAME_PTR
  --     0x0182F6  move.b  $0B(a0),d0
  --     0x0182FA  ble.w   $01840C        ; <= 0 (SIGNED) -> HIT
  --
  --     0 not a guard frame   1 standing   2 crouching   3 air
  --
  -- THE TEST IS SIGNED, so 0x80..0xFF are NOT guard frames -- Demitri's
  -- `Knocked_Down?` entry (0x130D1C) holds 0xFE, and a `~= 0` predicate would
  -- report a knocked-down player as guarding. Use `0 < v < 0x80`.
  --
  -- DO NOT let a disassembler name this one: +0x0B is FACING in the PLAYER
  -- struct, so a tool that assumes A0 holds a player base renders it as FACING.
  -- A0 is an animation frame entry here.
  --
  -- Every character's table holds one contiguous 4/4/1 run of guard frames
  -- (Demitri 0x12CC5A, Anakaris 0x18C054, Q-Bee 0x204066), whose four-frame
  -- halves are sprite-pointer palindromes. Predicate:
  -- scripts/state/guard.lua. Full decode: docs/guardability-decoded.md.
  --
  -- +0x12 indexes CharDirectories.THROW_POSITION[attacker] then that block's
  -- u16 header by the VICTIM's char id, reaching an 8-byte record of
  -- {int16 dx, int16 dy, u8 pal_xor, u8 facing_xor, u16 victim_anim}. It
  -- teleports the victim to attacker-relative coordinates. Decoded at 0x02802E.
  --
  -- +0x16 indexes CharDirectories.ATTACK_SOUNDS[owner], 8 bytes per record.
  -- IT IS AUDIO, not an object spawn -- the dispatch it reaches (0x004CE2 ->
  -- 0x003316) computes X(a6) - X(a3), clamps to [0, 0x17F] (383 = the CPS2
  -- screen width) and indexes a byte table at 0x003366 that ramps monotonically
  -- 9 -> 23. That is a stereo PAN curve, fifteen positions left to right.
  -- Recorded emphatically because a careful reader decoded this same record as
  -- an object-spawn table and built a conclusion on it; the Ghidra label is
  -- "character_attack_sounds?" and the question mark was doing real work.
  ANIM_FRAME_SIZE        = 0x018, -- 24 bytes per animation frame entry

  -- Base of THIS character's move-data table: a numbered list of 32-byte
  -- slots, one per attacking moment (damage, hitbox, stagger). Which slot the
  -- current animation frame uses is the frame's own SLOT_ID byte, and the
  -- address is base + SLOT_ID*32. Per-character; Demitri reads 0x093EF4,
  -- Morrigan 0x09F390. Slot COUNT is per-character too and is bounded by
  -- tools/box_tables_from_rom.py --bounds (Demitri 83, Bishamon 104); reading
  -- past the end returns bytes that still look like a valid slot.
  -- Long known as the "Attack Box Table Pointer" -- it is that AND the
  -- per-move properties table; same bytes, one table. See MemoryMap.MoveRecord.
  MOVE_DATA_TABLE        = 0x08C, -- longword, pointer into ROM

  -- IT IS THE GRAPHICS BANK AFTER ALL, and it is a WORD. The community label
  -- was right; the disproof was the bug. SetPlayerGraphicsBank (0x0282B8) is
  -- four instructions:
  --
  --     MOVEQ  #0,D0
  --     MOVE.B (A6+$0382),D0             D0 = CHAR_ID
  --     ADD.W  D0,D0                     x2, word table
  --     MOVE.W (PC,D0.W,$12),(A6+$0018)  table 0x0282D4 -> here
  --
  -- The table reads 6000 6000 0000 2000 6000 0000 4000 ... so Demitri
  -- (CHAR_ID 1) gets 0x6000 and Morrigan (5) gets 0x0000. The tile page is
  -- (word & 0x6000) << 3: 0x30000 and 0x00000 respectively, matching every
  -- live capture.
  --
  -- The earlier "NOT gfxbank" note came from reading 0x6000E000 here as a
  -- LONGWORD and judging it nonsense. The top half is the bank. It is also
  -- still true that the page reaches the hardware as two bits of the
  -- object-table entry -- this is where the game gets them FROM.
  GFX_BANK               = 0x018, -- word; page = (value & 0x6000) << 3

  -- PHASE-DEPENDENT. On the select screen this is the char-select timer; in a
  -- match it is the knockdown/roll countdown, loaded twice from different
  -- places and counted down by whichever machine is running:
  --   GroundRollCheck (0x027D1A) -> the DOWN-TIME, from one of three tables at
  --     0x028BE0 / 0x028C40 / 0x028CA0 by GET_HIT_TYPE. MEASURED 10 no-roll,
  --     9 rolling, for hit type 73.
  --   Morrigan roll phase 4 (0x03919A) -> 0x18 = the 24-tick roll SLIDE.
  -- Measure it as the countdown's LENGTH: its first sampled value is
  -- sampling-phase dependent and read 9 for a loaded 10. See wakeup-decoded #11.
  -- +0x026 IS THE GENERIC COMMITTED-PHASE COUNTDOWN, not three special cases.
  -- [ROM 2026-08-06]
  --
  -- This entry had three names -- CHARSELECT_TIMER, DOWN_TIMER, FLOAT_TIMER --
  -- each recorded as the byte's meaning in one situation, which made it look
  -- like a byte three unrelated features happened to borrow. It is not.
  -- TWENTY-FOUR of the 28 MOVE_SUBSTATE handlers both LOAD it with a constant
  -- and `subq.b #1` it every tick. It is the shared "ticks left in whatever
  -- this player is committed to" field, and the knockdown is one row of it:
  --
  --     python3 tools/dispatch_map.py 0x0247FA | awk '/^\[0x/{h=$1} /\+0x026/{print h,$0}'
  --
  --   substate  preload            substate  preload
  --      2  0x0A  10 GROUND BLOCK     30  0x30  48  (loads, no decrement here)
  --      4  0x28  40 knockdown        34   --       decrements only
  --      6  0x0D  13                  36  0x40  64  stagger/dizzy
  --      8  0x0A  10                  38  0x1E  30
  --     12  0x18  24                  40  0x01   1
  --     14   --      decrements only  42  0x10  16  item / ES-GC stun
  --     16  0x0C  12                  44  0x2C  44
  --     22  0x08   8  cursed          46  0x0A  10
  --     24  0x78 120                  48   --       decrements only
  --     26  0x78 120                  50  0x12  18
  --     28  0x78 120                  54  0x1E  30
  --     32  0x78 120
  --
  -- Untouched by this byte: 0, 10 (downed -- the roll handlers arm it instead),
  -- 20, 52.
  --
  -- WHY IT MATTERS TO THE PHASE VIEWER. "You have guarded and are locked in" is
  -- the case the viewer could not draw, and a countdown for it is a byte we
  -- already read. `[OPEN]` and it is the load-bearing caveat: the PRELOAD is
  -- not proof of the phase's LENGTH -- the knockdown handler loads 0x28 (40)
  -- and the real down-time comes from the roll tables, so 40 is a ceiling there
  -- rather than the answer. Read the LIVE byte, which is what the wakeup model
  -- already does; use the preload only to recognise the state. Measuring block
  -- against the wiki's 11-tick figure and the ROM's 14 is the obvious next run.
  CHARSELECT_TIMER       = 0x026, -- only ever referenced commented-out (gameState.lua)
  DOWN_TIMER             = 0x026, -- in-match alias: knockdown down-time (10 no-roll / 9 rolling, hit type 73), then reloaded by the TIMER-kind roll handlers as the slide length. THREE roll mechanisms exist, not two: TIMER arms this byte and counts it down (Morrigan, Lilith, Q-Bee); ANIMATION arms nothing and exits when ANIM_NEW_FLAG (+0x21) goes negative, one cycle of that character's OWN roll block (0x024EA4 shared by five, plus Gallon and Lei-Lei); PHYSICS makes the roll a ballistic HOP, phase 0 loading Y velocity and gravity and the slide phase running Physics_IntegrateAndGroundTest (0x0273E2) until it reports the floor (Bulleta, Demitri, Victor, Bishamon, Felicia). The slide is NOT always LANDED_STATE 6 -- phase 0 picks its own successor, so Bishamon goes 0->4->6, Demitri 0->2->4, Lei-Lei slides in 2, and four characters have no phase 6 at all. MEASURED for the whole cast 2026-08-02, every value predicted from ROM first: 24 ticks for Morrigan, Lilith, Q-Bee, Anakaris, Aulbath, Sasquatch, Jedah, Bulleta, Demitri and Victor; 20 for Zabel, Gallon and Lei-Lei; 28 for Bishamon; 13 for Felicia, who hops TWICE. Measure this byte as the countdown's LENGTH -- its first sampled value is sampling-phase dependent and reads 9 for a loaded 10
  -- THIRD claimant of the same byte, added 2026-08-06. While Q-Bee is in
  -- Float (LANDED_STATE == 0x10) +0x026 is the FLOAT countdown: armed by the
  -- entry action at 0x027466 from the 3-byte table at 0x027498 (24 neutral /
  -- 32 forward / 16 back) and counted down by the state handler at 0x022DDA,
  -- which also uses `+0x026 & 0x1F` as the index into its Y-offset wave. So
  -- this byte is a knockdown timer, a roll-slide length AND a float timer
  -- depending on which sub-state machine is running -- qualify every read of
  -- it with LANDED_STATE, never with the character alone (Q-Bee is a
  -- TIMER-kind roll character too, so both meanings are live for HER).
  -- Decode: docs/qbee-float-decoded.md; audit: tools/qbee_float_from_rom.py.
  FLOAT_TIMER            = 0x026, -- Q-Bee, and only while LANDED_STATE == 0x10
  CHARSELECT_TIME_LIMIT  = 0x027, -- only ever referenced commented-out ("infinite char select time")

  -- THE AIRBORNE BYTE. `~= 0` is right, and unlike most one-line claims in
  -- this file it is the GAME's test rather than ours: of the 418 instructions
  -- addressing $38(A6) in code where A6 is a player, 96 are reads, 95 of those
  -- are a bare `tst.b`, and 94 of those branch on Z. The two exceptions are
  -- both decoded below. 418 is an UPPER BOUND -- the split is by address range
  -- (0x01F000..0x0546A3) minus the one object handler found inside a character
  -- block, and other intruders may remain. [ROM 2026-08-07]
  --
  -- SET AT TAKEOFF, CLEARED BY THE GROUND TEST. The shared airborne machine is
  -- Status2_6 (0x022A0E), reached when ACTION_SUB_STATE (+0x006) is 6 through
  -- the dispatch at 0x0225C4 / table 0x0225EE, and dispatching internally on
  -- LANDED_STATE (+0x007) through the table at 0x022A24:
  --   arm 0 (0x022A38) PREJUMP -- waits for ANIM_NEW_FLAG, then 0x022A48
  --                    `move.b #1,$38(A6)`
  --   arm 2 (0x022A6C) AIRBORNE -- `bsr $273E2` (integrate + ground test);
  --                    on the floor, 0x022A72 snaps Y to FLOOR_Y and 0x022A7C
  --                    `clr.b $38(A6)`
  -- That landing idiom is the rule: of 119 `clr.b $38(A6)` sites, 77 sit
  -- within 40 bytes of `move.w $3A(A6),$14(A6)` and 65 within 40 bytes of a
  -- call to 0x0273E2.
  --
  -- THE VALUES. 138 sites write #1 (takeoff), 100 clear it, 39 write #0xFF,
  -- 1 writes #2, and 44 are register-fed or table-fed and unread. 0xFF is ALSO airborne -- it marks becoming airborne by a HIT
  -- REACTION (the 0x0239BA..0x025C72 cluster inside the MOVE_SUBSTATE handler
  -- block, ten of them beside the launch-kinematics call `bsr $28386`) or by a
  -- ballistic character move (0x02DEBC Bulleta, 0x0310D4 Demitri, 0x035A94
  -- Zabel, 0x0408DC/0x040972 Felicia, 0x042FB0 Bishamon). It is cleared by the
  -- same landing idiom.
  --
  -- IT IS SIGNED AT EXACTLY ONE SITE. 0x02920C `tst.b $38(A6)` / 0x029210
  -- `bpl.w` falls through only for 0x80..0xFF, inside a gate gated on
  -- `cmpi.b #6,$382(A6)` -- an ANAKARIS-only option requiring him to be
  -- airborne BY REACTION rather than by jump. `== 0xFF` is narrower than the
  -- ROM and `~= 0` wider; scripts/state/airborne.lua's is_launched() is the
  -- test. Same shape as guard.lua's `ble`.
  --
  -- 2 IS LILITH'S, and hers alone: 0x04EB42 writes it while entering the
  -- airborne machine (0x04EB3A sets +0x004 to 0x02000602), and her air throw
  -- is the one `cmpi.b` in the image -- 0x04D8CE `cmpi.b #2,$38(A6)`, which
  -- re-faces her from INPUT_SIDE. It is non-zero so every zero-test sees it as
  -- airborne, and non-negative so Anakaris's sign test excludes it.
  --
  -- GLOBAL BY CONSTRUCTION. Anakaris is vectored out of the shared machine at
  -- 0x022A0E, and his own machine re-implements the convention: 0x0267CC
  -- `move.b #1,$38(A6)` at takeoff, and 0x026A00 / 0x026ACA / 0x026C16 /
  -- 0x026E18 clearing it (each a `moveq #0,D0` then `move.b D0,$38(A6)`) right
  -- after the FLOOR_Y snap. Q-Bee is NOT vectored out, and her Float arm
  -- (0x022DDA) never touches this byte -- which is why AIR_STATE survives
  -- Float and LANDED_STATE == 2 does not. PREFER IT TO LANDED_STATE.
  --
  -- BEWARE THE OBJECT BANK. Projectiles and helper objects share the player
  -- struct's shape (MemoryMap.Projectile), and +0x038 on one is an unrelated
  -- scratch field -- that is where the exotic values (3, 4, 8, 0x18, 0x20),
  -- the `subq.b #1` countdowns and the 37 `cmp.b $38(A6),Dn` sites live. Most
  -- sit above 0x0546A4 but NOT all: 0x04FA1A..0x04FB1C is an object handler
  -- inside LILITH's character block. Classify a site by its field usage, not
  -- by its address. 0x01DC96/0x01DE04/0x01E332/0x01E722 and the `eori.b` sites
  -- at 0x01DF16/0x01E47C/0x01E822 are ?_ManageStage&Camera, where A6 is the
  -- camera. 0x03E686 is a data-region false positive.
  --
  -- [OPEN] 44 player-context writers are register-fed or table-fed and were
  -- not read; 0x03EB68 copies ANIM_FRAME_MARK (+0x023) into this byte and
  -- 0x044648 writes it from a ROM table at 0x044655. Also [OPEN] whether 0xFF
  -- can ever be live while the player is on the floor.
  --
  -- Sub-states are NOT in this byte: Float is LANDED_STATE 0x10
  -- (qbee-float.lua), air block is MOVE_SUBSTATE 18 (chosen off THIS byte at
  -- 0x023954), air guard is guard kind 3 (guard.lua), and rising/falling is
  -- Y_VELOCITY's sign, which this decode did not establish.
  -- Predicate: scripts/state/airborne.lua.
  -- Probe: scripts/probes/physics/verify_airborne_state.lua.
  AIR_STATE              = 0x038, -- byte ~= 0 (values 0, 1, 2, 0xFF)
  -- Ghidra calls this "Attack Hit Flag". It is the CHAIN PERMISSION: set to 1
  -- on the ATTACKER at 0x018230, in the routine that registers a connection
  -- (hit or block), and cleared at 0x028EFA the instant a chain consumes it --
  -- so it is one-shot, and one chain per connection is what enforces it.
  -- The chain path refuses without it (0x028E66); Renda_Check is called at
  -- 0x028E5E, BEFORE this gate, and never reads it. That is why renda works on
  -- a whiff and a chain does not. [ROM]
  ATTACK_CONNECTED       = 0x039, -- byte ~= 0, one chain's worth of permission

  -- Airborne kinematics, all signed longwords in a fixed-point unit where
  -- 65536 = one pixel (Demitri's neutral jump is 507904 = 7.75 px/tick up).
  --
  -- `Jump_StartUp` (0x027A34) writes all four at takeoff from a per-character
  -- table at 0x000BDB7A -- 48 bytes per character, three 16-byte entries
  -- selected by direction (neutral / forward / back). The table's word order
  -- is NOT the memory order: it reads {X vel, X accel, Y vel, Y accel} and
  -- stores them to +0x40 / +0x48 / +0x44 / +0x4C. Both X fields are negated
  -- when the player faces left (`TST.B 0x0B(A6)`); neither Y field is.
  --
  -- [VERIFIED] against the running game, not just decoded:
  -- scripts/probes/engine/investigate_jump_table_verify.lua drives a neutral and a forward
  -- jump through spec.rollout and compares all four at the takeoff tick.
  -- Demitri (char_id 1): neutral {0, 0, 507904, -24576}, forward
  -- {262144, -1280, 516096, -24576}. 8 of 8 matched. See
  -- docs/character-move-data.md for the whole 16-character table.
  X_VELOCITY             = 0x040, -- signed long, negated when facing left
  Y_VELOCITY             = 0x044, -- signed long, positive is UP
  X_ACCELERATION         = 0x048, -- signed long, negated when facing left
  Y_ACCELERATION         = 0x04C, -- signed long, negative is gravity

  -- !! P1/P2 SYMMETRY IS NOT CONFIRMED -- overclaimed once already, corrected
  -- here rather than left. "Confirmed general" originally meant only: two
  -- DIFFERENT characters' handlers (AN_SPCL_SpellOfTurningIn,
  -- AU_SPCL_JumpOnStingRay) both reference "0xFF8510". That is weaker than
  -- it sounds. Every one of 45 Dark-Force annotation comments across the
  -- whole ROM cites the literal address 0xFF8510 -- ZERO cite 0xFF8910
  -- (what P2's copy would be under a plain +PLAYER_STRIDE offset), and none
  -- carry the "A4 = FF8800 A6 = FF8400"-style base-register note that OTHER
  -- conditions in this same annotation set do get. This project already has
  -- one CONFIRMED case of P1/P2 not sitting a simple stride apart
  -- (PlayerAbsolute.P1_BLOCK_STUN_TIMER / .P2_BLOCK_STUN_TIMER_ALT) -- so
  -- absence of any P2-side evidence here is a real gap, not a formality.
  -- 0xFF8510 as P1_BASE + 0x110 is what's recorded below because it reads
  -- correctly for P1; whether MemoryMap.addr(2, ...) on this offset reads
  -- P2's actual Dark-Force state, or something else entirely (a global
  -- flag, a P1-only quirk), is UNCONFIRMED -- do not trust it for P2 without
  -- checking live. Distinct from INFINITE_DARK_FORCE (0x176) below, which is
  -- a WRITE target for a cheat, not a read of current state.
  IN_DARK_FORCE          = 0x110, -- byte, ~= 0 means currently in Dark Force. P1 only, confirmed; P2 UNCONFIRMED.

  -- Attack-strength / incoming-move injection pair used by guardCancel.lua
  -- to force a fake attack onto a player's struct (counter-hit / guard
  -- cancel training). Comment in guardCancel.lua calls these "strength" and
  -- "move" respectively.
  --
  -- WHO WRITES 0x102 IN THE GAME, and the values it takes. [ROM] The special
  -- path resolves button strength AFTER the motion recogniser matches, in
  -- CHAR_SPCL_StrengthAllocation-P_Check (0x02904A) / -K_Check (0x029062) --
  -- one routine, called from all 17 Special_Attempt_Handlers blocks (128 call
  -- sites). It ORs INPUT_PRESSED (+0x126) with INPUT_RELEASED (+0x128), masks
  -- to the punch bits (0x07; kicks 0x70 >> 3) and indexes a table at 0x02909E:
  --
  --     LP 0x00   MP 0x02   HP 0x04   any two/three buttons 0x06 (ES)
  --
  -- An ES with METER_STOCKS == 0 is downgraded to the WEAKEST button pressed.
  -- The sibling byte +0x107 takes the ES pair-code (0xFF single button, 0xFE
  -- ES denied for lack of meter, else the pair) -- deliberately NOT named here:
  -- Ghidra calls it "flag for a K-check special or super move" and the bytes
  -- contradict that, so it wants a second source before it earns a name.
  -- SUPERS DO NOT USE THIS PATH -- they set ACTION_STATE and INCOMING_MOVE_VALUE
  -- directly (e.g. DE_EX_MidnightBliss 0x0300C4). Full decode and the byte
  -- tables in docs/per-character-tables.md; live check in
  -- scripts/probes/engine/verify_strength_allocation.lua.
  INCOMING_MOVE_STRENGTH = 0x102,
  IS_ATTACKING           = 0x105, -- byte ~= 0. NOTE: also read as a bare literal
                                   -- (0xFF8505 / 0xFF8905) under the field
                                   -- name "attack_flag" elsewhere in
                                   -- dummyState.lua -- same address, two names.
  INCOMING_MOVE_VALUE    = 0x106, -- "see tweets per character" per original comment

  IS_DASHING             = 0x115, -- byte ~= 0
  -- NOT a window -- a LATCH, set to 0xFF by `st.b` at 0x028ED0 the instant a
  -- CHAIN CANCEL is taken, and cleared with the rest of the mass reset at
  -- 0x026EEA on return to neutral. Its consequence is the interesting part:
  -- canPlayerDoSpecialMove (0x0290D4) and Reversal-Super_Check (0x02925C) both
  -- return false while it is set, which IS the published rule that chaining
  -- locks you out of special cancels.
  --
  -- RENDA_FLAG (+0x11A) is the SIBLING of this byte, not a synonym: a renda
  -- re-cancel sets that one and never this one, which is why renda keeps your
  -- special cancel. docs/chain-and-renda-decoded.md  [ROM]
  CHAIN_FLAG             = 0x119, -- byte ~= 0, a chain cancel was taken
  -- THE STANCE BYTE. `~= 0` is right and `== 1` is WRONG: it holds 1 for the
  -- crouch stance (0x027104, and the proximity block at 0x02778C) and 2 for a
  -- crouching NORMAL (0x027502, alpha counter 0x02754A). 141 instructions
  -- touch it; all 15 readers are a bare `tst.b`, and a sweep for the forms
  -- that would distinguish values -- cmpi.b/btst immediate, and btst Dn --
  -- finds ZERO sites in the image, so nothing in the game tells 1 from 2.
  -- The four `addq.b #1` sites do not make it a counter: each increments a
  -- known zero set by a `clr.b` earlier in the same straight line (clearest
  -- at 0x028F20 -> 0x028F30).
  --
  -- PREFER IT TO LANDED_STATE for stance. It is the CAUSE and +0x007 is the
  -- effect: the neutral ground machine's entry arm reads THIS byte to pick
  -- which idle arm to run (0x022626 tst.b -> LANDED_STATE := 2 standing / 4
  -- crouching, anim 0 / 1). LANDED_STATE 2 then means "standing" in that
  -- machine and "airborne" in the airborne one -- see this file's own
  -- LANDED_STATE note and docs/qbee-float-decoded.md.
  --
  -- GLOBAL, by construction rather than by sampling: the gate that sets it,
  -- `Crouching` (0x0270DC, 32 bytes), contains no CHAR_ID reference at all,
  -- and Anakaris -- vectored out of the shared AIRBORNE machine at 0x022A0E --
  -- still branches into the same Enter_Crouch (0x0270FC) from his own machine
  -- (0x026A28, 0x026BE4, 0x026BFC, 0x026C46).
  --
  -- IN BLOCKSTUN IT IS ASSIGNED, NOT INPUT-DERIVED. 0x024AB2..0x024ACE (and
  -- 0x023988..0x02399E) set it from the OPPONENT's struct, reached by
  -- `movea.w 0x32(a6),a4` -- so it still describes this player's guard
  -- stance, but it is not evidence about what they are holding.
  --
  -- Ghidra's own comments on this byte disagree with each other -- "Return to
  -- Neutral Flag" at 0x027104/0x027118 versus "Crouching State flag" at
  -- 0x027796. The instructions settle it in favour of the crouch reading.
  -- Predicate: scripts/state/stance.lua. Probe:
  -- scripts/probes/physics/verify_crouch_state.lua.  [ROM 2026-08-07]
  IS_CROUCHING           = 0x121, -- byte ~= 0 (values 0, 1, 2)

  PROJECTILE_ACTIVE      = 0x149, -- word, used by autoguard's incoming-projectile check
  GUARD_CANCEL_MOVE_VALUE_ALT = 0x14E, -- only referenced in commented-out code, unconfirmed

  -- NOT a countdown -- confirmed live (investigate_blockstun_full_trace.lua)
  -- it ASCENDS (0,0,1,1,2,2,...). It's an INDEX into a per-frame pushback-
  -- velocity table, not a timer: 0x027DFC reads this field, uses it to index
  -- a lookup table selected by MOVE_STRENGTH_RECEIVED (0x059) via a
  -- double-indirect table at 0x285DE, and adds that frame's signed velocity
  -- byte to X_POS (0x010) each tick. It stops ascending the instant the
  -- table byte read is negative (a sentinel marking the end of that
  -- strength's pushback curve) -- see 0x027E04's BMI. So its length is
  -- data-driven per incoming-move-strength, not a fixed timer duration.
  PUSHBACK_TIMER         = 0x164, -- word, pushback-curve frame index (ASCENDING, not a countdown)
  -- Loaded per (character, attack animation) from 0x0BE89A by
  -- LoadCancelableAttackAnimation (0x027EA2), decremented on the shared ladder
  -- at 0x0224D4. Despite Ghidra naming that table `chain_cancel_timers`, this
  -- byte has exactly ONE reader in the image -- 0x02915A, inside
  -- canPlayerDoSpecialMove -- and the chain routine at 0x028E6E never touches
  -- it. It is the SPECIAL-cancel window. Do not use it to reason about chains.
  -- [ROM] verified by an exhaustive a6-displacement scan of 0x000000-0x080000.
  CANCEL_TIMER           = 0x167, -- byte ~= 0, SPECIAL-cancel window
  -- Same shape, from 0x0BEC5A at 0x027EB2; read at 0x0292EA (EX cancels). [ROM]
  EX_CANCEL_TIMER        = 0x168, -- byte ~= 0, EX-cancel window
  -- The CHAIN input-buffer window, and the only timer the chain path reads.
  -- While it is nonzero, Chain_Timer_Check (0x027E76) and the chain path
  -- itself (0x028E80) OR this tick's INPUT_PRESSED into BUTTON_LATCH (+0x12E).
  -- Two immediate writers, both per tick on the ladder at 0x022500:
  --   0x018262  = 14   on the ATTACKER when an attack registers (hit or block)
  --   0x023974  = 0xFF on a human player entering the block state (0x023960)
  -- The 0xFF site sits with BLOCK_STUN_TIMER/TECH_HIT_TIMER on the DEFENDER,
  -- so whose buffer it is there is [OPEN]. [ROM]
  CHAIN_TIMER            = 0x169, -- byte, chain input-buffer window (ticks)
  MOVE_STRENGTH_RECEIVED = 0x059, -- byte. NOTE (timers.lua draw_move_strength_display): the P1-labeled read
                                   -- (move_strength_p1) actually uses P2_BASE and vice versa -- variable names
                                   -- and addresses are swapped but the display line cross-references them back
                                   -- correctly. Preserved exactly as found; not treated as one of the two
                                   -- flagged KNOWN_ISSUES since the net displayed behavior isn't obviously wrong.
  INVULN_TIMER           = 0x147, -- byte
  THROW_INVULN_TIMER     = 0x143, -- byte
  CURSE_TIMER            = 0x156, -- word
  MASH_TIMER             = 0x15C, -- word
  -- *** NOT A TIMER, AND NOT A FLAG -- a SUB-STATE INDEX. *** [ROM]
  --
  -- The Status 2 == 0x02 handler (0x0247F2), which is the block-recovery
  -- state, uses this byte directly as a jump-table index:
  --
  --   0x0247F2  move.b 0x140(a6), d0
  --   0x0247F6  move.w 0x247fe(pc, d0.w), d1
  --   0x0247FA  jmp    0x247fe(pc, d1.w)     ; 28-entry table at 0x0247FE
  --
  -- Both names this byte has carried are therefore wrong, and BOTH are live:
  -- WAKEUP_TIMER here, and PlayerAbsolute.P1_GUARDING/P2_GUARDING below, which
  -- dummyState.lua reads as a boolean "is guarding" (it gets away with that
  -- only because the index happens to be non-zero while blocking). The Ghidra
  -- RAM label `p1_guarding` is not independent evidence -- many FF8xxx labels
  -- in that export came from this project's own Lua.
  --
  -- Everything previously puzzling about it follows from being an index:
  --   holds 2 blocking, 4/10 when hit   -- sub-states, measured Phase 27
  --   never decrements                  -- indices do not count down
  --   absent from the 0x02246E ladder   -- same reason
  --   wakeup batch writes 0x30          -- index 0x30 IS a real entry,
  --     (0x0249BA)                         case_24 at 0x025D4C. The batch
  --                                        SELECTS the wakeup handler; it is
  --                                        not a 48-tick duration. That round
  --                                        "48" was chased for three phases.
  --
  -- Renamed rather than kept: a confident wrong name is how +0x1C spent a year
  -- mislabelled as a recovery constant. See docs/move-record-notes.md Phase 29.
  RECOVERY_SUBSTATE      = 0x140, -- byte, index into the table at 0x0247FE
  WAKEUP_TIMER           = 0x140, -- DEPRECATED alias; remove once callers move

  -- The renda ("mash a light attack repeatedly") pair. RENDA_WINDOW gates the
  -- accumulation entirely: while it is 0 -- which is the case for any first,
  -- isolated hit -- the accumulate site (0x0182B4) never executes and
  -- MoveRecord.RENDA_STEP is never read. Measured: 0 fires across every
  -- isolated hit of all six Demitri normals. See docs/move-record-notes.md.
  -- (That measurement is immune to the run-ahead double-firing described at
  -- ExecHooks: zero fires stays zero under any multiplier.)
  -- A WORD, not a byte. Corrected 2026-08-03 from the ROM: the decrement
  -- ladder does `tst.w`/`subq.w` at 0x0224A0, the reader at 0x01829E is
  -- `tst.w`, and every immediate writer is a `move.w` (#$7FFF at 0x023532,
  -- 0x023570, 0x02377A and six more; #$200 at 0x04365E, 0x047EDA).
  --
  -- This said `byte`, which is not a harmless mislabel: a byte read returns the
  -- HIGH half, so anything under 0x100 -- i.e. almost the entire countdown --
  -- reads as 0. Any consumer using readbyte here was silently wrong.
  --
  -- The values are also much larger than "window" suggests (512 to 32767), so
  -- treat the name as the ROM's framing rather than a duration. [OPEN]
  RENDA_WINDOW           = 0x15E, -- WORD ~= 0 opens the accumulation branch
  RENDA_COUNTER          = 0x161, -- byte, running total RENDA_STEP is added into
  -- The accumulator's LIFETIME, decoded 2026-08-03. Reloaded to 0xF0 (240) at
  -- 0x0182BC every time RENDA_COUNTER is added to, and when it reaches 0 the
  -- ladder clears RENDA_COUNTER at 0x0224C0. Distinct from RENDA_WINDOW, which
  -- gates whether accumulation happens at all -- hence "decay", not "timer".
  RENDA_DECAY_TIMER      = 0x162, -- byte
  -- On the same ladder at 0x02248C, where Ghidra names it "Block-Stun Timer".
  -- Written as 14 at 0x023960, in the same straight-line block that enters the
  -- block sub-state (MOVE_SUBSTATE = 2); cleared on the get-hit path.
  --
  -- TWO THINGS NOT TO RESTATE WITHOUT MEASURING. The wiki says this runs 11
  -- ticks regardless of strength; the ROM writes 14, and 11 is exactly the
  -- length of pushback curve 0 -- a coincidence suspicious enough to re-measure
  -- rather than repeat. And nothing in the sub-state machine READS it to leave
  -- block: its only readers are this ladder and twenty guard-cancel/special
  -- gates, so "the countdown to actionable" is not supported. It is the window
  -- guard cancels stay open for, which merely coincides with block-stun. [OPEN]
  BLOCK_STUN_TIMER       = 0x158, -- byte
  -- Live distance to the opponent. Annotated "Distance from Opponent" and read
  -- by the proximity-normal dispatch (see MemoryMap.ProximityDispatch) as
  -- `cmp.w 0x130(a6),Dn` against a per-character threshold. Unsigned.
  DISTANCE_TO_OPPONENT   = 0x130, -- word
  -- Selects Zabel's two-slot standing-normal variant. NOT distance: written by
  -- TechHit_3Inputs (0x02758C) as `move.b 0x123(a6),d0 / andi.w #3,d0`, so it
  -- is input-derived. What it actually means is OPEN -- it is a
  -- proximity-shaped mechanism driven by something that is not proximity.
  NORMAL_VARIANT_SELECT  = 0x103, -- byte, Zabel only so far
  -- Source of NORMAL_VARIANT_SELECT: TechHit_3Inputs (0x02758C) does
  -- `move.b 0x123(a6),d0 / andi.w #3,d0 / move.b d0,0x103(a6)`. So whatever
  -- selects Zabel's standing-normal variant ultimately comes from here.
  -- Unannotated and unidentified. [OPEN]
  -- Input, as the GAME sees it. Big-endian words whose HIGH byte is buttons and
  -- LOW byte is directions -- which is why the ROM's two masks everywhere are
  -- 0x7700 (buttons) and 0x000F (directions).
  --
  --   +0x122  HELD this tick, facing-normalised
  --   +0x124  held last tick (the edge detector's `prev`)
  --   +0x126  PRESSED this tick   = 0x122 AND NOT 0x124   (0x0221B4)
  --   +0x128  RELEASED this tick  = 0x124 AND NOT 0x122   (0x0221C2)
  --
  -- BIT LAYOUT, decoded 2026-08-03 from the port reads at 0x008EE4/0x008EFE and
  -- Cps2FightingInputList (fbneo-rr d_cps2.cpp):
  --
  --   bit 0 BACK   bit 1 FORWARD   bit 2 Down   bit 3 Up
  --   bit 8 LP     bit 9 MP        bit 10 HP
  --   bit 12 LK    bit 13 MK       bit 14 HK
  --   bits 4-7, 11, 15 unused -- the meaningful payload is `raw & 0x770F`
  --
  -- BIT 15 IS START, and "unused" above means "unused by the MASKS the
  -- recognisers apply", not "always zero". BufferInput (0x014E52) rolls
  -- 0xFF8060 bit 0 into bit 15 of INPUT_RAW before OR-ing the direction/button
  -- word in (`lsr.b #1,d0 / roxr.w #1,d1`), and the latch copies that word
  -- into +0x122 unmasked. INPUT_41236+Start_Check is the recogniser that reads
  -- it. [ROM] docs/input-system-decoded.md
  --
  -- THE REMAP AT 0x0221C8 IS THE DIRECTION BITS, NOT THE ATTACK BITS. This
  -- comment said "the low two attack bits are swapped", which was wrong on both
  -- counts: `andi.w #3` at 0x022198 masks the low two bits of the WORD, i.e.
  -- the direction byte, and Ghidra's own name for the routine is
  -- Input_ApplyFacingToDirection. The attack bits (0x7700) are never touched.
  --
  -- The remap makes the field MORE readable, not less: the table is 00 02 01 03
  -- (a bit0<->bit1 swap) applied on one facing only, so post-remap bit 1 is
  -- FORWARD and bit 0 is BACK on BOTH sides, always. Corroborated independently
  -- by Jump_StartUp (0x027A50) selecting its kinematics entry from `0x123 & 3`
  -- with btst #1 -> the forward entry.
  --
  -- So label these forward/back, NEVER left/right: they are already
  -- facing-normalised, and left/right would be wrong on one side.
  INPUT_HELD             = 0x122, -- word, this tick's stick+buttons
  INPUT_PRESSED          = 0x126, -- word, rising edge
  INPUT_RELEASED         = 0x128, -- word, falling edge
  -- THERE ARE TWO OF THESE, and the four fields above are only HALF the story.
  -- Input_LatchHistory (0x022114) writes FOUR words from one raw read:
  --
  --   lane A  +0x122 held  +0x124 prev  ->  +0x126 pressed  +0x128 released
  --   lane B  +0x12A held  +0x12C prev  ->  +0x1AC pressed  +0x1AE released
  --
  -- Both load from INPUT_RAW (+0x394), so they carry IDENTICAL BITS. They
  -- diverge in one place only: Input_ApplyFacingToDirection (0x02218E)
  -- normalises lane A's direction nibble by FACING (+0x00B), and lane B's by
  -- INPUT_SIDE (+0x120) whenever the player is grounded and not dashing
  -- (0x0221CC picks between them).
  --
  -- WHICH LANE A RECOGNISER READS DECIDES WHICH WAY IS "FORWARD" FOR IT.
  -- Seven of the eight motion engines read lane B. Only Check6644Input
  -- (0x02A4C8), the 66/44 dashes, reads lane A. So during a crossup -- or any
  -- tick the animation faces one way while the player is positioned the other
  -- -- a dash and a dragon punch disagree about forward, from the same button
  -- bits. Check360720Input additionally reads INPUT_RAW un-normalised.
  -- [ROM] docs/input-system-decoded.md
  INPUT_HELD_B           = 0x12A, -- word, lane B held (specials/supers)
  INPUT_PREV_B           = 0x12C, -- word, lane B previous tick
  INPUT_PRESSED_B        = 0x1AC, -- word, lane B rising edge
  INPUT_RELEASED_B       = 0x1AE, -- word, lane B falling edge
  -- NEGATIVE EDGE lives here: CheckArcInput's button test is
  -- `move.w 0x1AC(a6),d0 / or.w 0x1AE(a6),d0` (0x029FEC), so a button RELEASE
  -- fires the move. Four of the eight engines OR the released word in
  -- (arc, charge, 360/720, 41236+Start) and four do not (2-special, command-EX,
  -- mash, dash). It is a property of the ENGINE, not of the game. [ROM]
  --
  -- INPUT_RAW: what BufferInput (0x014E52) writes once per LOGIC TICK, from a
  -- pad latch Get_CPS2_Inputs (0x001528) refills once per DRAWN frame. On a
  -- frame computing two ticks the second re-latches identical bytes, so every
  -- edge word above is zero on that tick while the motion windows still
  -- decrement. [ROM] structure; the consequence at raised game_speed is [OPEN]
  -- and unprobeable with harnesses that pin game_speed 0.
  INPUT_RAW              = 0x394, -- word, pre-normalisation; bit 15 = START
  INPUT_RAW_PREV         = 0x396, -- word, last tick's INPUT_RAW
  -- WHICH SIDE OF THE OPPONENT THIS PLAYER IS ON -- not the animation's
  -- facing, and not a camera field despite Ghidra calling its writer
  -- `Camera_Position?`. Input_UpdateSideBit (0x022160) recomputes it every
  -- tick from `myX(+0x10) - oppX(+0x10)`:
  --
  --   |dx| <= 22   ->  RETURN WITHOUT WRITING   (45px hysteresis dead zone)
  --   myX >= oppX  ->  0
  --   myX <  oppX  ->  1
  --
  -- This is what normalises input lane B (see INPUT_HELD_B), i.e. every
  -- special and super, whenever the player is grounded and not dashing.
  -- FACING (+0x00B) does not flip mid-attack or mid-jump; this does, as soon
  -- as you leave the dead zone. THAT IS THE ANSWER to the peon2 facing
  -- discrepancy recorded in MemoryMap.Unconfirmed: both fields are real.
  -- [ROM] docs/input-system-decoded.md
  INPUT_SIDE             = 0x120, -- byte, positional side bit with hysteresis
  -- MOTION TRACKER SLOTS. There is no input buffer in this game; there is one
  -- 8-byte state machine PER MOVE, and the attempt-block entry passes its
  -- address in a4 (`lea 0x310(a6),a4 / jsr INPUT_623+P_Check / bne handler`).
  -- Which slot belongs to which move is per character --
  -- tools/attempt_tables_from_rom.py prints the mapping; do not hardcode one.
  --
  --   +0  state (0 idle, 2/4/6 as elements are consumed)
  --   +1  pattern index -- byte offset of the element being waited for
  --   +2  charge engine: second countdown; mash engine: press counters
  --   +4  THE WINDOW -- ticks left before this motion is discarded
  --   +6  charge engine: ticks the charge direction has been held (word)
  --
  -- The window is armed from an RNG table (0x02A55A): 14..19 ticks, redrawn
  -- PER ELEMENT, 50% of the time 14. Dashes are the exception -- a fixed 12,
  -- and their trackers are the two below, outside the 0x300 range and SHARED
  -- (66 and 88 both use 0x1F0; 44 and 22 both use 0x1F8, harmless only
  -- because 88 and 22 have no caller in the image). [ROM]
  MOTION_TRACKERS        = 0x300, -- first slot; stride 8, through 0x358
  MOTION_TRACKER_STRIDE  = 0x008,
  DASH_TRACKER_FWD_UP    = 0x1F0, -- 66 and (dead) 88
  DASH_TRACKER_BACK_DOWN = 0x1F8, -- 44 and (dead) 22
  -- The CHAIN buffer. INPUT_PRESSED is ORed into this while CHAIN_TIMER
  -- (+0x169) runs (0x027E80), and the chain path reads it at 0x028E76 whether
  -- or not the timer is still up -- so a button pressed early still chains.
  -- Cleared at 0x028EFE the moment a chain is taken. Renda never reads it:
  -- Renda_Check goes straight to INPUT_PRESSED. [ROM]
  BUTTON_LATCH           = 0x12E, -- word, buttons buffered for the chain check
  TECHHIT_INPUT_STATE    = 0x123, -- byte, low 2 bits feed NORMAL_VARIANT_SELECT
  -- Punch-vs-kick discriminator on the FUSED proximity dispatch sites (Zabel's
  -- and Lilith's dash attacks): zero selects base 0, nonzero base 6, so one
  -- comparison serves both button groups. The non-fused sites use two separate
  -- code sites instead and never read this.
  NORMAL_GROUP_IS_KICK   = 0x101, -- byte. NOTE: System.CURRENT_STAGE is also
                                  -- 0x101 but is SYSTEM_BASE-relative -- a
                                  -- different field entirely. Qualify the base.
  -- Set to 0xFF by `st.b` at 0x028FF0, the tail of Renda_Check (0x028FB0),
  -- when a normal is re-cancelled into ITSELF -- same strength, same
  -- punch/kick group. Cleared with CHAIN_FLAG in the mass reset at 0x026EF6.
  --
  -- IT IS NOT CHAIN_FLAG'S SYNONYM AND NOT RENDA_WINDOW'S. Three readers, and
  -- they are what the flag is FOR:
  --   0x0188EE  a renda-cancelled hit takes a different hitstop record (+0x60)
  --   0x048602  Q-Bee's dispatch skips the near/far test and forces anim 0x54
  --   0x0506F8 / 0x0507D0  the same shape in Jedah's block
  -- Notably canPlayerDoSpecialMove does NOT read it (it reads CHAIN_FLAG), so
  -- renda keeps your special cancel where a chain loses it.
  --
  -- Per-character writers exist too (0x04C30C/0x04C342/0x04CEC0/0x04CEFC), so
  -- some characters set it outside Renda_Check. [ROM]
  RENDA_FLAG             = 0x11A, -- byte ~= 0, a renda re-cancel was taken
  -- The chain lockout. Tested first thing in the chain path (0x028E6E) and
  -- nowhere else; a nonzero value refuses the chain outright. Renda does not
  -- read it. Exactly four references in the image: two clears (0x022A92,
  -- 0x022C28), one mass-reset write (0x026F62), and two character-block sites
  -- that set it to 1 -- 0x036468 and 0x04B09C -- each of which also clears
  -- BUTTON_LATCH in the same breath. That is the shape of the published
  -- "chains are disabled out of airdash" rule, but WHICH characters those two
  -- sites belong to is [OPEN] (the surrounding labels are bare case_N). [ROM]
  CHAINS_DISABLED        = 0x1B2, -- byte ~= 0, chain cancels refused
  PUSHBLOCK_COUNTER      = 0x170, -- byte
  IS_TECH_HIT            = 0x171, -- byte ~= 0
  REVERSAL               = 0x174, -- byte
  DASH_ATTACK            = 0x175, -- byte ~= 0
  INFINITE_DARK_FORCE    = 0x176, -- word, write 0x60 to keep dark force meter maxed
  TAUNTS_REMAINING       = 0x179, -- byte, zeroed on match start for start-button behavior
  OTG_RESTRICTION        = 0x18A, -- byte ~= 0
  DARK_FORCE_ON_CRAB     = 0x190, -- byte ~= 0. "on the crab" = Aulbath dark-force mount, name kept from source
  -- The pursuit/OTG trio, all [ROM] out of Pursuit (0x027ACC) and its writers.
  -- Undocumented in the wiki and in fbneo-rr/annotations; see
  -- docs/animation-pipeline-decoded.md for the full nine-condition gate.
  --
  -- PURSUIT_EXEMPT is ANAKARIS-ONLY: the single site that sets it (0x02922E)
  -- is gated on CHAR_ID == 6, and its only reader (0x024E7E) uses it to SKIP
  -- the pursuit-counter increment. So an Anakaris knockdown in that state does
  -- not spend one of the four pursuits.
  PURSUIT_EXEMPT         = 0x194, -- byte, Anakaris only; set 0x02922E, tested 0x024E7E
  -- Set to 1 by the +0x140 == 10 (wakeup) handler at 0x024E72 when this
  -- player's own K.O. flag is up. Its ONLY reader is 0x00A668/0x00A676, a
  -- round-phase handler that turns it into player notification 0x0A. Cleared
  -- by the bulk per-player reset at 0x026EA0.
  WAS_KOD                = 0x1A9, -- byte, "this player was K.O.'d"; set 0x024E72
  GROUND_SPECIAL_FLAG    = 0x19D, -- write-only, vsav-character-quirks.lua writes 0x08 here
  -- Pursuits already spent this knockdown sequence. Incremented by the
  -- +0x140 == 10 handler (0x024E84) unless PURSUIT_EXEMPT is set; Pursuit
  -- refuses once it exceeds 4. Cleared at 0x027D7C.
  PURSUIT_COUNT          = 0x1A7, -- byte, capped at 4
  TECH_HIT_TIMER         = 0x1AB, -- byte
  PUSH_BLOCK_PUSHBACK_TIMER = 0x1B0, -- word

  CHAR_ACTIVE            = 0x001, -- byte == 1 once a character is locked in (gameState.lua match_begun check)
  CHAR_ID                = 0x382, -- byte, selected character index (get_character() in both dummyState.lua and utilities.lua)

  WHITE_LIFE             = 0x050, -- word, "chip-recoverable" health (healthAndMeter.lua)
  RED_LIFE               = 0x052, -- word, permanent health
  METER                  = 0x10A, -- word, CURRENT STOCK'S FILL ONLY (0x000-0x090) -- see METER_STOCKS below for
                                   -- the full continuous value. NOTE: healthAndMeter.lua reads this via P2_BASE
                                   -- two lines below a P1_BASE read named "p1_is_hurt" -- double check which side
                                   -- this is really on before assuming it's symmetric; not re-derived here to
                                   -- avoid guessing.
  METER_STOCKS           = 0x109, -- byte, number of full meter stocks banked (0-10). Confirmed via cross-check
                                   -- against peon2's fbneo-training-mode (games/vsav/vsav.lua): its
                                   -- p1meterstocks/p1meterbar (0xFF8509/0xFF850A) are exactly this offset and
                                   -- METER above, one byte apart, from the same P1_BASE. Full continuous meter
                                   -- (what a "meter lock/instant refill" feature needs) is
                                   -- METER_STOCKS * METER_BAR_MAX + METER, METER_BAR_MAX == 0x90 (peon2's
                                   -- constant, matches the observed single-stock ceiling here). Was previously
                                   -- unnamed -- nothing in phobos read the stock count before this addition, so
                                   -- MEMORY_MAP's existing METER alone under-reports total meter above 1 stock.
  -- The TWIN of IS_CROUCHING (+0x121), not an independent field: 0x027502 and
  -- 0x027506 write the SAME register to both in adjacent instructions, the
  -- register being 0 or 2 from the `Crouching` gate (0x0274FA). 0x028F2C /
  -- 0x028F30 are the same pair as `addq`. So "== 2 means a crouching normal"
  -- is the 2 that +0x121 also carries on that path -- read +0x121 for STANCE
  -- and this one for "the normal that is coming out is a low". [ROM 2026-08-07]
  CROUCH_ATTACK_INDICATOR = 0x100, -- byte == 2 means a crouching normal attack (autoguard.lua)

  -- Packed move-id data written to inject a fake incoming special/attack --
  -- dummyState.lua's per-character "ground special" setup (e.g. "Bulleta
  -- Missile", "Demitri Chaos Flare"). Always written together as a trio;
  -- INJECTED_MOVE_DATA_2 is always 0xFF0A in every call site observed.
  INJECTED_MOVE_DATA_1   = 0x0A6, -- word, varies per character/move
  INJECTED_MOVE_DATA_2   = 0x0A8, -- word, always 0xFF0A
  INJECTED_MOVE_DATA_3   = 0x0AA, -- word, varies per character/move
  PROJECTILE_INITIATING  = 0x0AC, -- byte ~= 0, adjacent to the injected-move-data trio (autoguard.lua)

  PROXY_BLOCK_TRIGGER    = 0x154, -- byte ~= 0: supers that force a proxy-block check (autoguard.lua)
}

-- ---------------------------------------------------------------------
-- MoveRecord -- one entry in a character's move-data table
-- ---------------------------------------------------------------------
--
-- NOT P1_BASE/P2_BASE-relative. These are offsets INSIDE one 32-byte slot of
-- the table at Player.MOVE_DATA_TABLE, i.e.
--
--     slot_addr = read_long(player + MemoryMap.Player.MOVE_DATA_TABLE)
--                 + slot_id * MemoryMap.MoveRecord.SIZE
--
-- where slot_id is the current animation frame's own SLOT_ID byte. One slot
-- per attacking moment, so a multi-hit move spans several, and a move's
-- damage can differ by 1 between them -- which sub-frame connected depends on
-- SPACING, so any live reading must state the distance it was taken at.
--
-- A frame carries exactly ONE slot number and a slot holds exactly ONE box
-- (BOX_GEOMETRY is 8 bytes). So two attack boxes active on the SAME frame
-- cannot be expressed here; if VSAV has such moves their second box comes
-- from somewhere else. `[OPEN]` -- not tested, do not assume either way.
--
-- A move's slots are NOT contiguous and need not be near each other.
-- Bishamon's 2MP is two hits four frames apart: frame 2 uses slot 0x15, down
-- among the normals, and frame 6 uses slot 0x3B, up where his specials live.
-- So "which region of the table is this slot in" identifies the move class of
-- a FIRST hit only -- a later hit of a multi-hit normal can sit arbitrarily
-- high. Morrigan's 5HP shows the same pattern at the very last valid slot.
--
-- Names here follow the repo rule: say what is CONFIRMED, and use a neutral
-- FIELD_<offset> name for anything whose meaning is not established. A
-- confident name on an unconfirmed field is how +0x1C spent a year being
-- called a recovery constant. Full working notes: docs/move-record-notes.md.
MemoryMap.MoveRecord = {
  SIZE = 0x20, -- 32 bytes per slot

  -- Geometry. Matches cps2-hitboxes.lua's long-standing layout.
  BOX_GEOMETRY     = 0x00, -- 0x00..0x07, the attack box itself

  -- Damage, confirmed against the published per-character tables for 11
  -- single-hit normals over two characters. Published "damage" is the TOTAL,
  -- so RED = damage - WHITE. Comparing RED to the published total directly is
  -- what made this look like a near-miss for a long time.
  RED_DAMAGE       = 0x08, -- byte, permanent (unrecoverable) damage
  WHITE_DAMAGE     = 0x09, -- byte, temporary (recoverable) damage

  SLOT_ID_ECHO     = 0x0A, -- byte; the animation frame's SLOT_ID also lives here

  -- On NORMAL moves these three are byte-identical copies of the same 0/1/2
  -- strength tier (LP==LK, MP==MK, HP==HK, and identical across characters).
  -- They are genuinely separable -- counterexamples exist inside verified
  -- table bounds -- but only at higher slot numbers, where specials live.
  -- Treating agreement on a normals-only sample as proof of identity is the
  -- mistake that had to be retracted once already.
  STRENGTH_TIER_A  = 0x0C, -- byte
  STRENGTH_TIER_B  = 0x0D, -- byte
  STRENGTH_TIER_C  = 0x19, -- byte

  FIELD_11         = 0x11, -- byte, scales with tier on normals; unidentified
  FIELD_12         = 0x12, -- byte, ditto
  FIELD_14         = 0x14, -- byte; 9 on Demitri's LMH specials, 0 on their ES
  FIELD_16         = 0x16, -- byte, BOOLEAN: only 0/1 across all 1315 in-bounds
                           -- slots. Zero on normals AND on supers, nonzero on
                           -- specials and ES -- so it does NOT mean "special".
  FIELD_17         = 0x17, -- byte, 48 distinct values -- a magnitude, not a flag
  FIELD_1A         = 0x1A, -- byte, 8 distinct values
  -- A BITFIELD (observed 0x08/0x10/0x20/0x30/0x60/0x80/0xFF, and
  -- 0x30 == 0x10|0x20). NOT an ES marker, and the two ways of asking disagree,
  -- which is the part to carry:
  --   * `+0x1E == 0x10` exactly: 21 records in the whole ROM, 16 of them
  --     Demitri's, and TWELVE of the sixteen characters have none (Bulleta,
  --     Gallon, Victor, Zabel, Morrigan, Anakaris, Felicia, Bishamon,
  --     Sasquatch, Hyper Zabel, Lei-Lei, Jedah) -- all of whom have ES moves.
  --   * bit 0x10 SET, which is the test the "bitfield" reading implies: only
  --     NINE of the sixteen have none. Morrigan (10 records), Felicia (23) and
  --     Lei-Lei (6) set the bit inside a compound value and are on the
  --     twelve-name list above only because they never hold 0x10 alone.
  -- Re-derived 2026-08-06 from `tools/box_tables_from_rom.py --inventory`,
  -- which prints the `f1e` column per slot inside each verified table bound.
  -- Either way it is a necessary condition at best. [ROM]
  FIELD_1E         = 0x1E, -- byte, bitfield; see above
  FIELD_1F         = 0x1F, -- byte, 7 distinct values

  -- DISPROVED as a general recovery constant. Its ONLY reader is 0x0182B4,
  -- the renda accumulator, which is gated on the defender's Player.RENDA_WINDOW
  -- already being nonzero -- so it does nothing on an isolated hit. It IS a
  -- real per-move value (Demon Cradle reads 70, off the normals' 20/30/40
  -- ladder). Both halves hold; neither implies the other.
  RENDA_STEP       = 0x1C, -- byte, added to Player.RENDA_COUNTER while mashing
}

-- System-level toggles that aren't part of the per-player struct at all
-- (not P1_BASE/P2_BASE-relative).
MemoryMap.System = {
  AUTOGUARD_TOGGLE_1 = 0xFF8BB2,
  AUTOGUARD_TOGGLE_2 = 0xFF8BE2,
  CAMERA_BASE = 0xFF8280, -- + 0x20 == camera x, + 0x24 == camera y (timers.lua getHeadBoxTopXY)
  -- Screen edges, both annotated. Recorded because they are a live TRAP when
  -- scanning for the proximity dispatch: shared engine code compares these
  -- against a player's distance-to-opponent with A6 = SYSTEM_BASE, producing
  -- `cmp.w 0x246(a6),d1`-shaped matches that look exactly like a per-character
  -- threshold check and sit above a jump table whose offsets read as a
  -- plausible 3-word threshold table. That published a wrong roster table once.
  -- Auto-guard (proximity block) master disable, annotated at 0x020FB6 and
  -- checked by Proximity_Block_Inactive (0x027694), ?_NeutralStateRoutine
  -- (0x02766A) and 0x029CA2. Zero means auto-guard is ACTIVE.
  AUTO_GUARD_DISABLE = 0xFF87B2,
  CAMERA_BOTTOM_EDGE = 0xFF8242,
  CAMERA_RIGHT_EDGE  = 0xFF8246,
  PROJECTILE_COUNT_LIMITER = 0xFFF9BE,
}

-- ---------------------------------------------------------------------
-- Confirmed absolute addresses that are NOT a clean P1_BASE/P2_BASE + offset
-- (either genuinely a different region, or the source only ever wrote them
-- as bare literals and the relationship wasn't re-derived here to avoid
-- guessing). Kept side-specific rather than folded into MemoryMap.Player.
-- ---------------------------------------------------------------------

MemoryMap.PlayerAbsolute = {
  -- SETTLED, AND THE NAME IS WRONG. This is Player.RECOVERY_SUBSTATE (0x140),
  -- a jump-table index into the 28-entry table at 0x0247FE -- not a boolean.
  -- dummyState.lua reads these as "is guarding" and survives only because the
  -- index is non-zero while blocking; it will misreport for any other
  -- non-zero sub-state. Kept until those callers move. See the note on
  -- RECOVERY_SUBSTATE and docs/move-record-notes.md Phase 29.
  P1_GUARDING           = 0xFF8540, -- == P1_BASE + 0x140  [MISNAMED]
  P2_GUARDING           = 0xFF8940, -- == P2_BASE + 0x140  [MISNAMED]

  P1_BLOCK_STUN_TIMER   = 0xFF8558, -- == P1_BASE + 0x158
  -- P2's block stun timer is a KNOWN INCONSISTENCY -- see MemoryMap.KNOWN_ISSUES.
  P2_BLOCK_STUN_TIMER   = 0xFF9558, -- dummyState.lua's literal value (NOT P2_BASE + 0x158)
  P2_BLOCK_STUN_TIMER_ALT = 0xFF8958, -- guardCancel.lua's value: P1_BLOCK_STUN_TIMER + PLAYER_STRIDE (== P2_BASE + 0x158)
}

-- dummyState.lua's "knocked_down" fields are not a distinct flag -- they
-- re-read BLOCKING_OR_HIT_FLAG (P1_BASE/P2_BASE + 0x005) under a different
-- name. Source comment: "our knocked down is actually guard stun". No new
-- addresses here; use MemoryMap.addr(1/2, MemoryMap.Player.BLOCKING_OR_HIT_FLAG)
-- at those call sites.

-- ---------------------------------------------------------------------
-- Addresses whose meaning is genuinely unconfirmed -- kept here (rather
-- than left as an unnamed literal in whatever file happened to use them)
-- so there's still exactly one place to look, and one place to fill in
-- the answer once someone knows it.
-- ---------------------------------------------------------------------

MemoryMap.Unconfirmed = {
  -- guardCancel.lua writes 0x0C here immediately after triggering a guard
  -- cancel; offset from P1_BASE (0x3B5) doesn't match any other known
  -- field. Purpose not re-derived here to avoid guessing.
  GUARD_CANCEL_MYSTERY_FLAG = 0xFF87B5,

  -- vsav-character-quirks.lua's get_anak_projectile() writes 0x06 here (writebyte)
  -- right before writing INJECTED_MOVE_DATA_1/2/3 for several
  -- character-specific projectile setups. Numerically this equals
  -- P1_BASE + Player.CHAR_ID (0x382), but writing a character-select value
  -- makes no contextual sense for "trigger a projectile" -- almost
  -- certainly a coincidental overlap with an unrelated projectile/object
  -- trigger flag, not actually CHAR_ID. Kept unconfirmed rather than
  -- aliased to CHAR_ID to avoid asserting the wrong meaning.
  PROJECTILE_TRIGGER_FLAG = 0xFF8782,

  -- RECONCILED 2026-08-07 -- and the guess recorded below was the right one.
  -- Kept here rather than moved because callers reference the name, but this
  -- is no longer unconfirmed: see Player.INPUT_SIDE (0x120) for the decode.
  -- Both addresses are real facing-ish fields and BOTH ARE CORRECT. peon2
  -- reads the POSITIONAL side bit; Player.FACING (0x00B) is the ANIMATION's
  -- facing. The game uses each for a different set of input recognisers.
  -- [ROM] 0x022160, docs/input-system-decoded.md
  PEON2_DIRECTION_DISCREPANCY = 0x120,

  -- peon2's playerOneInHitstun()/playerTwoInHitstun() read
  -- 0xFF8544/0xFF8545 (P1_BASE + 0x144/0x145) -- distinct from
  -- Player.BLOCKING_OR_HIT_FLAG (0x005), which is what this codebase's
  -- dummyState.lua encodes as p1_is_blocking_or_hit/p2_is_blocking_or_hit
  -- (byte == 2, per that field's own comment -- true for BOTH hitstun and
  -- blockstun, does not distinguish them). If peon2's pair is a real,
  -- hitstun-specific flag, it would let a combo/hit tracker exclude
  -- blocked hits that phobos's existing flag can't tell apart from real
  -- ones. Not adopted outright -- unconfirmed against this codebase's own
  -- RE sources -- but recorded here since scripts/trackers/combo-tracker.lua
  -- (new) has to pick something today and currently uses
  -- BLOCKING_OR_HIT_FLAG, inheriting its block/hit ambiguity.
  PEON2_HITSTUN_FLAG_LOW  = 0x144,
  PEON2_HITSTUN_FLAG_HIGH = 0x145,

  -- Corroboration that two of the three are real fields whatever the peon2
  -- names imply about their meaning: 0x145 is read live by
  -- cps2-hitboxes.lua:127 (`rb(obj.base + 0x145) > 0 and
  -- rb(obj.base + 0x1A4) == 0`), and 0x120 is the `addr_table_ptr` in the
  -- archived cps2-hitboxes variants. So the offsets are sound even though the
  -- hitstun/direction interpretations above remain unconfirmed.

  -- Read by cps2-hitboxes.lua's object `active` predicate as bare literals
  -- (rd(0xFF8004) == 0x40000, rw(0xFF8008) == 0x2, rw(0xFF800A) > 0), i.e. as
  -- object-activity state during gameplay.
  --
  -- RETRACTED 2026-07-31: THE COMPETING "STAGE NAME" READING WAS NEVER REAL.
  -- This note used to record a conflict -- the annotations named these
  -- wiki_tower_of_arrogance / wiki_deserted_cheateu / wiki_abaraya -- and
  -- hypothesised a phase-dependent address like char id 0x0B (Zabel vs Random
  -- Select). There was no second reading to reconcile. Those three labels were
  -- FABRICATED by a bug in fbneo-rr/dev-env/annotations_sync.py: the Mizuumi
  -- RAM section interleaves address maps with VALUE LEGENDS written in the
  -- identical "0xNNNN | text" form, and parse_wiki_ram ingested a
  -- "* Stage Value / Value | Result" legend as addresses, emitting each stage
  -- id as base+value. 112 of the 441 address-like lines in that section are
  -- legend rows; 25 fabricated entries were live in vsavj.json. Fixed by the
  -- LEGEND_START_RE guard in that file.
  --
  -- Consequence for anyone reading this: the object-activity reading is the
  -- ONLY sourced one, and the phase question that was blocking these three
  -- from being named does not exist. Naming them still needs evidence for what
  -- they ARE -- the call sites establish the offsets are real, not their
  -- meaning -- but the false conflict is no longer the blocker.
  --
  -- The general lesson, which is the expensive one: an annotation whose only
  -- provenance is a generated pipeline is not a second source. It looked like
  -- independent corroboration from the wiki and it was our own parser.
  -- Originally surfaced by tools/annotations_xref.py.
  STAGE_OR_OBJECT_STATE_1 = 0xFF8004,
  STAGE_OR_OBJECT_STATE_2 = 0xFF8008,
  STAGE_OR_OBJECT_STATE_3 = 0xFF800A,
}

-- ---------------------------------------------------------------------
-- Shared / system-level state (SYSTEM_BASE = 0xFF8000). dummyState.lua
-- reads these identically for both p1_* and p2_* fields (see KNOWN_ISSUES) --
-- named here once, without a P1/P2 split, since the underlying address is
-- the same regardless of which player's field reads it.
-- ---------------------------------------------------------------------

MemoryMap.Match = {
  TIME_OVER_WIN         = 0x08A,
  TIME_OVER_LOSE         = 0x10D,
  DISARMAMENT            = 0x10E,
  DISARMAMENT_INTRO      = 0x15D,
  CURRENT_STAGE          = 0x101, -- stage-data.lua
  RETURN_TO_CSS_TRIGGER  = 0x005, -- write-only, 0x0C forces a return to character select (Lua Hotkey 4)

  -- frameskip-service.lua. LOGICAL_FRAME_COUNTER/ANIMATION_FRAME_COUNTER are
  -- read off SYSTEM_BASE directly; FRAMESKIP_FLAG/LAST_FRAME_SKIPPED are read
  -- off the live m68000.a5 register value instead (a per-call runtime base,
  -- not SYSTEM_BASE) -- same offsets, different base, per frameskip-service.lua's
  -- own registerexec callback.
  LOGICAL_FRAME_COUNTER     = 0x081,
  ANIMATION_FRAME_COUNTER   = 0x0B4, -- == 0xFF80B4
  FRAMESKIP_FLAG            = 0x118,
  LAST_FRAME_SKIPPED        = 0x134,

  -- Round timer digit; write-only freeze, 0x63 holds the displayed clock.
  -- Not previously named here, but not new knowledge either -- the exact
  -- same address+value pair (0xFF8109, 0x63) already appears twice in this
  -- repo's own history (scripts/archive/jeds_vsav_tool.lua,
  -- scripts/legacy/vsavscriptv2.lua) independent of peon2's copy
  -- (fbneo-training-mode.lua's local infiniteTime()), which is what led to
  -- naming it here for the new scripts/trainers/roundTimer.lua. config.lua
  -- already carries an `infinite_time = true` default with no reader
  -- anywhere in the live pipeline -- almost certainly this feature,
  -- started and never finished.
  ROUND_TIMER            = 0x109,
}

-- ---------------------------------------------------------------------
-- The operator TEST MENU's stored configuration (SYSTEM_BASE-relative).
--
-- WHEN THESE ARE VALID: always. Unlike most of this file, these are not
-- phase-dependent -- they are the cabinet's persistent operator settings,
-- restored from EEPROM at boot (0x00E9E2..0x00EA5A copies the whole block
-- out to a shadow at 0xFF2F13.., which the menu diffs against to colour a
-- changed line) and read wherever the game happens to need them. What IS
-- phase-dependent is when a change takes EFFECT; see DERIVED below.
--
-- Named originally in the Mizuumi RAM map and imported into the Ghidra
-- annotations as wiki_* data labels (`tools/re_search.py --addr FF80A0`).
-- The RANGES below are not from the wiki -- each was read out of the test
-- menu's own edit handler, which is the only thing that decides what a
-- human sitting at the cabinet can select. That matters: Y_FLIP toggles
-- BIT 7, so its two legal bytes are 0x00 and 0x80, and writing 1 there
-- would be a config the menu itself can never produce.
--
--   offset  addr      what                 legal bytes   clamp instruction
--   0x096   0xFF8096  monitor Y-axis flip  0x00 / 0x80   EORI.B #$80 @0x00FC78
--   0x097   0xFF8097  coin mode            [OPEN]        @0x00F684, region-dependent
--   0x098   0xFF8098  continues enabled    0 / 1         EORI.B #$01 @0x00FC1C
--   0x099   0xFF8099  demo sound           0 / 1         EORI.B #$01 @0x00FCE4
--   0x09A   0xFF809A  sound stereo/mono    0 / 1         EORI.B #$01 @0x00FD32
--   0x0A0   0xFF80A0  difficulty           0..7          ANDI.B #$07 @0x01016C
--   0x0A1   0xFF80A1  damage level         0..3          ANDI.B #$03 @0x010310
--   0x0A2   0xFF80A2  timer (clock) speed  0..3          ANDI.B #$03 @0x0103D4
--   0x0A3   0xFF80A3  game speed           0..6          wrap @0x01048A..0x0104A4
--   0x0A4   0xFF80A4  bats per game        0..3          ANDI.B #$03 @0x0105E4
--   0x0A5   0xFF80A5  event mode           0 / 1         EORI.B #$01 @0x010668
--   0x0BB   0xFF80BB  auto-guard select    0 / 1         EORI.B #$01 @0x0106FA
--
-- All twelve clamps are [ROM], read from .ghidra-cache/program-image-true.bin
-- (the decrypted opcode view) at the addresses above. Ghidra corroborates the
-- block independently: 0x01014E is `case_0`, 0x010178 `DifficultySelection`,
-- 0x0104AE `GameSpeedSelectionMenuDisplay`.
--
-- COIN_MODE IS THE ONE WITH NO RANGE, and it is not laziness. Its handler at
-- 0x00F684 clamps against two registers whose values depend on the GAME REGION
-- word at 0xFF8090 (`CMPI.W #$0004,0x90(a5)` / `#$000C`), and EVENT_MODE
-- overwrites it outright at 0x010678. So "what a human could select" is not a
-- constant here, and nothing should write it until that is measured.
MemoryMap.TestMenu = {
  Y_FLIP            = 0x096,
  COIN_MODE         = 0x097,
  CONTINUES         = 0x098,
  DEMO_SOUND        = 0x099,
  STEREO_MONO       = 0x09A,
  DIFFICULTY        = 0x0A0,
  DAMAGE_LEVEL      = 0x0A1,
  TIMER_SPEED       = 0x0A2,
  GAME_SPEED        = 0x0A3,
  BATS_PER_GAME     = 0x0A4,
  EVENT_MODE        = 0x0A5,
  AUTO_GUARD_SELECT = 0x0BB,
}

-- Where a test-menu setting is COPIED TO before the game acts on it.
--
-- This is the difference the trainer's TODO was really asking about, and it is
-- not the same answer for all of them. Three shapes exist:
--
--  1. TRANSLATED THROUGH A ROM TABLE, at 0x009050 -- which the annotations
--     already name `SPEED_SETTING_TO_GAME_SPEED`, with the per-instruction
--     comments "load the game speed setting from the test menu into D0" /
--     "move speed_table[game_speed] into A5+0x116":
--
--       009050  MOVEQ  #0,D0
--       009052  MOVE.B (A5+$00A3),D0        ; GAME_SPEED, 0..6
--       009056  LEA    ($00A7F0,PC),A0      ; the table below
--       00905A  MOVE.B (A0,D0.W),(A5+$0116) ; FRAMESKIP = table[speed]
--
--     GAME_SPEED_TABLE is that table, read from the DATA view of the image
--     (0x00A7F0; the fetch is through A0, so it is not decrypted -- the code
--     view reads as noise there, which is how the view was confirmed).
--
--  2. COPIED VERBATIM AT MATCH INIT, at 0x008FBC..0x008FC8:
--       MOVE.B (A5+$00A0),(A5+$00BE)   difficulty
--       MOVE.B (A5+$00A4),(A5+$0108)   bats
--       MOVE.B (A5+$0098),(A5+$011F)   continues
--     A mid-match write to the SETTING therefore lands next match, not now.
--     DO NOT write the working copy to force it sooner: these are the values
--     the match itself decrements, and pinning one every frame is a stuck
--     match, not a faster setting. (0xFF8116 is the exception, and only
--     because it is a pure input to the frameskip pattern -- nothing counts
--     with it.)
--
--  3. READ AT THE POINT OF USE, so a write takes effect immediately. Confirmed
--     for DAMAGE_LEVEL, which indexes a four-way switch:
--       018E14  MOVEQ  #0,D0
--       018E16  MOVE.B (A5+$00A1),D0
--       018E1A  ADD.W  D0,D0
--       018E1C  MOVE.W ($018E24,PC,D0.W),D1
--       018E20  JMP    ($018E24,PC,D1.W)     ; Ghidra: switch, case_0..case_3
--     and, as a boolean test, for AUTO_GUARD_SELECT (TST.B 0xBB(a5) at
--     0x020AF8 / 0x020B10) and Y_FLIP (0x001372, 0x01EAE0).
--
-- [OPEN] TIMER_SPEED's apply path. 0x00A3EA looks like the same shape --
-- MOVE.B (A5+$00A4),D1 / LSL.W #2,D1 / MOVE.B (A5+$00A2),D1 / MOVE.B
-- (tbl,PC,D1.W),(A5+$010A) -- but the MOVE.B discards the shifted bats term
-- instead of OR-ing it, and the 16 bytes at 0x00A3FE are high-entropy in
-- every image view rather than plausible clock rates. Ghidra marks 0x00A3E2
-- `Investigate-Me`. Treat the region as undecoded; the RANGE above is still
-- [ROM] and independent of it.
MemoryMap.TestMenuDerived = {
  FRAMESKIP        = 0x116,  -- from GAME_SPEED via GAME_SPEED_TABLE @0x009050
  DIFFICULTY_LIVE  = 0x0BE,  -- from DIFFICULTY @0x008FBC (also 0x00A55E)
  BATS_LIVE        = 0x108,  -- from BATS_PER_GAME @0x008FC2 (also 0x00921C)
  CONTINUES_LIVE   = 0x11F,  -- from CONTINUES @0x008FC8 (also 0x009216/0x00A564)
}

-- speed_table @0x00A7F0, indexed by GAME_SPEED 0..6. [ROM]
--
-- Lua is 1-based, so index 0 lives at [1]. Read it through
-- TestMenu.frameskip_for_speed() rather than indexing it by hand.
--
-- Speeds 4..6 REPEAT 0..2 -- the menu offers seven settings over four
-- distinct frameskip patterns. That is the ROM's, not a transcription error:
-- 00 06 07 08 00 06 07 at 0x00A7F0 in program-image-data.bin.
MemoryMap.GAME_SPEED_TABLE = { 0x00, 0x06, 0x07, 0x08, 0x00, 0x06, 0x07 }

-- ---------------------------------------------------------------------
-- The DEBUG PATHS' own bytes. SYSTEM_BASE-relative like TestMenu above --
-- and unlike it, these are NOT operator settings: NOTHING IN THE SHIPPED
-- PROGRAM SETS ANY OF THEM, so every path behind them is unreachable
-- without writing RAM. → docs/secret-test-menu-decoded.md sections 5-6
--
-- FLAG has FIVE accesses in the whole 4MB image and the only write is
-- `Clear-Debug_Flag` (0x00175A), which writes ZERO:
--   00175A  moveq #0,d0 / move.b d0,$85(a5) / rts
-- Its four readers are `tst.b 0x85(a5)` at 0x008170 (the secret-test
-- palette override), 0x00E4BC (3. SOUND & VOICE TEST's third screen),
-- 0x010832 (8. MEMORY CHECK) and 0x018342 (the no-mix-up dip).
-- [ROM, scan-based] -- the scan covers (d16,A5) with A5 = SYSTEM_BASE in
-- every single-word-EA and immediate form (ori/andi/eori/subi/addi/cmpi/
-- btst/bchg/bclr/bset, clr/st/sf/not/tst) plus abs.l references to
-- 0x00FF8085. A WRITE THROUGH A DIFFERENT BASE REGISTER WOULD BE MISSED.
--
-- IT IS NOT 0xFF8084, and the Mizuumi map's `WORD - Debug Flag` is what
-- makes that easy to get wrong: that word spans two bytes which are used
-- INDEPENDENTLY. The high byte 0xFF8084 is MainGameLoop's vblank /
-- "frame-skip possible" flag (ST.B at 0x008E0C, CLR.B at 0x001348, TST.B
-- at 0x008EB2 -- docs/game-loop.md sections 2 and 7); the low byte, here,
-- is the debug flag. Reading the word as one thing conflates them.
--
-- THE TWO DIPS ARE BIT POSITIONS, NOT BOOLEANS -- each has exactly one
-- reader in the image, and each reader is a `btst` of a single bit, gated
-- behind FLAG:
--   bit 5 of DIP_NO_MIXUP       @0x018348  skips the guard-height "guard
--                                          is beaten" test. A GAMEPLAY
--                                          switch, not a cosmetic one.
--   bit 1 of DIP_SECRET_PALETTE @0x008176  the secret-test palette
--                                          override (PALETTE_BASE 0x9260,
--                                          PALETTE_RAM_PTR 0x90C000).
-- Neither appears in the wiki, the annotations, or this file before now,
-- and they are NOT the wiki's `0x1C0 | LONGWORD, 3-bytes Dips`, which is
-- a different address. [OPEN] every other bit of both bytes: nothing else
-- reads either one.
-- SERVICE_BUTTON_FLAG is NOT a debug byte and is kept here for one reason:
-- it is how a probe proves a TEST/SERVICE press reached the game at all.
-- The ROM sets it from the SERVICE input, so a run that pressed a key name
-- the driver does not have leaves it at zero -- which is the difference
-- between "the menu was not entered" and "nothing was pressed". Named in
-- the Mizuumi RAM map as `Service Button Flag`; the annotations carry it as
-- `wiki_service_button_flag`. [ANNOTATION] -- not decoded here.
MemoryMap.Debug = {
  FLAG                = 0x085,
  DIP_NO_MIXUP        = 0x7421,   -- bit 5, and only bit 5
  DIP_SECRET_PALETTE  = 0x7422,   -- bit 1, and only bit 1
  SERVICE_BUTTON_FLAG = 0x065,
}

-- CPU code addresses for memory.registerexec() hooks -- NOT data offsets,
-- do not add SYSTEM_BASE/P1_BASE/P2_BASE to these.
--
-- Found by tools/addr_lint.py --include-code, which reports hex literals
-- sitting in the first-argument position of a memory/cpu call. Every one of
-- these was previously a bare literal at its single call site; the addresses
-- are unchanged, only named.
MemoryMap.ExecHooks = {
  -- frameskip-service.lua's per-tick stream. The FIRST INSTRUCTION AFTER the
  -- game-mode dispatch, which is where all of a tick's logic actually happens:
  --
  --   0x008E10  addq.b #1, 0x81(a5)   ; LOGICAL_FRAME_COUNTER++
  --   0x008E14  bsr.b  0x008E32       ; FrameSkip_Confirmation
  --   0x008E16  jsr    0x014E52.l     ; BufferInput      <- the OLD hook
  --   0x008E1C  jsr    0x091564.l
  --   0x008E22  bsr.w  0x008F3C       ; game-mode dispatch: ALL logic is here
  --   0x008E26  jsr    0x0014B2.l     ; <-- HOOK HERE
  --
  -- MainGameLoop is a nine-instruction loop ending in `bra.b 0x008E0C`, so
  -- every instruction in it -- 0x8E16 and 0x8E26 alike -- executes exactly
  -- once per logical tick by construction. The rate could never have chosen
  -- between them. WHERE IN THE TICK is what matters.
  --
  -- 0x8E16 runs BEFORE the dispatch, so a sample taken there reports the
  -- PREVIOUS tick's state. Measured (scripts/probes/engine/investigate_hook_point.lua,
  -- 200 ticks at speed 0):
  --
  --   PRE(0x8E16) vs POST(0x8E26) same tick      171 of 199 agree
  --   PRE(0x8E16) vs POST(0x8E26) previous tick  199 of 199 agree
  --   0x8E26 / 0x8E2C / 0x8E30                   200 of 200 agree
  --
  -- Control: the watched byte took 12 distinct values, so "they all agree" is
  -- a result and not an artefact of nothing moving. 0x8E26 is the earliest of
  -- the three interchangeable post-dispatch points.
  --
  -- WHAT YOU GIVE UP by moving here: d1 no longer holds the frameskip index
  -- (the dispatch clobbers it). That is not a loss -- the register read was
  -- already documented as unreliable ("seemingly 0 on skipped frames") and
  -- frameskip-service computes the index instead, as LOGICAL_FRAME_COUNTER &
  -- 0x1F, which is exactly what the ROM does at 0x008E5E (`andi.w #$001F`).
  --
  -- RUN-AHEAD, and why the history here reads strangely. This hook used to
  -- fire ~2x per tick, and two WRONG explanations were committed before the
  -- right one: first that 0x8E6A's four converging paths caused it (they do
  -- not -- alternatives within one call), then that `nVidRunahead 1` made
  -- every hook everywhere fire 2.000x (true at the time). It is now fixed IN
  -- THE EMULATOR: fbneo-rr 74377fd75 gates every Lua hook on !SpecIsResim(),
  -- so speculative steps never reach a script.
  --
  -- Re-measured 2026-07-31 against fbneo-rr 43a942246, with the control that
  -- distinguishes "gate works" from "run-ahead absent"
  -- (scripts/probes/engine/investigate_runahead_engaged.lua): resim_steps moved +458 over
  -- 240 frames (run-ahead IS engaged, nVidRunahead is now 2, not 1), the exec
  -- hook fired 240 times, and emu.is_resim() was observed TRUE zero times
  -- from inside the hook. scripts/probes/engine/investigate_exec_hook_rate.lua now reports
  -- 1.000 per tick at speeds 0, 3 and 6, both memory.registerexec and
  -- cpu.setbreak, against the ground truth of hooking 0x008E10 itself.
  --
  -- The transferable warning, inverted from what it used to say: hook counts
  -- ARE execution counts again. Any dedupe written to suppress a speculative
  -- firing is now dead weight, and one keyed on emu.framecount() actively
  -- DROPS ticks -- at turbo a single displayed frame legitimately advances
  -- the logic clock twice. Verify a rate before trusting it either way
  -- (scripts/probes/engine/verify_tick_stream_rate.lua).
  MAIN_LOOP_POST_DISPATCH   = 0x8E26, -- frameskip-service.lua

  -- dummyState.lua set_min_pb_inputs(): the routine that reads the
  -- accumulated pushblock input count into d0. The hook clamps d0 to 0 when
  -- the count is below the configured minimum, raising the inputs needed to
  -- push-block.
  PUSHBLOCK_INPUT_COUNT_CHECK = 0x2760E,

  -- dummyState.lua set_pursuit_hooks(). Ghidra's export names 0x27ACC
  -- "Pursuit" with the comment "Toy-Touch, SlapChop & Pursuit Restriction
  -- Timer, 0xFF858A", which matches this hook's use exactly: reaching it
  -- means the active side has spent its pursuit, reaching CLEAR restores it.
  PURSUIT_RESTRICTION_SET   = 0x27ACC,
  PURSUIT_RESTRICTION_CLEAR = 0x27B14,

  -- vsav-character-quirks.lua set_lilith_gloomy_puppet_show(): the hook
  -- overwrites d1 with the configured variant, selecting which Gloomy Puppet
  -- Show comes out. Registered with nil to unhook when disabled.
  LILITH_PUPPET_SHOW_SELECT = 0x4F4F2,
}

-- ---------------------------------------------------------------------
-- Proximity-normal dispatch  [ROM]
-- ---------------------------------------------------------------------
--
-- READ THIS BEFORE ARMING ANY OF IT. These addresses are DECODED, not
-- OBSERVED. They are deliberately not in ExecHooks above, which means "we
-- hooked it and watched it fire" -- nothing here has been watched. That
-- distinction is the whole reason breakpoint-catalog.lua is a separate file
-- from ExecHooks, and merging 15 unproven addresses into 5 proven ones would
-- throw away the only signal that says which is which.
--
-- Arm them with Breakpoints/cpu.setbreak and a run that FIRES them promotes
-- them; until then treat a silent hook as "we do not know", not as "the code
-- never runs".
--
-- THE MECHANISM (decoded at 0x048612, docs/character-move-data.md §3):
--
--     move.b 0x102(a6), d0            ; attack strength
--     move.w <table>(pc, d0.w), d1    ; THRESHOLD[strength]
--     cmp.w  Player.DISTANCE_TO_OPPONENT(a6), d1
--     bcc    +                        ; within  -> keep the CLOSE slot
--     addq.w #1, d0                   ; beyond  -> slot+1 = the FAR variant
--   + jmp    <one of the two loaders below>
--
-- The far variant is literally close_slot + 1. Which loader a site jumps to IS
-- the classification: 0x027E86 falls through into 0x027EB8, and taking the
-- earlier entry point is what adds the chain-cancel timers.
MemoryMap.AnimLoaders = {
  LOAD_CANCELABLE_ATTACK_ANIMATION = 0x027E86, -- standing normals
  LOAD_ATTACK_ANIMATION            = 0x027EB8, -- dash attacks; no cancel timers
}

-- What the CANCELABLE loader adds before falling through into the other one:
-- two timer tables, indexed char*30 + index. Both annotated, and they are NOT
-- the same thing -- 0xBEC5A is EX cancels specifically, so "the chain-cancel
-- tables" (plural) is wrong shorthand for the pair.  [ANNOTATION]
MemoryMap.CancelTimerTables = {
  CHAIN_CANCEL_TIMERS = 0x0BE89A,
  EX_CANCEL_TIMERS    = 0x0BEC5A,
}

-- The five per-character ANIMATION tables, indexed CHAR_ID*4. Distinct from
-- the BOX directory at 0x0BD97A (tools/box_tables_from_rom.py owns that one).
--
-- Load-bearing: attacks are NOT in the main table. Bishamon's main table holds
-- 50 animations of which exactly ONE carries an attack slot, so reading `main`
-- and concluding a character's attacks are unfindable is a real trap that cost
-- a detour. Read these from the DATA image -- they live below 0x100000.  [ROM]
MemoryMap.AnimTableDirectories = {
  MAIN       = 0x0BCE7A,
  ATTACKS    = 0x0BCEFA,
  HURT       = 0x0BCF7A,
  THROW      = 0x0BCFFA,
  PROJECTILE = 0x0BD07A,
}

-- The other CHAR_ID-indexed directories in the same family. All are THIRTY-TWO
-- entries, not 16: [0x00..0x0F] are the characters and [0x10..0x1F] mirror them
-- for the "transformed" id (CHAR_ID | 0x10), which the game writes wholesale --
-- e.g. 0x020BB6 does `move.b #0x12,0x382(a6)` for Gallon. Only index 0x18
-- actually differs from its base: that is Oboro Bishamon's alternate box block.
--
-- box_tables_from_rom.py deliberately walks 16; that is correct for what it
-- does, but the tables are wider and Oboro is reachable by passing 0x18.
MemoryMap.CharDirectories = {
  BOXES            = 0x0BD97A, -- five box tables per character
  BOX_SCHEMES      = 0x0BD9FA,
  PROJECTILE_BOXES = 0x0BDA7A, -- same five-slot shape, for projectile OBJECTS
  PROJECTILE_HURT  = 0x0BDAFA,
  THROW_POSITION   = 0x0BE27A, -- annotated "Throw"; see the note below
  ATTACK_SOUNDS    = 0x0BF41A, -- annotated "character_attack_sounds?"
}

-- WHERE EACH ATTACK TABLE ENDS -- readable, not just scannable.
--
-- box_tables_from_rom.py --bounds finds each attack table's end by scanning,
-- then corroborates with "an ascending offset table whose first u16 is 0x0040".
-- That offset table is the character's THROW_POSITION block, and its address is
-- simply CharDirectories.THROW_POSITION[char_id]. Verified: the scanned end
-- equals the directory entry for 15 of 16 characters. The exception is Hyper
-- Zabel, whose throw block lives inside Zabel's (0x09BB2A = Zabel + 0x40), so
-- he has no terminator of his own and is bounded by the next block instead.
--
-- Zabel's "0x0080 first entry" was never a quirk either: his header is 32
-- entries (his own 16 then Hyper Zabel's 16), so it is twice as long.

-- Fields on a PROJECTILE/helper object (0xFF9400 bank), not on a player.
-- SetProjectileBoxes (0x0546A4) is loadPlayerBoxes for objects: same five
-- slots, same swapped push/attack order, same 32-byte move records -- but keyed
-- on OWNER_CHAR_ID below instead of the player's CHAR_ID.
MemoryMap.Projectile = {
  OWNER_CHAR_ID = 0x09C, -- byte, written by Map_Player_Data_to_Projectile_Data
                         -- (0x0545DE); indexes CharDirectories.PROJECTILE_BOXES
  OWNER_STRUCT  = 0x030, -- word, the owning player's struct pointer
}

-- char code -> {standing = {punch_site, kick_site}, dash = {site}}.
-- Thresholds live in the ROM next to each site; read them with
-- `tools/box_tables_from_rom.py --inventory` rather than duplicating them here
-- (this file owns addresses, the ROM owns the values).
--
-- Anakaris, Hyper Zabel and Oboro Bishamon are absent because they genuinely
-- have no proximity normals -- their standing normals index the animation
-- directly by strength. Zabel has a dash site but no standing one.
--
-- Re-read from the ROM 2026-08-06, all 13 standing pairs plus Zabel's and
-- Lilith's dash sites: every site address and every L/M/H threshold below
-- still matches, and Anakaris and Hyper Zabel still have none. Command:
-- `python3 tools/box_tables_from_rom.py --inventory`, whose per-character
-- header prints `standing punches/kicks L/M/H = a/b/c (site .., table ..)`.
-- [ROM]
--
-- PUBLICATION NOTE, because this section was invisible for a long time: its
-- entries are TABLES, not hex literals, so every regex consumer of this file
-- skipped it silently and the near/far dispatch reached no published surface
-- at all. m68k_symbols.MemoryMap.groups now parses this shape and
-- vsav-knowledge's gen_memory_map.py emits it under a `groups` key.
MemoryMap.ProximityDispatch = {
  -- `sites` are the dispatch code; `tables` are the 3-word L/M/H threshold
  -- tables those sites index, inline in the ROM just after each site's jmp.
  -- Values are NOT duplicated here -- read them from the ROM at those
  -- addresses (scripts/playground_moves.lua does) or with
  -- tools/box_tables_from_rom.py --inventory. This file owns addresses.
  BU = { sites = {0x02D6F0, 0x02D834}, tables = {0x02D702, 0x02D846} },
  DE = { sites = {0x02FB2E, 0x02FBAC}, tables = {0x02FB40, 0x02FBBE} },
  GA = { sites = {0x0314A2, 0x031532}, tables = {0x0314B4, 0x031544} },
  VI = { sites = {0x0338E4, 0x0339CE}, tables = {0x033914, 0x0339FE} },
  MO = { sites = {0x038994, 0x038A12}, tables = {0x0389A6, 0x038A24} },
  FE = { sites = {0x03EA74, 0x03EAE0}, tables = {0x03EA86, 0x03EAF2} },
  BI = { sites = {0x0410CE, 0x041164}, tables = {0x0410E0, 0x041176} },
  AU = { sites = {0x043836, 0x0439B0}, tables = {0x043850, 0x0439C2} },
  SA = { sites = {0x0460BE, 0x046120}, tables = {0x0460D0, 0x046132} },
  QB = { sites = {0x048612, 0x0486D4}, tables = {0x048624, 0x0486E6} },
  LE = { sites = {0x04AE82, 0x04AEFE}, tables = {0x04AE94, 0x04AF10} },
  LI = { sites = {0x04D772, 0x04D7C6}, tables = {0x04D784, 0x04D7D8},
         dash_sites = {0x04D988}, dash_tables = {0x04D9C6} },
  JE = { sites = {0x05067A, 0x050716}, tables = {0x05068C, 0x050728} },
  -- Zabel's only proximity check is on his DASH attack, and it is fused:
  -- one comparison serves punches and kicks, with NORMAL_GROUP_IS_KICK
  -- picking the base. He has no distance-keyed standing normals.
  ZA = { dash_sites = {0x0358B2}, dash_tables = {0x0358C8} },
}


-- ---------------------------------------------------------------------
-- Character-select screen (gameState.lua)
-- ---------------------------------------------------------------------

MemoryMap.CharSelect = {
  P1_CHAR_ACTIVE         = 0xFF8401,
  P2_CHAR_ACTIVE         = 0xFF8801,
  P1_TIMER               = 0xFF8426,
  P2_TIMER               = 0xFF8826,
  P2_CHAR_PALETTE        = 0xFF8BAE, -- only ever referenced commented-out
  -- PER-PLAYER (vsav-knowledge RE wiki: these are offsets off each player's
  -- character-select block, +0x39 and +0x3C1). The P2 addresses were first
  -- recorded here as if global -- they came from annotations keyed by
  -- absolute address and happened to be the P2 instances.
  --
  -- Restriction timer: counts 0x1E -> 0 over the first 30 frames of CSS;
  -- selection inputs are ignored until zero (annotations:
  -- CHAR-SEL_InputValueAssesment 0x020A3E). PHASE-DEPENDENT: mid-match the
  -- same byte is an attack-hit flag -- only read it on CSS.
  P1_RESTRICTION_TIMER   = 0xFF8439,
  P2_RESTRICTION_TIMER   = 0xFF8839,
  -- Cursor value of the Random Select portrait. Same 0x0B that means Zabel
  -- as a mid-match char_id -- on CSS it is the randomizer slot (this is the
  -- canonical example of the phase-dependent-address rule). Never a valid
  -- navigation target for anything that names a specific fighter.
  RANDOM_SLOT            = 0x0B,
  -- Reads 0x00 while merely HOVERING the random slot (css_pick_both), so
  -- presumably set on confirm.
  P1_RANDOM_FLAG         = 0xFF87C1,
  P2_RANDOM_FLAG         = 0xFF8BC1,
}

-- ---------------------------------------------------------------------
-- Video hardware registers -- work-RAM shadow copies
--
-- VSAV programs the CPS-A/CPS-B video registers at 0x000B84 and writes a
-- parallel copy of every value into work RAM at SYSTEM_BASE+0x18.. -- so the
-- video state is readable with a plain memory.readword, no hooks and no
-- hardware access. Byte-accurate listing: docs/dasm/video-init.asm.
-- Full derivation, the CPS1/CPS2 shared-register argument, and the CPS-1 SDK
-- cross-reference it came from: docs/cps2-hardware-registers.md.
--
-- THREE THINGS TO KNOW BEFORE USING THESE.
--
-- 1. FRESHNESS: the per-frame writer is now DECODED, and it does keep these
--    in step -- docs/dasm/video-commit.asm, docs/video-layers-decoded.md.
--    0x001288 pushes shadow -> hardware once per frame and re-latches the
--    shadow from the game's own working copy in the same breath. What is
--    still `[OPEN]` is only whether a given value has been REFRESHED this
--    frame or is a leftover; the pairing itself is no longer an inference.
-- 2. THE SCROLL X/Y ROWS WERE INFERRED AND ARE NOW CONFIRMED -- with a
--    correction. They are not mirrors of the hardware register. They are the
--    game's LOGICAL camera values; the commit block converts each one
--    (0x40 / 0x100 / 0x300 / 0x700 offsets and sign flips) into the hardware
--    form and parks that in VideoStaged below, which is what actually
--    reaches CPS-A. So a screenshot lags these by one frame. [ROM]
-- 3. THE HARDWARE REGISTERS THEMSELVES ARE AT THE 0x804000 MIRROR, not the
--    canonical 0x800100. Searching the ROM for 0x8001xx finds 94 byte matches
--    and zero real ones. Do not repeat that search.
-- ---------------------------------------------------------------------

MemoryMap.Video = {
  -- Value-paired against the hardware write. [ROM]
  -- Layer/palette base registers hold address >> 8 (0x9000 -> 0x900000).
  SCROLL1_BASE    = 0xFF8018,  -- CPS-A 0x02, init 0x9000 -> 0x900000
  SCROLL2_BASE    = 0xFF801A,  -- CPS-A 0x04, init 0x9080 -> 0x908000
  SCROLL3_BASE    = 0xFF801C,  -- CPS-A 0x06, init 0x9040 -> 0x904000
  OTHER_BASE      = 0xFF801E,  -- CPS-A 0x08, init 0x90E0 -> 0x90E000
                               -- the rowscroll table lives here (0x800 bytes)
  PALETTE_BASE    = 0xFF8020,  -- CPS-A 0x0A, init 0x90C0 -> 0x90C000

  -- Order-inferred, NOT value-paired -- see note 2 above. [OPEN]
  SCROLL1_X       = 0xFF8022,  -- CPS-A 0x0C   weakest: hw reg never written at init
  SCROLL1_Y       = 0xFF8024,  -- CPS-A 0x0E   weakest: hw reg never written at init
  SCROLL2_X       = 0xFF8026,  -- CPS-A 0x10
  SCROLL2_Y       = 0xFF8028,  -- CPS-A 0x12
  SCROLL3_X       = 0xFF802A,  -- CPS-A 0x14
  SCROLL3_Y       = 0xFF802C,  -- CPS-A 0x16
  ROWSCROLL_OFFS  = 0xFF802E,  -- CPS-A 0x20

  -- Value-paired again. [ROM]
  VIDEOCONTROL    = 0xFF8030,  -- CPS-A 0x22, init 0x000F. bit 0 = rowscroll enable
  -- Layer order + enables. Decode per fbneo cps_draw.cpp Cps2Layers:
  --   bits 6-7 / 8-9 / 10-11 / 12-13 = layer id bottom -> top (0=obj, 1..3=scroll)
  --   enable bits: 0x02 scroll1, 0x04 scroll2, 0x08 scroll3
  -- Init value 0x1B02 is a BOOT state with only scroll1 enabled. It is NOT
  -- VSAV's in-match layer configuration -- do not quote it as one.
  LAYER_CONTROL   = 0xFF8032,  -- CPS-B 0x66, init 0x1B02, in-match 0x1B0E
  -- The SECOND copy of layer control, written beside the first at init
  -- (0x000C82). docs/cps2-hardware-registers.md listed "which consumer reads
  -- it" as [OPEN]; it is a commit-path variant. Both commit sites push CPS-B
  -- 0x66, one from LAYER_CONTROL and one from here, and the selector reads
  -- TestMenu.Y_FLIP (0xFF8096) -- but 0x001372 and 0x00161A branch on it with
  -- OPPOSITE polarity, so WHICH word is live is still [OPEN]. Anything
  -- OVERRIDING layer control must write both; scripts/state/video/layers.lua
  -- does. [ROM] docs/dasm/video-commit.asm
  LAYER_CONTROL_ALT = 0xFF8156,
  -- Same story one register over: the flip-path SCROLL2 Y (0x001384 computes
  -- 0x300 - this, where the other path uses SCROLL2_Y). [ROM]
  SCROLL2_Y_ALT   = 0xFF8154,
  PALETTE_CONTROL = 0xFF8034,  -- CPS-B 0x70, init 0x003F = all 6 palette pages
  OBJ_RAM_BASE    = 0xFF8036,  -- 0x400000, init 0x7080 -> 0x708000
  -- 0x400002. Written at init only; the per-frame commit skips it. [OPEN]
  FRG_0002        = 0xFF8038,
  -- 0x400004, the LAYER-vs-SPRITE PRIORITY word. Pushed every frame by
  -- 0x0012C8, and rewritten in lockstep with LAYER_CONTROL at ~190 stage-setup
  -- sites (0x1B0E/0x2461 is the common in-match pair). Nibble 3/2/1 = the
  -- 3-bit threshold for scroll3/scroll2/scroll1; a layer draws over every
  -- sprite whose own 3-bit priority is below its threshold. [ROM]
  --
  -- CONFLICTING CLAIMANT, both listed on purpose: the Mizuumi RAM map has
  -- 0xFF803A as "Standing Height mirror - used for air-throw elevation
  -- checks" (imported as `wiki_standing_height_mirror_used_for_air_throw_e`).
  -- That cannot be what 0x0012C8 pushes to a video register, so either the
  -- wiki name is wrong or the byte is reused across phases. Do not write it
  -- from gameplay code on the strength of either name.
  LAYER_SPRITE_PRIO = 0xFF803A,
  -- 0x400008 / 0x40000A: the GLOBAL SPRITE X/Y OFFSETS (init 0x40 / 0x10),
  -- pushed every frame by 0x0012D0 / 0x0012D8. Anything mapping objtap
  -- sprite-list coordinates to screen coordinates needs this pair, and these
  -- are the live values -- VideoHardware.SPRITE_OFFSET holds only the init
  -- constants. [ROM]
  --
  -- CORRECTION TO A PUBLISHED NAME. The Mizuumi map calls 0xFF803D "HUD
  -- Location" and 0xFF803F "HUD Origin". Those are the LOW BYTES of these two
  -- words. They do move the HUD -- because the HUD is drawn as sprites -- but
  -- they move EVERY sprite, fighters included. Treat the wiki names as a
  -- byte-granularity view of a whole-screen sprite shift.
  SPRITE_X_OFFSET = 0xFF803C,
  SPRITE_Y_OFFSET = 0xFF803E,
  RASTER_IRQ_CTRL = 0xFF80E4,  -- 0x4E, init 0x0200
  IRQ_SCANLINE_A  = 0xFF80E6,  -- 0x50, init 0x0106 (262)
  IRQ_SCANLINE_B  = 0xFF80E8,  -- 0x52, init 0x0106 (262)
  -- LONGWORD, not a word like everything else here.
  PALETTE_RAM_PTR = 0xFF80D0,  -- init 0x0090C000
}

-- ---------------------------------------------------------------------
-- The STAGED video words -- what the hardware will actually see next frame.
--
-- VSAV double-buffers its video registers. Once per frame (0x001288, inside
-- the routine that then calls Get_CPS2_Inputs) it does, for each layer base:
--
--     move.w  0x40(a5), 0x00804102     ; push LAST frame's staged value
--     move.w  0x18(a5), 0x40(a5)       ; latch THIS frame's working value
--
-- and separately, in the scroll-commit block (0x001626 / 0x0016BA), it pushes
-- these staged words to CPS-A and recomputes each one from MemoryMap.Video's
-- logical value with a fixed conversion:
--
--     0xFF804A SCROLL1 X  <- Video.SCROLL1_X - 0x40
--     0xFF804C SCROLL1 Y  <- 0x100 - Video.SCROLL1_Y
--     0xFF804E SCROLL2 X  <- Video.SCROLL2_X - 0x100
--     0xFF8050 SCROLL2 Y  <- 0x300 - Video.SCROLL2_Y
--     0xFF8052 SCROLL3 X  <- Video.SCROLL3_X - 0x40
--     0xFF8054 SCROLL3 Y  <- 0x700 - Video.SCROLL3_Y
--     0xFF8056 ROWSCROLL  <- 0x300 - Video.ROWSCROLL_OFFS
--
-- WHY YOU WANT THESE AND NOT ONLY MemoryMap.Video: a screenshot shows the
-- STAGED values, one frame behind the logical camera. Correlating a captured
-- frame against Video.SCROLL2_X is off by a frame and by the offset above.
-- [ROM] docs/dasm/video-commit.asm
-- ---------------------------------------------------------------------

-- ---------------------------------------------------------------------
-- HUD state. WHEN VALID: mid-match only unless a row says otherwise.
--
-- Two things this section is NOT.
--
-- It is not the health/meter VALUES -- those are Player.WHITE_LIFE,
-- Player.RED_LIFE, Player.METER_STOCKS and Player.METER and they stay there.
-- What is here is the state the HUD renders that you cannot read off those.
--
-- And it is not a set of per-element visibility switches, however much the
-- first two rows read like one. VSAV's HUD elements are OBJECTS in the shared
-- 0xFFE800 array (0x200 stride, driven from 0x088FE8), so the same slot means
-- different things in different phases: 0xFFF200 is annotated "Life Bar HUD is
-- set to enabled" at 0x0892E6 AND "FREE PLAY Indicator is set to enabled" at
-- 0x08C134. Also note the instruction at 0x0892E6 is `move.b #1, 0x1(a6)` --
-- the byte is the object's +0x01, not the base. `[OPEN]`, and nothing should
-- write these until someone measures which slot is which mid-match. To hide
-- background layers use scripts/state/video/layers.lua, which is [ROM].
-- ---------------------------------------------------------------------

MemoryMap.Hud = {
  -- Object bases, per the Ghidra comments named above. [ANNOTATION] [OPEN]
  LIFEBAR_OBJ            = 0xFFF200,
  SUPER_METER_OBJ        = 0xFFF000,
  -- Wiki RAM map. Vampire_Savior_Hacks.md:431 is the load-bearing citation:
  -- "the address for manipulating the H.U.D. Announcements during battle.
  -- READY, FIGHT, K.O., LOSE, PERFECT". [ANNOTATION]
  ANNOUNCEMENT           = 0xFF800D,
  -- Displayed round clock. Same address as Match.ROUND_TIMER, named again
  -- here only so a HUD reader does not have to know it lives under Match.
  ROUND_CLOCK            = 0xFF8109,
  -- Bats (round markers) working copy, seeded from TestMenu.BATS_PER_GAME by
  -- TestMenuConfig_SeedMatchWorkingCopies (MOVE.B (A5+$00A4),(A5+$0108) at
  -- 0x008FC0). Not a key in vsavj-hw.json; the annotation is on the code. [ROM]
  BATS_REMAINING         = 0xFF8108,
  -- P2-side instances, which is how the wiki RAM map recorded them. The P1
  -- mirrors are P2 minus PLAYER_STRIDE and are NOT independently confirmed --
  -- see HudPlayer below for the offsets, which is the form to prefer.
  P2_COMBO_COUNTER       = 0xFF8944,
  P2_NOTIFICATION        = 0xFF8BB5,
  P2_DEATHBLOW_TYPE      = 0xFF8BB6,
}

-- Per-player HUD offsets, for MemoryMap.addr(1/2, ...). Wiki RAM map, keyed
-- off each player's block; ~15 Ghidra sites corroborate the combo counter
-- (Combo_LookupTableEntry 0x00AFD4, MatchRating_FromComboCounter 0x00D6F2).
--
-- KNOWN CONFLICT, stated rather than resolved: MemoryMap.Unconfirmed also
-- carries 0x144/0x145 as PEON2_HITSTUN_FLAG_LOW/HIGH. The wiki + Ghidra
-- reading (received-combo-hits) is much better corroborated, but the peon2
-- names are what scripts/trackers/ inherited, so both are recorded.
MemoryMap.HudPlayer = {
  COMBO_HITS_RECEIVED     = 0x144,  -- byte
  COMBO_HITS_RECEIVED_AIR = 0x145,  -- byte
  -- Banner selector: 0x00 none, 0x02 First Attack, 0x04 Tech-Hit,
  -- 0x06 Guard Cancel, 0x08 Down, 0x0A Fight, 0x0C Reversal, 0x0E Winner!
  NOTIFICATION            = 0x3B5,
  -- 0x00 Normal .. 0x04 Time Over, 0x05 GC Finish, 0x06 Dark Force,
  -- 0x07 Cheap Finish
  DEATHBLOW_TYPE          = 0x3B6,
  BATS_LOST               = 0x3B0,
}

MemoryMap.VideoStaged = {
  SCROLL1_BASE   = 0xFF8040,  -- <- Video.SCROLL1_BASE
  SCROLL2_BASE   = 0xFF8042,  -- <- Video.SCROLL2_BASE
  SCROLL3_BASE   = 0xFF8044,  -- <- Video.SCROLL3_BASE
  OTHER_BASE     = 0xFF8046,  -- <- Video.OTHER_BASE
  PALETTE_BASE   = 0xFF8048,  -- <- Video.PALETTE_BASE
  SCROLL1_X      = 0xFF804A,
  SCROLL1_Y      = 0xFF804C,
  SCROLL2_X      = 0xFF804E,
  SCROLL2_Y      = 0xFF8050,
  SCROLL3_X      = 0xFF8052,
  SCROLL3_Y      = 0xFF8054,
  ROWSCROLL_OFFS = 0xFF8056,
}

-- Hardware-side addresses, for reference and for anyone reading the ROM.
-- These are I/O ports, not work RAM -- Lua memory reads will NOT see them.
MemoryMap.VideoHardware = {
  -- The mirror VSAV actually uses. port index = addr & 0x1FF;
  -- CpsReg index = port - 0x100 (CPS-A 0x00-0x3F, CPS-B 0x40-0x7F).
  MIRROR_BASE       = 0x804100,
  CANONICAL_BASE    = 0x800100,  -- never referenced by VSAV; see note 3
  -- CPS2-only register block, no CPS1 equivalent.
  FRG_BASE          = 0x400000,
  OBJ_RAM           = 0x708000,  -- 1024 sprites, double-buffered by bank flip
  -- Global sprite offsets, read from 0x400008 / 0x40000A. FBNeo applies these
  -- as nShiftX/nShiftY; anything mapping objtap sprite-list coords to screen
  -- coords needs the pair. [ROM]
  --
  -- NESTED ON PURPOSE, AND IT MUST STAY THAT WAY. These are VALUES, not
  -- addresses, and every consumer of this file emits a section's entries as
  -- addresses -- gen_memory_map.py renders each one under an "offset" key with
  -- no way to opt out, so a flat SPRITE_X_OFFSET = 0x40 publishes "there is
  -- something at address 0x40" to the knowledge base, and annotations_sync.py
  -- would emit a symbol there. Both parsers require `NAME = 0xHEX` and skip a
  -- table-valued entry, so nesting is what keeps the invariant "every value in
  -- a section is an address" true.
  SPRITE_OFFSET     = { X = 0x40, Y = 0x10 },
}

-- ---------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------

-- MemoryMap.addr(1, MemoryMap.Player.IS_DASHING) / MemoryMap.addr(2, ...)
-- Also accepts a raw base address directly (e.g. a player object's .base).
function MemoryMap.addr(player, offset)
  local base = player
  if player == 1 then
    base = MemoryMap.P1_BASE
  elseif player == 2 then
    base = MemoryMap.P2_BASE
  end
  return base + offset
end

-- ---------------------------------------------------------------------
-- Known issues found while consolidating this map. These are pre-existing
-- behaviors/bugs in the original scattered-literal code, reproduced here
-- rather than silently "fixed" -- flagging them for a deliberate decision
-- rather than an accidental behavior change during the address migration.
-- ---------------------------------------------------------------------

MemoryMap.KNOWN_ISSUES = [[
1. RESOLVED (removed, not fixed): dummyState.lua's parsed_dummy_state()
   built a "p2_reversal" entry as memory.readbyte(0xFF8400 + 0x174) --
   that's P1_BASE, not P2_BASE. This function and its only consumer,
   last_dummy_config (fed to the debug-graph overlay, which was already
   dead -- commented out), were both deleted outright once the debug
   graph feature was confirmed legacy, rather than fixing the address in
   code nothing calls anymore. last_dummy_dict (the separate, live
   snapshot history playerObject.lua/guardCancel.lua actually depend on)
   was kept.

2. RESOLVED: P2's block-stun timer used to be read as two different
   absolute addresses in two different files -- dummyState.lua used the
   bare literal 0xFF9558, guardCancel.lua derived 0xFF8558 (P1's
   address) + 0x400 (PLAYER_STRIDE) = 0xFF8958. Confirmed live
   (2026-07-21) that the stride-based address (0xFF8958,
   .P2_BLOCK_STUN_TIMER_ALT) is correct -- consistent with every other
   P1/P2 field, which all sit exactly PLAYER_STRIDE apart; 0xFF9558 was
   the odd one out. dummyState.lua's p2_block_stun_timer field (which
   had zero consumers at the time -- pure dead weight using the wrong
   address) now reads .P2_BLOCK_STUN_TIMER_ALT, and guardCancel.lua's
   wasJustGuarding logic consumes it via state-events.lua instead of its
   own bespoke local read. Both named constants (.P2_BLOCK_STUN_TIMER,
   the unconfirmed/likely-wrong 0xFF9558, and .P2_BLOCK_STUN_TIMER_ALT)
   are kept in MemoryMap for the historical record, but nothing reads
   the plain .P2_BLOCK_STUN_TIMER anymore.

3. The same address is read under two different field names in
   dummyState.lua's main get_dummy_state() table: IS_ATTACKING
   (0x105 offset, named "p1_is_attacking"/"p2_is_attacking") is the exact
   same read as "p1_attack_flag"/"p2_attack_flag" via the bare literals
   0xFF8505/0xFF8905. Not a bug, but worth collapsing to one name during
   migration so callers aren't guessing which one is canonical.

4. dummyState.lua's p1_disarmament/p2_disarmament (and time_over_win,
   time_over_lose, disarmament_intro) all read from 0xFF8000 + the same
   offset for BOTH p1_ and p2_ fields -- i.e. there is only one
   DISARMAMENT address, not a per-player pair, despite the p1_/p2_
   naming in the source. Modeled here as MemoryMap.Match (no P1/P2
   split) rather than duplicated -- if these ever do need to differ per
   player, that's a real gap to fill in, not a naming cleanup.

5. CROSS-CHECKED (2026-07) against peon2's fbneo-training-mode
   (games/vsav/vsav.lua), while porting a handful of its capabilities to
   this codebase (feature/peon-training-port branch). Where the two
   projects' raw addresses overlap, they agree:
     - p1health/p2health (0xFF8450/0xFF8850) == WHITE_LIFE (P1_BASE/
       P2_BASE + 0x050); p1redhealth/p2redhealth (+0x02) == RED_LIFE.
     - p1maxhealth/p2maxhealth (0x0120 == 288 decimal) == this codebase's
       own config.lua p1_max_life/p2_max_life defaults (288).
     - p1meterbar (0xFF850A) == METER (+0x10A).
   Two places they DON'T agree -- not reconciled, see MemoryMap.Unconfirmed
   .PEON2_DIRECTION_DISCREPANCY and .PEON2_HITSTUN_FLAG_LOW/HIGH:
     - peon2's facing-direction address is P1_BASE/P2_BASE + 0x120; this
       codebase's Player.FACING is + 0x00B.
     - peon2's hitstun-specific address is P1_BASE/P2_BASE + 0x144/0x145;
       this codebase only has BLOCKING_OR_HIT_FLAG (+0x005), which is
       known to be true for both hitstun AND blockstun (see that field's
       own comment) -- not the same granularity peon2 claims to have.
   One genuinely new field peon2's data surfaced that this codebase had
   never named: METER_STOCKS (P1_BASE/P2_BASE + 0x109, one byte before
   METER) -- without it, METER alone under-reports total meter above a
   single stock. Added above with METER's comment updated to say so.
]]

-- ---------------------------------------------------------------------
-- Recovery note: RESOLVED -- nothing was actually lost
-- ---------------------------------------------------------------------

MemoryMap.RECOVERY_NOTE = [[
RESOLVED 2026-07-26. An earlier version of this note recorded ten entries as
RECOVERED from vsav-knowledge's data/memory-map.json, on the premise that the
phobos session which created them was never committed and that its checkout
was gone. That premise was wrong, and the RECOVERED markers it introduced have
been removed.

The work was never lost. It was sitting unpushed in a different phobos
checkout, as nineteen commits ahead of fgc/main -- which is also why a
filesystem search from a fresh clone couldn't find it and why fgc/main's tip
still read 1a5e2c9. All ten entries exist there with their original provenance
comments, and so does the code the note listed as "genuinely lost":

  scripts/trainers/roundTimer.lua      commit 46af6a7 (the peon2 port)
  scripts/trainers/meterLock.lua       commit 0c0f5cd (this is what reads
                                       METER_STOCKS, via MemoryMap.addr)
  frameskip-service.lua migration      commit 25796c4 -- already done; the
                                       file reads MemoryMap.Match.* and
                                       MemoryMap.ExecHooks.* names, not bare
                                       literals, so the "live TODO" that note
                                       described was already complete.

This file now carries the original versions of those entries (they are richer
than the reconstructions -- e.g. METER_STOCKS keeps its full peon2 cross-check
derivation), merged with the genuinely new work that arrived alongside the
mistaken note: the Player animation-pipeline chain (ANIM_FRAME_PTR /
ANIM_TIMER / ANIM_NEW_FLAG), the +0x18 GFX_BANK correction, and the corroborating
evidence for two of the PEON2_* offsets.

The one durable lesson is the ordering hazard, which was real: vsav-knowledge's
data/memory-map.json had been regenerated from an uncommitted working tree, so
the JSON was AHEAD of this file rather than derived from it, and running that
repo's tools/gen_memory_map.py against the older committed state deleted ten
entries (23 insertions / 55 deletions, reverted). That generator assumes phobos
is authoritative. Keep it that way: commit changes here before regenerating the
knowledge base, and never treat the JSON as the source of truth.
]]

return MemoryMap
