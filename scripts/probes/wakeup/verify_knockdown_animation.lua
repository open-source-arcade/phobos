--[[
  The no-tech knockdown animation: which one, and how long?

  0x024BBE (knockdown machine, state 2, landing, +0x117 non-zero -- the
  NO-TECH branch) does:

      d0 = HIT_TYPE_ANIM[+0x54] ; d0 += 1 ; bra 0x27EC0

  and 0x27EC0 resolves that id through the HURT-animation pointer array at
  0x0BCF7A (char id * 4), then a word offset (id * 2) to the animation block,
  writing +0x1C (animation pointer) and +0x20 (timer).

  TWO THINGS THIS SETTLES, neither of which can be reasoned out safely:

  1. WHICH ROW. The branch needs +0x54 at the landing tick, and that was never
     recorded -- earlier probes watched +0x59 (strength) and +0x5A (knockdown
     type) instead. Picking a row without it would be a guess.

  2. WHETHER THE TERMINATOR FRAME COUNTS. Each 0x18-byte frame record is
     {duration, flags, ...} and flag 0x40 marks the last. Animate_Frame
     decrements the timer and THEN reads the flags, which implies that frame
     is displayed for its duration -- but that is reasoning about the ROM, not
     a measurement, and it is a whole frame of error on every animation. The
     two candidates differ by exactly the terminator, so the measurement picks
     one.

  Both ROM tables below are generated, not transcribed.

    lemalta test --alongside --lua scripts/probes/wakeup/verify_knockdown_animation.lua \
      --log knockdown_animation.log --marker KDANIM_DONE --timeout 300

  EXPECT: SUMMARY: 4 passed, 0 failed.

    * the rollout restored the machine;
    * the defender launched and then landed -- no landing tick, no branch to
      read, and everything below would be reported off row nil;
    * THE NON-VACUITY CHECK: the resolved animation block was actually
      ENTERED. A span of 0 means the id or the hurt-table path is wrong, and
      it would otherwise print a confident zero and a tidy delta;
    * the span is a WHOLE NUMBER of animation cycles. That is the real claim
      here -- the block loops, so it does not set the branch's duration, and
      asserting the multiple rather than a length is what makes a future
      change that makes the animation authoritative fail instead of pass.

  [MEASURED] docs/wakeup-decoded.md §10, from this probe -- Demitri 2HK on
  Morrigan:

    +0x117 at the landing tick = 1     -> the NO-TECH branch 0x024BBE ran
    +0x54 = 73  ->  HIT_TYPE_ANIM[73] = 9  ->  +1 = anim id 10
                ->  hurt table 0x17AEA2 (0x0BCF7A[5*4])  ->  block 0x17BFF8
    live +0x1C at the landing tick     = 0x17BFF8, exact
    block is 2 frames / 6 ticks; the pointer stayed inside it 18 ticks
    18 / 6 = 3.00 cycles exactly       (against 3.60 for the excl sum)

  So the log's last line should read `TERMINATOR FRAME: COUNTS (incl matches)`:
  flag 0x40 is a LOOP-BACK, not an end marker, and the terminator frame's
  duration counts (6, not 5). The whole-cycle division is what settles that --
  reasoning about Animate_Frame could not.

  FAIL LOOKS LIKE: `the resolved block 0x17BFF8 was actually entered` failing,
  i.e. span 0 -- the chain resolved to the wrong block, and the printed +0x54
  is where to start. A cycle count that is not near-integral (3.60, say) would
  mean the block does NOT loop and the animation really does time the branch,
  reversing §10. `+0x117 = 0 -> recovery branch` in the log means the
  scenario's premise did not hold and everything after it describes a
  different code path.

  NO LOG IS COMMITTED BESIDE THIS PROBE (`knockdown_animation.log` does not
  exist here); the figures above come from the doc.
]]
local Dev = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Scenario = require 'scripts.dev.scenario'

-- GENERATED from ROM. Morrigan (char id 5) hurt-animation table at
-- 0x17AEA2, reached via 0x0BCF7A[id*4] in 0x27EC0.
local HURT_TABLE = 0x17AEA2
local HIT_TYPE_ANIM = {
  [0] = 0,
  [1] = 3,
  [2] = 3,
  [3] = 9,
  [4] = 35,
  [5] = 42,
  [6] = 15,
  [7] = 15,
  [8] = 15,
  [9] = 25,
  [10] = 49,
  [11] = 2,
  [12] = 35,
  [13] = 33,
  [14] = 33,
  [15] = 31,
  [16] = 36,
  [17] = 66,
  [18] = 63,
  [19] = 45,
  [20] = 27,
  [21] = 52,
  [22] = 16,
  [23] = 19,
  [24] = 0,
  [25] = 25,
  [26] = 15,
  [27] = 27,
  [28] = 44,
  [29] = 3,
  [30] = 87,
  [31] = 92,
  [32] = 90,
  [33] = 98,
  [34] = 75,
  [35] = 78,
  [36] = 27,
  [37] = 52,
  [38] = 31,
  [39] = 3,
  [40] = 0,
  [41] = 3,
  [42] = 48,
  [43] = 19,
  [44] = 0,
  [45] = 33,
  [46] = 89,
  [47] = 33,
  [48] = 10,
  [49] = 42,
  [50] = 9,
  [51] = 31,
  [52] = 25,
  [53] = 15,
  [54] = 56,
  [55] = 42,
  [56] = 15,
  [57] = 15,
  [58] = 25,
  [59] = 42,
  [60] = 110,
  [61] = 0,
  [62] = 3,
  [63] = 3,
  [64] = 33,
  [65] = 3,
  [66] = 42,
  [67] = 0,
  [68] = 25,
  [69] = 35,
  [70] = 35,
  [71] = 0,
  [72] = 15,
  [73] = 9,
  [74] = 35,
  [75] = 35,
  [76] = 25,
  [77] = 35,
  [78] = 0,
  [79] = 0,
  [80] = 0,
  [81] = 0,
  [82] = 0,
  [83] = 0,
  [84] = 0,
  [85] = 0,
  [86] = 0,
  [87] = 0,
  [88] = 0,
  [89] = 0,
  [90] = 0,
  [91] = 0,
  [92] = 0,
  [93] = 0,
  [94] = 0,
  [95] = 255,
  [96] = 0,
  [97] = 0,
  [98] = 255,
  [99] = 255,
  [100] = 0,
  [101] = 255,
  [102] = 255,
  [103] = 255,
  [104] = 255,
  [105] = 255,
  [106] = 255,
  [107] = 255,
  [108] = 255,
  [109] = 255,
  [110] = 255,
  [111] = 255,
  [112] = 49,
  [113] = 206,
  [114] = 177,
  [115] = 82,
  [116] = 168,
  [117] = 148,
  [118] = 245,
  [119] = 9,
  [120] = 233,
  [121] = 232,
  [122] = 159,
  [123] = 70,
  [124] = 7,
  [125] = 192,
  [126] = 194,
  [127] = 196,
}
local ANIM = {
  [0] = { block = 0x17AF94, frames = 7, excl = 12, incl = 14 },
  [1] = { block = 0x17AF94, frames = 7, excl = 12, incl = 14 },
  [2] = { block = 0x17B104, frames = 16, excl = 29, incl = 30 },
  [3] = { block = 0x17B2B8, frames = 7, excl = 12, incl = 14 },
  [4] = { block = 0x17B2B8, frames = 7, excl = 12, incl = 14 },
  [5] = { block = 0x17B360, frames = 6, excl = 11, incl = 13 },
  [6] = { block = 0x17B3F0, frames = 2, excl = 2, incl = 4 },
  [7] = { block = 0x17B424, frames = 2, excl = 2, incl = 4 },
  [8] = { block = 0x17B458, frames = 2, excl = 2, incl = 4 },
  [9] = { block = 0x17BF00, frames = 3, excl = 16, incl = 17 },
  [10] = { block = 0x17BFF8, frames = 2, excl = 5, incl = 6 },
  [11] = { block = 0x17BEE8, frames = 1, excl = 0, incl = 1 },
  [12] = { block = 0x17BF94, frames = 1, excl = 0, incl = 1 },
  [13] = { block = 0x17BFAC, frames = 1, excl = 0, incl = 3 },
  [14] = { block = 0x17BFC4, frames = 2, excl = 5, incl = 15 },
  [15] = { block = 0x17BE6C, frames = 2, excl = 2, incl = 4 },
  [16] = { block = 0x17BC84, frames = 2, excl = 3, incl = 6 },
  [17] = { block = 0x17BB18, frames = 1, excl = 0, incl = 3 },
  [18] = { block = 0x17BB30, frames = 1, excl = 0, incl = 41 },
  [19] = { block = 0x17BB48, frames = 4, excl = 32, incl = 37 },
  [20] = { block = 0x17B75C, frames = 3, excl = 11, incl = 12 },
  [21] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [22] = { block = 0x17BCB8, frames = 8, excl = 19, incl = 22 },
  [23] = { block = 0x17BBC0, frames = 8, excl = 21, incl = 24 },
  [24] = { block = 0x17BBA8, frames = 1, excl = 0, incl = 3 },
  [25] = { block = 0x17B868, frames = 3, excl = 6, incl = 16 },
  [26] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [27] = { block = 0x17B088, frames = 1, excl = 0, incl = 4 },
  [28] = { block = 0x17B0A0, frames = 1, excl = 0, incl = 3 },
  [29] = { block = 0x17B0A0, frames = 1, excl = 0, incl = 3 },
  [30] = { block = 0x17B0B8, frames = 1, excl = 0, incl = 11 },
  [31] = { block = 0x17C05C, frames = 2, excl = 3, incl = 6 },
  [32] = { block = 0x17C0A8, frames = 1, excl = 0, incl = 3 },
  [33] = { block = 0x17B284, frames = 2, excl = 2, incl = 4 },
  [34] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [35] = { block = 0x17BA58, frames = 8, excl = 29, incl = 32 },
  [36] = { block = 0x17BD7C, frames = 3, excl = 20, incl = 21 },
  [37] = { block = 0x17B75C, frames = 3, excl = 11, incl = 12 },
  [38] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [39] = { block = 0x17B7A4, frames = 6, excl = 15, incl = 18 },
  [40] = { block = 0x17BEA0, frames = 2, excl = 5, incl = 6 },
  [41] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [42] = { block = 0x17B6E4, frames = 5, excl = 28, incl = 29 },
  [43] = { block = 0x17B75C, frames = 3, excl = 11, incl = 12 },
  [44] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [45] = { block = 0x17B6E4, frames = 5, excl = 28, incl = 29 },
  [46] = { block = 0x17B75C, frames = 3, excl = 11, incl = 12 },
  [47] = { block = 0x17BEA0, frames = 2, excl = 5, incl = 6 },
  [48] = { block = 0x17BEE8, frames = 1, excl = 0, incl = 1 },
  [49] = { block = 0x17B838, frames = 2, excl = 6, incl = 16 },
  [50] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [51] = { block = 0x17B03C, frames = 2, excl = 3, incl = 6 },
  [52] = { block = 0x17B070, frames = 1, excl = 0, incl = 3 },
  [53] = { block = 0x17BEA0, frames = 2, excl = 5, incl = 6 },
  [54] = { block = 0x17BEA0, frames = 2, excl = 5, incl = 6 },
  [55] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [56] = { block = 0x17C694, frames = 6, excl = 130, incl = 133 },
  [57] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [58] = { block = 0x17BF48, frames = 3, excl = 8, incl = 12 },
  [59] = { block = 0x17BF48, frames = 3, excl = 8, incl = 12 },
  [60] = { block = 0x17BF00, frames = 3, excl = 16, incl = 17 },
  [61] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [62] = { block = 0x17BF18, frames = 2, excl = 12, incl = 13 },
  [63] = { block = 0x17B7A4, frames = 6, excl = 15, incl = 18 },
  [64] = { block = 0x17BF30, frames = 1, excl = 0, incl = 1 },
  [65] = { block = 0x17B744, frames = 1, excl = 0, incl = 1 },
  [66] = { block = 0x17B75C, frames = 3, excl = 11, incl = 12 },
  [67] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [68] = { block = 0x17B504, frames = 7, excl = 21, incl = 25 },
  [69] = { block = 0x17B5AC, frames = 4, excl = 6, incl = 9 },
  [70] = { block = 0x17B66C, frames = 5, excl = 16, incl = 20 },
  [71] = { block = 0x17B60C, frames = 4, excl = 6, incl = 9 },
  [72] = { block = 0x17B66C, frames = 5, excl = 16, incl = 20 },
  [73] = { block = 0x17B48C, frames = 5, excl = 24, incl = 27 },
  [74] = { block = 0x17BDC4, frames = 5, excl = 20, incl = 23 },
  [75] = { block = 0x17B9F4, frames = 4, excl = 45, incl = 60 },
  [76] = { block = 0x17C76C, frames = 4, excl = 9, incl = 12 },
  [77] = { block = 0x17C76C, frames = 4, excl = 9, incl = 12 },
  [78] = { block = 0x17C76C, frames = 4, excl = 9, incl = 12 },
  [79] = { block = 0x17C76C, frames = 4, excl = 9, incl = 12 },
  [80] = { block = 0x17C76C, frames = 4, excl = 9, incl = 12 },
  [81] = { block = 0x17C800, frames = 4, excl = 32, incl = 35 },
  [82] = { block = 0x17C7D0, frames = 2, excl = 3, incl = 4 },
  [83] = { block = 0x17C860, frames = 1, excl = 0, incl = 3 },
  [84] = { block = 0x17C8C0, frames = 1, excl = 0, incl = 3 },
  [85] = { block = 0x17C878, frames = 4, excl = 7, incl = 10 },
  [86] = { block = 0x17BED0, frames = 2, excl = 4, incl = 5 },
  [87] = { block = 0x17C0D8, frames = 9, excl = 17, incl = 19 },
  [88] = { block = 0x17C1B0, frames = 12, excl = 33, incl = 48 },
  [89] = { block = 0x17C0C0, frames = 1, excl = 0, incl = 3 },
  [90] = { block = 0x17C3B8, frames = 4, excl = 9, incl = 12 },
  [91] = { block = 0x17C2D0, frames = 2, excl = 6, incl = 12 },
  [92] = { block = 0x17C304, frames = 2, excl = 4, incl = 8 },
  [93] = { block = 0x17C338, frames = 2, excl = 3, incl = 6 },
  [94] = { block = 0x17C36C, frames = 1, excl = 0, incl = 255 },
  [95] = { block = 0x17C384, frames = 2, excl = 4, incl = 8 },
  [96] = { block = 0x17C648, frames = 1, excl = 0, incl = 4 },
  [97] = { block = 0x17C660, frames = 2, excl = 2, incl = 4 },
  [98] = { block = 0x17B9DC, frames = 1, excl = 0, incl = 255 },
  [99] = { block = 0x17B974, frames = 2, excl = 2, incl = 4 },
  [100] = { block = 0x17B9A8, frames = 2, excl = 2, incl = 4 },
  [101] = { block = 0x17C3B8, frames = 4, excl = 9, incl = 12 },
  [102] = { block = 0x17C41C, frames = 6, excl = 15, incl = 18 },
  [103] = { block = 0x17C41C, frames = 6, excl = 15, incl = 18 },
  [104] = { block = 0x17C41C, frames = 6, excl = 15, incl = 18 },
  [105] = { block = 0x17C41C, frames = 6, excl = 15, incl = 18 },
  [106] = { block = 0x17C4B0, frames = 2, excl = 4, incl = 8 },
  [107] = { block = 0x17B8B0, frames = 1, excl = 0, incl = 3 },
  [108] = { block = 0x17B8C8, frames = 1, excl = 0, incl = 3 },
  [109] = { block = 0x17C028, frames = 2, excl = 3, incl = 6 },
  [110] = { block = 0x17C8D8, frames = 2, excl = 16, incl = 26 },
  [111] = { block = 0x17CA70, frames = 14, excl = 78, incl = 84 },
  [112] = { block = 0x17D104, frames = 1, excl = 0, incl = 127 },
  [113] = { block = 0x17CBC4, frames = 11, excl = 26, incl = 29 },
  [114] = { block = 0x17CCD0, frames = 11, excl = 26, incl = 29 },
  [115] = { block = 0x17CDDC, frames = 11, excl = 26, incl = 29 },
  [116] = { block = 0x17CEE8, frames = 6, excl = 16, incl = 17 },
  [117] = { block = 0x17CF7C, frames = 10, excl = 29, incl = 30 },
  [118] = { block = 0x17D070, frames = 6, excl = 6, incl = 16 },
  [119] = { block = 0x17D11C, frames = 4, excl = 6, incl = 12 },
  [120] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [121] = { block = 0x17B0A2, frames = 5, excl = 0, incl = 175 },
  [122] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [123] = { block = 0x17AEBA, frames = 1, excl = 0, incl = 16 },
  [124] = { block = 0x17EBF4, frames = 12, excl = 0, incl = 0 },
  [125] = { block = 0x17AEA3, frames = 2, excl = 242, incl = 484 },
  [126] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [127] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [128] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [129] = { block = 0x17F1AA, frames = 35, excl = 0, incl = 134 },
  [130] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [131] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [132] = { block = 0x17AFA1, frames = 16, excl = 5, incl = 29 },
  [133] = { block = 0x17B0A2, frames = 5, excl = 0, incl = 175 },
  [134] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [135] = { block = 0x17AEBA, frames = 1, excl = 0, incl = 16 },
  [136] = { block = 0x17EC1E, frames = 1, excl = 0, incl = 57 },
  [137] = { block = 0x17AEA3, frames = 2, excl = 242, incl = 484 },
  [138] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [139] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [140] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [141] = { block = 0x17F1AA, frames = 35, excl = 0, incl = 134 },
  [142] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [143] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [144] = { block = 0x17AFA1, frames = 16, excl = 5, incl = 29 },
  [145] = { block = 0x17B0A2, frames = 5, excl = 0, incl = 175 },
  [146] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [147] = { block = 0x17AEBA, frames = 1, excl = 0, incl = 16 },
  [148] = { block = 0x17EBF4, frames = 12, excl = 0, incl = 0 },
  [149] = { block = 0x17AEA3, frames = 2, excl = 242, incl = 484 },
  [150] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [151] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [152] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [153] = { block = 0x17F1AA, frames = 35, excl = 0, incl = 134 },
  [154] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [155] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [156] = { block = 0x17AFA1, frames = 16, excl = 5, incl = 29 },
  [157] = { block = 0x17B0A2, frames = 5, excl = 0, incl = 175 },
  [158] = { block = 0x17AEA2, frames = 1, excl = 0, incl = 0 },
  [159] = { block = 0x17AEBA, frames = 1, excl = 0, incl = 16 },
}

local run = Dev.begin{
  title = "the no-tech knockdown animation, identified and timed",
  log = "knockdown_animation.log", marker = "KDANIM_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { character = { [1] = "DE" }, in_match = true },
}
if not run then return end
local log = run.log
if type(spec) ~= "table" or type(spec.rollout) ~= "function" then
  Dev.check(run, false, "spec.rollout is present"); Dev.finish(run); return
end

local P  = MemoryMap.Player
local P2 = MemoryMap.P2_BASE

local W = {
  { k = "hit",  addr = P2 + 0x54,            size = 1 },  -- GET_HIT_TYPE
  { k = "tech", addr = P2 + 0x117,           size = 1 },  -- Throw-Tech Failed
  { k = "anim", addr = P2 + 0x1C,            size = 4 },  -- animation pointer
  { k = "sub",  addr = P2 + P.MOVE_SUBSTATE, size = 1 },
  { k = "air",  addr = P2 + P.AIR_STATE,     size = 1 },
}
local function warg() local o={} for i,s in ipairs(W) do o[i]={addr=s.addr,size=s.size} end return o end

local approach, dir = Scenario.measure_approach(36, 120, log)
if not approach then Dev.check(run, false, "closed to range"); Dev.finish(run); return end

local HORIZON = math.min(spec.max_steps() - approach, 150)
local plan = {}
for i = 1, approach do plan[i] = Scenario.row{ p1 = { dir = dir } } end
for i = 1, HORIZON do
  plan[approach + i] = Scenario.row{ p1 = { dir = i < 4 and 2 or 5, hk = i < 4 } }
end

local r = spec.rollout{ steps = approach + HORIZON, watch = warg(), inputs = plan }
Dev.check(run, r.restored, "the rollout restored the machine")

local rows = {}
for i = approach + 1, #r.rows do
  local x = {}
  for j, s in ipairs(W) do x[s.k] = r.rows[i][j] end
  rows[#rows + 1] = x
end

-- The landing tick: AIR_STATE goes non-zero (launched) and then back to 0.
local launched, landed
for i, x in ipairs(rows) do
  if x.air ~= 0 and not launched then launched = i end
  if launched and x.air == 0 and not landed then landed = i break end
end
Dev.check(run, landed ~= nil, "the defender launched and then landed")
if not landed then Dev.finish(run) return end

local at = rows[landed]
log(("# landing at step %d: +0x54=%d  +0x117=%d  anim=0x%06X")
  :format(landed, at.hit, at.tech, at.anim))

-- The no-tech branch is the one taken when +0x117 is NON-ZERO. Report which
-- branch actually ran rather than assuming Morrigan did not tech.
log(("# +0x117 (Throw-Tech Failed) = %d -> %s branch")
  :format(at.tech, at.tech ~= 0 and "NO-TECH (0x024BBE)" or "recovery (0x024BDE)"))

local aid = HIT_TYPE_ANIM[at.hit]
if aid then aid = aid + 1 end
log(("# HIT_TYPE_ANIM[%d] + 1 = %s"):format(at.hit, tostring(aid)))

local a = aid and ANIM[aid]
if not a then
  Dev.check(run, false,
    ("anim id %s is outside the generated table -- extend it"):format(tostring(aid)))
  Dev.finish(run) return
end
log(("# ROM anim id %d: block 0x%06X, %d frames, excl=%d incl=%d")
  :format(aid, a.block, a.frames, a.excl, a.incl))

-- Measure how long the animation pointer stays inside that block.
local lo, hi = a.block, a.block + a.frames * 0x18
local span, first = 0, nil
for i = landed, #rows do
  if rows[i].anim >= lo and rows[i].anim < hi then
    if not first then first = i end
    span = span + 1
  elseif first then break end
end
log(("# animation pointer inside the block for %d ticks (from step %s)")
  :format(span, tostring(first)))

Dev.check(run, first ~= nil,
  ("the resolved block 0x%06X was actually entered; if not, the id or the "
   .. "hurt-table path is wrong"):format(a.block))

if first then
  local d_excl, d_incl = math.abs(span - a.excl), math.abs(span - a.incl)
  log(("# measured %d   vs excl %d (delta %d)   vs incl %d (delta %d)")
    :format(span, a.excl, d_excl, a.incl, d_incl))
  -- The block LOOPS. Flag 0x40 is a loop-back, not an end: measured 18 ticks
  -- against a 6-tick block is exactly three cycles. So the animation does NOT
  -- govern how long the no-tech branch lasts -- it cycles while the state
  -- machine waits on something else. Assert the multiple, not the length.
  local cyc = a.incl > 0 and (span / a.incl) or 0
  log(("# span / incl = %.2f cycles   span / excl = %.2f")
    :format(cyc, a.excl > 0 and (span / a.excl) or 0))
  Dev.check(run, math.abs(cyc - math.floor(cyc + 0.5)) < 0.05,
    ("the span is a whole number of animation cycles (%.2f) -- so flag 0x40 "
     .. "loops and the animation does not set the duration"):format(cyc))
  log(("# TERMINATOR FRAME: %s"):format(
    d_incl < d_excl and "COUNTS (incl matches)" or
    d_excl < d_incl and "does NOT count (excl matches)" or
    "undecided -- excl and incl are equidistant"))
end

Dev.finish(run)
