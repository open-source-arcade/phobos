--[[
  GENERATED FILE -- do not edit by hand.
  Regenerate with: tools/gen_breakpoints.py

  Source: vsavj.json (Ghidra annotation export), 585 character-scoped
  code addresses. Kinds: anim_table=15, attempt=155, chance_table=21, handler=388, table=6.

  VERIFIED: 4 of 585. Everything else is inferred from its
  label, NOT confirmed by watching a hook fire. `verified = true` is set
  ONLY from breakpoint-verified.json, which the generator merges by
  address -- editing this file by hand loses the edit at the next
  regeneration, silently. Entries carrying result = "disproved" /
  "ambiguous" were checked and FAILED, which is different from unchecked.
  MemoryMap.ExecHooks remains the separate, hand-verified set; the two are
  deliberately not merged.

  A `<XX>_..._Attempt` ENTRY IS NOT AN INITIATION BREAKPOINT. [ROM] It is
  one recogniser in the character's straight-line special-attempt block,
  walked top to bottom on every actionable tick, so it fires constantly
  whether or not a move comes out (measured at ~2.55 hits/frame while
  idle). The initiation event is the recogniser's BRANCH TARGET -- the
  move's handler, kind = "handler" here, and carried per character per
  move id as `handler` in scripts/state/input-checks.lua's MOVE_MOTION.

  Character codes come from the wiki JSONs' own `prefix` fields, the same
  key char-moves headers use ("-- PL1 (MO) FF8506").

  Use scripts/core/breakpoints.lua to filter/arm these rather than
  indexing this table directly.
]]

return {
  meta = {
    source = "vsavj.json",
    count = 585,
    characters = 17,
  },
  entries = {
    {name = "AN_Handle_Special_Attempt", address = 0x03B854, char = "AN", kind = "attempt", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_PitToUnderworld_Attempt", address = 0x03B85C, char = "AN", kind = "attempt", verified = false},
    {name = "AN_P.Salvation-L2_Attempt", address = 0x03B86A, char = "AN", kind = "attempt", verified = false},
    {name = "AN_P.Decoration-L3_Attempt", address = 0x03B878, char = "AN", kind = "attempt", verified = false},
    {name = "AN_P.Magic-L1_Attempt", address = 0x03B886, char = "AN", kind = "attempt", verified = false},
    {name = "AN_PitOfBlame_Attempt", address = 0x03B894, char = "AN", kind = "attempt", verified = false},
    {name = "AN_SpellOfTurningIn_Attempt", address = 0x03B8A2, char = "AN", kind = "attempt", verified = false},
    {name = "AN_SpellOfTurningOut_Attempt", address = 0x03B8B0, char = "AN", kind = "attempt", verified = false},
    {name = "AN_WordOfTruth-GuarCan_Attempt", address = 0x03B8BE, char = "AN", kind = "attempt", verified = false},
    {name = "AN_RoyalJudgement_Attempt", address = 0x03B8CC, char = "AN", kind = "attempt", verified = false},
    {name = "AN_MummyDrop_Attempt", address = 0x03B8DA, char = "AN", kind = "attempt", verified = false},
    {name = "AN_CobraBlow_Attempt", address = 0x03B8E8, char = "AN", kind = "attempt", verified = false},
    {name = "AN_Coffin_Attempt", address = 0x03B8F6, char = "AN", kind = "attempt", verified = false},
    {name = "AN_Taunt_Attempt", address = 0x03B904, char = "AN", kind = "attempt", verified = false},
    {name = "AN_SPCL_Coffin", address = 0x03B910, char = "AN", kind = "handler", verified = false},  -- Check if a projectile is on-screen
    {name = "AN_SPCL_SpellOfTurningIn", address = 0x03B95A, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_SPCL_SpellOfTurningOut", address = 0x03B978, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_SPCL_RoyalJudgement", address = 0x03B9A4, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_SPCL_CobraBlow", address = 0x03B9DC, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_SPCL_MummyDrop", address = 0x03BA00, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_EX_PitToUnderworld", address = 0x03BA30, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_EX_P.Magic-L1", address = 0x03BA60, char = "AN", kind = "handler", verified = false},  -- A4 = FF8800 A6 = FF8400
    {name = "AN_EX_P.Salvation-L2", address = 0x03BA9A, char = "AN", kind = "handler", verified = false},  -- A4 = FF8800 A6 = FF8400
    {name = "AN_EX_P.Decoration-L3", address = 0x03BAD6, char = "AN", kind = "handler", verified = false},  -- A4 = FF8800 A6 = FF8400
    {name = "AN_EX_P.Decoration-L3-Variant", address = 0x03BB12, char = "AN", kind = "handler", verified = false},  -- A4 = FF8800 A6 = FF8400
    {name = "AN_SPCL_PitOfBlame-OTG", address = 0x03BB4E, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_SPCL_Taunt", address = 0x03BB74, char = "AN", kind = "handler", verified = false},  -- Check Dark-Force 0xFF8510
    {name = "AN_SPCL_WordOfTruth-GuarCan", address = 0x03BBA2, char = "AN", kind = "handler", verified = false},  -- A4 = FF8800 A6 = FF8400
    {name = "AN_Taunt_Corpse-Breakdance", address = 0x03D902, char = "AN", kind = "handler", verified = false},  -- Anak's special-Taunt State
    {name = "AN_Taunt_Chances", address = 0x03D97A, char = "AN", kind = "handler", verified = false},
    {name = "AN_Taunt-Standard", address = 0x03D992, char = "AN", kind = "handler", verified = false},
    {name = "AN_DarkForce_Execute", address = 0x03DA16, char = "AN", kind = "handler", verified = false},
    {name = "AN_Intro-Human", address = 0x03E1BC, char = "AN", kind = "handler", verified = false},
    {name = "AN_Intro-CPU", address = 0x03E234, char = "AN", kind = "handler", verified = false},
    {name = "AN_Win_Pose", address = 0x03E25E, char = "AN", kind = "handler", verified = false},
    {name = "AN_Win-Pose_Chance-Table", address = 0x03E2BE, char = "AN", kind = "chance_table", verified = false},
    {name = "AN_Enhanced_Win-Poses", address = 0x03E4AC, char = "AN", kind = "handler", verified = false},
    {name = "AN_Spell-of-Turning", address = 0x03E53A, char = "AN", kind = "handler", verified = false},
    {name = "AN_Spell-of-Turning_Calculate", address = 0x03E7E0, char = "AN", kind = "handler", verified = false},
    {name = "AN_projectile_type_jump_table", address = 0x03E838, char = "AN", kind = "table", verified = false},
    {name = "AN_Walk_Speed_Unused", address = 0x0BD92A, char = "AN", kind = "handler", verified = false},  -- EX-Anakaris
    {name = "AN_anim_table", address = 0x18AF7A, char = "AN", kind = "anim_table", verified = false},
    {name = "AU_Intro-Standard", address = 0x04438A, char = "AU", kind = "handler", verified = false},
    {name = "AU_Win-Pose_Chance-Table", address = 0x04469A, char = "AU", kind = "chance_table", verified = false},
    {name = "AU_Handle_Special_Attempt", address = 0x044AD6, char = "AU", kind = "attempt", verified = false},
    {name = "AU_TrickyFish_Attempt", address = 0x044AE4, char = "AU", kind = "attempt", verified = false},
    {name = "AU_SeaRage_Attempt", address = 0x044AF2, char = "AU", kind = "attempt", verified = false},
    {name = "AU_CrystalLancer_Attempt", address = 0x044B00, char = "AU", kind = "attempt", verified = false},
    {name = "AU_GemsAnger_Attempt", address = 0x044B0E, char = "AU", kind = "attempt", verified = false},
    {name = "AU_EX_AquaSpread#1_Attempt", address = 0x044B1C, char = "AU", kind = "attempt", verified = false},
    {name = "AU_EX_AquaSpread#2_Attempt", address = 0x044B2A, char = "AU", kind = "attempt", verified = false},
    {name = "AU_SonicWave_Attempt", address = 0x044B38, char = "AU", kind = "attempt", verified = false},
    {name = "AU_PoisonGas_Attempt", address = 0x044B46, char = "AU", kind = "attempt", verified = false},
    {name = "AU_DirectScissors_Attempt", address = 0x044B54, char = "AU", kind = "attempt", verified = false},
    {name = "AU_Taunt_Attempt", address = 0x044B62, char = "AU", kind = "attempt", verified = false},
    {name = "AU_Taunt", address = 0x044B70, char = "AU", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "AU_SPCL_JumpOnStingRay", address = 0x044B92, char = "AU", kind = "handler", verified = false},  -- Check player is in Dark-Force, 0xFF8510
    {name = "AU_SPCL_TrickyFish", address = 0x044BC4, char = "AU", kind = "handler", verified = false},  -- Check if (AU) is on the StingRay Dark Force Properties Aulbath - Sting Ray state
    {name = "AU_SPCL_CrystalLancer", address = 0x044C04, char = "AU", kind = "handler", verified = false},  -- Check if (AU) is on the StingRay Dark Force Properties Aulbath - Sting Ray state
    {name = "AU_SPCL_SonicWave", address = 0x044C44, char = "AU", kind = "handler", verified = false},  -- Check if Socin-Wave is on-screen, 0xFF8549
    {name = "AU_SPCL_PoisonGas", address = 0x044C70, char = "AU", kind = "handler", verified = false},  -- AU - Gas hitbox is active
    {name = "AU_EX_AquaSpread", address = 0x044CA4, char = "AU", kind = "handler", verified = false},  -- Projectile Counter
    {name = "AU_EX_AquaSpread#2", address = 0x044CD8, char = "AU", kind = "handler", verified = false},  -- Projectile Counter
    {name = "AU_EX_SeaRage", address = 0x044D0C, char = "AU", kind = "handler", verified = false},  -- Projectile Counter
    {name = "AU_EX_WaterJail", address = 0x044D52, char = "AU", kind = "handler", verified = false},  -- Check if Water-Jail is on-screen, 0xFF854C
    {name = "AU_SPCL_GemsAnger", address = 0x044D7E, char = "AU", kind = "handler", verified = false},  -- Check if (AU) is on the StingRay Dark Force Properties Aulbath - Sting Ray state
    {name = "AU_EX_DirectScissors", address = 0x044DBE, char = "AU", kind = "handler", verified = false},  -- Check if (AU) is in a dash-state, 0xFF8515
    {name = "AU_DarkForce_Execute", address = 0x045D8A, char = "AU", kind = "handler", verified = false},
    {name = "AU_Slapchop_Deathblow", address = 0x07332A, char = "AU", kind = "handler", verified = false},
    {name = "AU_Walk_Speed_Unused", address = 0x0BD942, char = "AU", kind = "handler", verified = false},  -- EX-Aulbath
    {name = "AU_anim_table", address = 0x1D8D8E, char = "AU", kind = "anim_table", verified = false},
    {name = "BI_Air-Throw", address = 0x041226, char = "BI", kind = "handler", verified = false},
    {name = "BI_Handle_Special_Attempt", address = 0x04173C, char = "BI", kind = "attempt", verified = false},  -- Player holds attack button
    {name = "BI_KarameDama_Attempt", address = 0x04175A, char = "BI", kind = "attempt", verified = false},
    {name = "BI_CommaNage_Attempt", address = 0x041768, char = "BI", kind = "attempt", verified = false},
    {name = "BI_Bricks_Attempt", address = 0x041776, char = "BI", kind = "attempt", verified = false},
    {name = "BI_OniKubi_Attempt", address = 0x041784, char = "BI", kind = "attempt", verified = false},
    {name = "BI_Kienzan_Attempt", address = 0x041792, char = "BI", kind = "attempt", verified = false},
    {name = "BI_KarameDama-Air_Attempt", address = 0x0417A0, char = "BI", kind = "attempt", verified = false},
    {name = "BI_IaiGiri-High_Attempt", address = 0x0417AE, char = "BI", kind = "attempt", verified = false},
    {name = "BI_IaiGiri-Low_Attempt", address = 0x0417BC, char = "BI", kind = "attempt", verified = false},
    {name = "BI_SlapChop_Attempt", address = 0x0417CA, char = "BI", kind = "attempt", verified = false},
    {name = "BI_Taunt_Attempt", address = 0x0417D8, char = "BI", kind = "attempt", verified = false},
    {name = "BI_SPCL_Kienzan-or-GuarCan", address = 0x0417E4, char = "BI", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "BI_SPCL_Kienzan-Uppercut", address = 0x041800, char = "BI", kind = "handler", verified = false},  -- Reversal Timer
    {name = "BI_SPCL_IaiGiri-High", address = 0x041820, char = "BI", kind = "handler", verified = false},
    {name = "BI_SPCL_IaiGiri-Low", address = 0x041840, char = "BI", kind = "handler", verified = false},
    {name = "BI_KarameDama-Air", address = 0x041878, char = "BI", kind = "handler", verified = false},  -- Check Projectile-on Screen Flag, 0xFF8549
    {name = "BI_SPCL_KarameDama", address = 0x0418BA, char = "BI", kind = "handler", verified = false},
    {name = "BI_SPCL_CommaNage", address = 0x0418D6, char = "BI", kind = "handler", verified = false},
    {name = "BI_EX_OniKubi-HandGrab", address = 0x04190E, char = "BI", kind = "handler", verified = false},
    {name = "BI_Bricks", address = 0x04192A, char = "BI", kind = "handler", verified = false},  -- Projectile Counter
    {name = "BI_EX_SlapChop", address = 0x041952, char = "BI", kind = "handler", verified = false},  -- Toy-Touch, SlapChop & Pursuit Restriction Timer, 0xFF858A
    {name = "BI_K.D.-4+P", address = 0x0419EE, char = "BI", kind = "handler", verified = false},  -- move byte to 0xFF8506, special move allocation
    {name = "BI_SPCL_KarameDama", address = 0x041A04, char = "BI", kind = "handler", verified = false},  -- check if player is in an air-state, 0xFF8438 = 0x01
    {name = "BI_K.D.-Hayate", address = 0x041A74, char = "BI", kind = "handler", verified = false},
    {name = "BI_K.D.-ES-Hayate", address = 0x041A7E, char = "BI", kind = "handler", verified = false},
    {name = "BI_K.D.-FollowUp-Execute", address = 0x041A80, char = "BI", kind = "handler", verified = false},  -- move byte to 0xFF8506, special move allocation
    {name = "BI_Taunt", address = 0x041A86, char = "BI", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "BI_Intro-Animation#1", address = 0x04300A, char = "BI", kind = "handler", verified = false},
    {name = "BI_Win_Pose", address = 0x0431AC, char = "BI", kind = "handler", verified = false},  -- Win Pose Value
    {name = "BI_Win-Pose_Chance-Table", address = 0x0431D8, char = "BI", kind = "chance_table", verified = false},
    {name = "BI_DrawGame-Animate2", address = 0x043294, char = "BI", kind = "handler", verified = false},
    {name = "BI_DarkForce_Execute", address = 0x043634, char = "BI", kind = "handler", verified = false},
    {name = "BI_Slapchop_Deathblow", address = 0x06D66A, char = "BI", kind = "handler", verified = false},
    {name = "BI_Slapchop_Deathblow", address = 0x0BF75E, char = "BI", kind = "handler", verified = false},
    {name = "BI_anim_table", address = 0x1C4C62, char = "BI", kind = "anim_table", verified = false},
    {name = "BI_idle", address = 0x1C4CE0, char = "BI", kind = "handler", verified = false},
    {name = "BI_crouch_to_stand", address = 0x1C4E7C, char = "BI", kind = "handler", verified = false},
    {name = "BI_walk_forward", address = 0x1C4F58, char = "BI", kind = "handler", verified = false},
    {name = "BI_slapchop_deathblow", address = 0x1CB1F2, char = "BI", kind = "handler", verified = false},
    {name = "BU_DoubleJump", address = 0x0272FE, char = "BU", kind = "handler", verified = false},  -- Character ID = Bulleta
    {name = "BU_Air-throw", address = 0x02DC54, char = "BU", kind = "handler", verified = false},
    {name = "BU_Handle_Special_Attempt", address = 0x02DF84, char = "BU", kind = "attempt", verified = false},
    {name = "BU_Hunstman_Attempt", address = 0x02DF92, char = "BU", kind = "attempt", verified = false},
    {name = "BU_SentTyphoon_Attempt", address = 0x02DFA0, char = "BU", kind = "attempt", verified = false},
    {name = "BU_AppleForYou_Attempt", address = 0x02DFAE, char = "BU", kind = "attempt", verified = false},
    {name = "BU_Basket_Attempt", address = 0x02DFBC, char = "BU", kind = "attempt", verified = false},
    {name = "BU_GuarCan_Attempt", address = 0x02DFCA, char = "BU", kind = "attempt", verified = false},
    {name = "BU_Molotov_Attempt", address = 0x02DFD8, char = "BU", kind = "attempt", verified = false},
    {name = "BU_MissileHigh_Attempt", address = 0x02DFE6, char = "BU", kind = "attempt", verified = false},
    {name = "BU_MissleLow_Attempt", address = 0x02DFF4, char = "BU", kind = "attempt", verified = false},
    {name = "BU_MissleVert_Attempt", address = 0x02E002, char = "BU", kind = "attempt", verified = false},
    {name = "BU_TellMeWhyAttempt", address = 0x02E010, char = "BU", kind = "handler", verified = false},
    {name = "BU_Taunt_Attempt", address = 0x02E01E, char = "BU", kind = "attempt", verified = false},
    {name = "BU_SPCL_MissileHigh", address = 0x02E02A, char = "BU", kind = "handler", verified = false},
    {name = "BU_SPCL_MissileLow", address = 0x02E044, char = "BU", kind = "handler", verified = false},
    {name = "BU_SPCL_MissileVert", address = 0x02E05E, char = "BU", kind = "handler", verified = false},
    {name = "BU_SPCL_Molotov", address = 0x02E07C, char = "BU", kind = "handler", verified = false},  -- BU - Projectile on screen flag
    {name = "BU_SPCL_Basket", address = 0x02E0A4, char = "BU", kind = "handler", verified = false},
    {name = "BU_SPCL_TellMeWhy", address = 0x02E0C0, char = "BU", kind = "handler", verified = false},  -- Player holds a direction = 2 is back
    {name = "BU_EX_AppleForYou", address = 0x02E0E8, char = "BU", kind = "handler", verified = false},
    {name = "BU_EX_Obaa-Chan", address = 0x02E104, char = "BU", kind = "handler", verified = false},  -- BU - Projectile on-screen flag
    {name = "BU_EX_Hunstman", address = 0x02E128, char = "BU", kind = "handler", verified = false},
    {name = "BU_SPCL_SentTyphoon", address = 0x02E144, char = "BU", kind = "handler", verified = false},
    {name = "BU_SPCL_GuarCan", address = 0x02E17C, char = "BU", kind = "handler", verified = false},  -- Player is in block-stun
    {name = "BU_SPCL_Taunt", address = 0x02E1A6, char = "BU", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "BU_SpecialIntro", address = 0x02F6B4, char = "BU", kind = "handler", verified = false},  -- Status 2 value
    {name = "BU_Win_Pose", address = 0x02F740, char = "BU", kind = "handler", verified = false},  -- Status 2 value
    {name = "BU_StoryMode-WinPose_0x0A", address = 0x02F78A, char = "BU", kind = "handler", verified = false},
    {name = "BU_Win-Pose_Chance-Table", address = 0x02F7AA, char = "BU", kind = "chance_table", verified = false},
    {name = "BU_DarkForce_Execute", address = 0x02F988, char = "BU", kind = "handler", verified = false},
    {name = "BU_Slapchop_Deathblow", address = 0x06E92C, char = "BU", kind = "handler", verified = false},
    {name = "BU_ES-Molly", address = 0x0928CA, char = "BU", kind = "handler", verified = false},
    {name = "BU_ST.HK", address = 0x0B531C, char = "BU", kind = "handler", verified = false},
    {name = "BU_3HK", address = 0x0B533C, char = "BU", kind = "handler", verified = false},
    {name = "BU_LP_Missile", address = 0x0B53BC, char = "BU", kind = "handler", verified = false},
    {name = "BU_LP_MissileVert", address = 0x0B53DC, char = "BU", kind = "handler", verified = false},
    {name = "BU_Walk_Speed_Unused", address = 0x0BD8FA, char = "BU", kind = "handler", verified = false},  -- EX-Bulleta
    {name = "BU_anim_table", address = 0x112C2C, char = "BU", kind = "anim_table", verified = false},
    {name = "DE_Handle_Special_Attempt", address = 0x02FF44, char = "DE", kind = "attempt", verified = false},
    {name = "DE_DemonBillion_Attempt", address = 0x02FF52, char = "DE", kind = "attempt", verified = false},
    {name = "DE_NegativeStolen_Attempt", address = 0x02FF60, char = "DE", kind = "attempt", verified = false},
    {name = "DE_DemonCradle_Attempt", address = 0x02FF6E, char = "DE", kind = "attempt", verified = false},
    {name = "DE_ChaosFlare_Attempt", address = 0x02FF7C, char = "DE", kind = "attempt", verified = false},
    {name = "DE_BatSpin_Attempt", address = 0x02FF8A, char = "DE", kind = "attempt", verified = false},
    {name = "DE_CommaEX_MidnightPleasure_Attempt", address = 0x02FF98, char = "DE", kind = "attempt", verified = false},
    {name = "DE_Taunt_Attempt", address = 0x02FFA6, char = "DE", kind = "attempt", verified = false},
    {name = "DE_SPCL_NegativeStolen", address = 0x02FFB2, char = "DE", kind = "handler", verified = false},  -- Mash-to-Escape button indicator
    {name = "DE_SPCL_DemonCradle", address = 0x02FFE2, char = "DE", kind = "handler", verified = true, evidence = "verify_move_breakpoints-demitri.log"},  -- confirm player is in block-stun, 0xFF8558  [verified 2026-08-06]
    {name = "DE_NotBlockState_Branch_DP", address = 0x02FFFE, char = "DE", kind = "table", verified = false},
    {name = "DE_SPCL_DemonCradle", address = 0x03001A, char = "DE", kind = "handler", verified = false},
    {name = "DE_SPCL_ChaosFlare", address = 0x030026, char = "DE", kind = "handler", verified = true, evidence = "verify_move_breakpoints-demitri.log"},  -- [verified 2026-08-06]
    {name = "DE_SPCL_ChaosFlare_Air", address = 0x030060, char = "DE", kind = "handler", verified = false},
    {name = "DE_SPCL_BatSpin", address = 0x03008C, char = "DE", kind = "handler", verified = false},
    {name = "DE_EX_DemonBillion", address = 0x0300A8, char = "DE", kind = "handler", verified = false},
    {name = "DE_EX_MidnightBliss", address = 0x0300C4, char = "DE", kind = "table", verified = false},
    {name = "DE_SPCL_Taunt", address = 0x0300E0, char = "DE", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "DE_CommaEX_MidnightPleasure", address = 0x030106, char = "DE", kind = "handler", verified = false},  -- Check if meter gauge = 0x02
    {name = "DE_Win_Pose", address = 0x0311E2, char = "DE", kind = "handler", verified = false},  -- Win Pose Value
    {name = "DE_Win-Pose_Chance-Table", address = 0x03120E, char = "DE", kind = "chance_table", verified = false},
    {name = "DE_DarkForce_Execute", address = 0x031372, char = "DE", kind = "handler", verified = false},
    {name = "DE_Walk_Speed_Unused", address = 0x0BD902, char = "DE", kind = "handler", verified = false},  -- EX-Demitri
    {name = "DE_Curse_Walk_Speed", address = 0x0BE302, char = "DE", kind = "handler", verified = false},
    {name = "DE_anim_table", address = 0x12C2FE, char = "DE", kind = "anim_table", verified = false},
    {name = "DE_idle", address = 0x12C362, char = "DE", kind = "handler", verified = false},
    {name = "DE_walk_forward", address = 0x12C5AA, char = "DE", kind = "handler", verified = false},
    {name = "DE_walk_backward", address = 0x12C6CE, char = "DE", kind = "handler", verified = false},
    {name = "DE_crouch", address = 0x12C822, char = "DE", kind = "handler", verified = false},
    {name = "FE_Air-Throw", address = 0x03EBB4, char = "FE", kind = "handler", verified = false},
    {name = "FE_Handle_Special_Attempt", address = 0x03F1C6, char = "FE", kind = "attempt", verified = false},
    {name = "FE_DeltaKick_Attempt", address = 0x03F1D4, char = "FE", kind = "attempt", verified = false},
    {name = "FE_DancingFlash_Attempt", address = 0x03F1E2, char = "FE", kind = "attempt", verified = false},
    {name = "FE_PHM_Attempt", address = 0x03F1F0, char = "FE", kind = "attempt", verified = false},
    {name = "FE_HellCat_Attempt", address = 0x03F1FE, char = "FE", kind = "attempt", verified = false},
    {name = "FE_RollingBuckler_Attempt", address = 0x03F20C, char = "FE", kind = "attempt", verified = false},
    {name = "FE_Cookie-Charge_Attempt", address = 0x03F21A, char = "FE", kind = "attempt", verified = false},
    {name = "FE_ToyTouch_Check", address = 0x03F228, char = "FE", kind = "handler", verified = false},
    {name = "FE_Taunt_Check", address = 0x03F236, char = "FE", kind = "handler", verified = false},
    {name = "FE_HeadRide_Check", address = 0x03F240, char = "FE", kind = "handler", verified = false},
    {name = "FE_CommandTaunt", address = 0x03F246, char = "FE", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "FE_Taunt", address = 0x03F272, char = "FE", kind = "handler", verified = false},
    {name = "FE_Cookie-Charging", address = 0x03F28E, char = "FE", kind = "handler", verified = false},  -- BYTE depends on attacks input - input check for punches, really
    {name = "FE_SPCL_RollingBuckler", address = 0x03F2BE, char = "FE", kind = "handler", verified = false},
    {name = "FE_SPCL_DeltaKick", address = 0x03F2DA, char = "FE", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "FE_SPCL_DeltaKick-GC", address = 0x03F2F2, char = "FE", kind = "handler", verified = false},  -- move byte to 0xFF8506, special move allocation
    {name = "FE_SPCL_CatSpike", address = 0x03F310, char = "FE", kind = "handler", verified = false},
    {name = "FE_SPC_HellCat", address = 0x03F32C, char = "FE", kind = "handler", verified = false},
    {name = "FE_EX_DancingFlash", address = 0x03F364, char = "FE", kind = "handler", verified = false},
    {name = "FE_EX_PleaseHelpMe", address = 0x03F380, char = "FE", kind = "handler", verified = false},  -- Projectile Counter
    {name = "FE_HeadRide", address = 0x03F3C0, char = "FE", kind = "handler", verified = false},  -- Check if FE is in a jumping-state
    {name = "FE_ToyTouch", address = 0x03F43E, char = "FE", kind = "handler", verified = false},  -- Toy-Touch, SlapChop & Pursuit Restriction Timer, 0xFF858A
    {name = "FE_Intro-Anakaris", address = 0x0409FA, char = "FE", kind = "handler", verified = false},
    {name = "FE_Intro-NotAnak", address = 0x040A1C, char = "FE", kind = "handler", verified = false},
    {name = "FE_Intro-Human", address = 0x040A24, char = "FE", kind = "handler", verified = false},
    {name = "FE_Intro-CPU", address = 0x040A40, char = "FE", kind = "handler", verified = false},
    {name = "FE_Win-Pose_Chance-Table", address = 0x040B94, char = "FE", kind = "chance_table", verified = false},
    {name = "FE_DarkForce_Execute", address = 0x040F52, char = "FE", kind = "handler", verified = false},
    {name = "FE_Walk_Speed_Unused", address = 0x0BD932, char = "FE", kind = "handler", verified = false},  -- EX-Felicia
    {name = "FE_anim_table", address = 0x1B1918, char = "FE", kind = "anim_table", verified = false},
    {name = "GA_DarkForce_Execute", address = 0x0316B6, char = "GA", kind = "handler", verified = false},  -- Action Counter
    {name = "GA_Handle_Special_Attempt", address = 0x031CFA, char = "GA", kind = "attempt", verified = false},
    {name = "GA_EX_DragonCannon_Attempt", address = 0x031D08, char = "GA", kind = "attempt", verified = false},
    {name = "GA_Beast-Diag_UpTowards_Attempt", address = 0x031D16, char = "GA", kind = "attempt", verified = false},
    {name = "GA_Beast-Horizontal_Attempt", address = 0x031D24, char = "GA", kind = "attempt", verified = false},
    {name = "GA_MomentSlice_Attempt", address = 0x031D32, char = "GA", kind = "attempt", verified = false},
    {name = "GA_MillionFlicker_Attempt", address = 0x031D40, char = "GA", kind = "attempt", verified = false},
    {name = "GA_Beast-Diagonal_Air_Attempt", address = 0x031D4E, char = "GA", kind = "attempt", verified = false},
    {name = "GA_ClimbRazor_Attempt", address = 0x031D5C, char = "GA", kind = "attempt", verified = false},
    {name = "GA_QuickMove_Attempt", address = 0x031D6A, char = "GA", kind = "attempt", verified = false},
    {name = "GA_Taunt_Attempt", address = 0x031D78, char = "GA", kind = "attempt", verified = false},
    {name = "GA_SPCL_WildCircular", address = 0x031D84, char = "GA", kind = "handler", verified = false},
    {name = "GA_SPCL_ClimbRazor", address = 0x031DBC, char = "GA", kind = "handler", verified = false},
    {name = "GA_SPCL_MillionFlilcker", address = 0x031DD6, char = "GA", kind = "handler", verified = false},
    {name = "GA_EX_DragonCannon", address = 0x031DF2, char = "GA", kind = "handler", verified = false},  -- Projectile Counter
    {name = "GA_SPCL_Beast-Horizontal", address = 0x031E16, char = "GA", kind = "handler", verified = false},
    {name = "GA_SPCL_Beast-Diag-UpTowards", address = 0x031E32, char = "GA", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "GA_SPCL_Beast-DiagonalDown_Air", address = 0x031E68, char = "GA", kind = "handler", verified = false},
    {name = "GA_SPCL_Beast-Diag-DownTowards", address = 0x031E82, char = "GA", kind = "handler", verified = false},  -- move byte to 0xFF8506, special move allocation
    {name = "GA_EX_MomentSlice", address = 0x031E94, char = "GA", kind = "handler", verified = false},  -- check if player is in an air-state, 0xFF8438 = 0x01
    {name = "GA_SPCL_QuickMove", address = 0x031EC2, char = "GA", kind = "handler", verified = false},  -- Player holds a direction = 2 is back
    {name = "GA_SPCL_Taunt", address = 0x031EE6, char = "GA", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "GA_Win_Pose", address = 0x03356E, char = "GA", kind = "handler", verified = false},  -- Character ID = Shadow Gallon
    {name = "GA_Win-Pose_Chance-Table", address = 0x0335A8, char = "GA", kind = "chance_table", verified = false},
    {name = "GA_Slapchop_Deathblow", address = 0x06D63A, char = "GA", kind = "handler", verified = false},
    {name = "GA_Projectile_Anim_Start", address = 0x13B494, char = "GA", kind = "handler", verified = false},
    {name = "HZ_anim_table", address = 0x16730A, char = "HZ", kind = "anim_table", verified = false},
    {name = "JE_Air-Throw", address = 0x050852, char = "JE", kind = "handler", verified = false},
    {name = "JE_Handle_Special_Attempt", address = 0x050BD8, char = "JE", kind = "attempt", verified = false},
    {name = "JE_Pit_Attempt", address = 0x050BE6, char = "JE", kind = "attempt", verified = false},
    {name = "JE_SanBassale_Attempt", address = 0x050BF4, char = "JE", kind = "attempt", verified = false},
    {name = "JE_IraSpinta_Attempt", address = 0x050C02, char = "JE", kind = "attempt", verified = false},
    {name = "JE_GuarCan_Attempt", address = 0x050C10, char = "JE", kind = "attempt", verified = false},
    {name = "JE_Nerofatica_Attempt", address = 0x050C1E, char = "JE", kind = "attempt", verified = false},
    {name = "JE_DioSega_Attempt", address = 0x050C2C, char = "JE", kind = "attempt", verified = false},
    {name = "JE_Taunt_Attempt", address = 0x050C3A, char = "JE", kind = "attempt", verified = false},
    {name = "JE_SPCL_DioSega", address = 0x050C4A, char = "JE", kind = "handler", verified = false},  -- Check 0xFF8549 Dio-Sega is on-screen
    {name = "JE_SPCL_DioSega_Air", address = 0x050C72, char = "JE", kind = "handler", verified = false},  -- Dark-Force Background
    {name = "JE_Branch_DF_Active", address = 0x050C86, char = "JE", kind = "handler", verified = false},
    {name = "JE_SPCL_GuarCan", address = 0x050CA0, char = "JE", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "JE_EX_Pit", address = 0x050CC6, char = "JE", kind = "handler", verified = false},
    {name = "JE_EX_Hand", address = 0x050CE8, char = "JE", kind = "handler", verified = false},
    {name = "JE_SPCL_IraSpinta", address = 0x050D0A, char = "JE", kind = "handler", verified = false},
    {name = "JE_SPCL_NeroFatica", address = 0x050D2A, char = "JE", kind = "handler", verified = false},
    {name = "JE_SPCL_SanBassale", address = 0x050D46, char = "JE", kind = "handler", verified = false},
    {name = "JE_SPCL_Taunt", address = 0x050D80, char = "JE", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "JE_Intro-Boss", address = 0x0529D8, char = "JE", kind = "handler", verified = false},  -- Status 2 value = Intro Animation
    {name = "JE_Intro-Standard", address = 0x052AAE, char = "JE", kind = "handler", verified = false},
    {name = "JE_Win_Pose", address = 0x052C20, char = "JE", kind = "handler", verified = false},
    {name = "JE_Win-Pose_Chance-Table", address = 0x052C80, char = "JE", kind = "chance_table", verified = false},
    {name = "JE_DarkForce_Execute", address = 0x052F40, char = "JE", kind = "handler", verified = false},
    {name = "JE_Walk_Speed_Unused", address = 0x0BD972, char = "JE", kind = "handler", verified = false},  -- EX-Jedah
    {name = "JE_anim_table", address = 0x248A94, char = "JE", kind = "anim_table", verified = false},
    {name = "LE_Win-Pose_Chance-Table", address = 0x04AB8A, char = "LE", kind = "chance_table", verified = false},
    {name = "LE_Handle_Special_Attempt", address = 0x04B30E, char = "LE", kind = "attempt", verified = false},
    {name = "LE_EX_Bomb_Attempt", address = 0x04B31C, char = "LE", kind = "attempt", verified = false},
    {name = "LE_EX_Swords_Attempt", address = 0x04B32A, char = "LE", kind = "attempt", verified = false},
    {name = "LE_CommeNage_Attempt", address = 0x04B338, char = "LE", kind = "attempt", verified = false},
    {name = "LE_Item_Attempt", address = 0x04B346, char = "LE", kind = "attempt", verified = false},
    {name = "LE_Gong_Attempt", address = 0x04B352, char = "LE", kind = "attempt", verified = false},
    {name = "LE_TNRH_Attempt", address = 0x04B360, char = "LE", kind = "attempt", verified = false},
    {name = "LE_Taunt_Attempt", address = 0x04B36E, char = "LE", kind = "attempt", verified = false},
    {name = "LE_SPCL_Item", address = 0x04B39E, char = "LE", kind = "handler", verified = false},  -- Projectile Counter
    {name = "LE_SPCL_Gong", address = 0x04B3C6, char = "LE", kind = "handler", verified = false},  -- check if player is in an air-state, 0xFF8438 = 0x01
    {name = "LE_SPCL_Pendulum", address = 0x04B3FA, char = "LE", kind = "handler", verified = false},  -- Check 0xFF85A3, LeiLei's remaining pendulums
    {name = "LE_NotBlockState_Branch_DP", address = 0x04B43C, char = "LE", kind = "table", verified = false},
    {name = "LE_SPCL_CommaNage", address = 0x04B448, char = "LE", kind = "handler", verified = false},
    {name = "LE_EX_Swords", address = 0x04B47E, char = "LE", kind = "handler", verified = false},  -- Projectile Counter
    {name = "LE_CommaEX_TNRH", address = 0x04B4AC, char = "LE", kind = "handler", verified = false},  -- Check if meter-gauge = 0x00
    {name = "LE_EX_Bomb", address = 0x04B4EC, char = "LE", kind = "handler", verified = false},  -- Projectile Counter
    {name = "LE_Taunt", address = 0x04B518, char = "LE", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "LE_Pendulum", address = 0x04B96A, char = "LE", kind = "handler", verified = false},  -- check if player is in an air-state, 0xFF8438 = 0x01
    {name = "LE_DarkForce_Execute", address = 0x04C6C0, char = "LE", kind = "handler", verified = false},  -- Throw Invulnerability
    {name = "LE_Anki-Hou", address = 0x04D174, char = "LE", kind = "handler", verified = false},
    {name = "LE_Delayed_Lin-Lin", address = 0x062EBA, char = "LE", kind = "handler", verified = false},
    {name = "LE_Walk_Speed_Unused", address = 0x0BD962, char = "LE", kind = "handler", verified = false},  -- EX-Lei-Lei
    {name = "LE_anim_table", address = 0x2171F2, char = "LE", kind = "anim_table", verified = false},
    {name = "LI_Story-Complete_WinPose", address = 0x04D414, char = "LI", kind = "handler", verified = false},  -- Opponent Character ID = Morrigan
    {name = "LI_Air-Throw", address = 0x04D8AA, char = "LI", kind = "handler", verified = false},
    {name = "LI_Handle_Special_Attempt", address = 0x04DCF6, char = "LI", kind = "attempt", verified = false},
    {name = "LI_SplendorLove_Attempt", address = 0x04DD04, char = "LI", kind = "attempt", verified = false},
    {name = "LI_ShiningBlade_Attempt", address = 0x04DD12, char = "LI", kind = "attempt", verified = false},
    {name = "LI_Gloomy_Attempt", address = 0x04DD20, char = "LI", kind = "attempt", verified = false},
    {name = "LI_MysticArrow_Attempt", address = 0x04DD2E, char = "LI", kind = "attempt", verified = false},
    {name = "LI_SoulFlash_Attempt", address = 0x04DD3C, char = "LI", kind = "attempt", verified = false},
    {name = "LI_SoulFlash_Air_Attempt", address = 0x04DD4A, char = "LI", kind = "attempt", verified = false},
    {name = "LI_MerryTurn_Attempt", address = 0x04DD58, char = "LI", kind = "attempt", verified = false},
    {name = "LI_SuperJump_Attempt", address = 0x04DD66, char = "LI", kind = "attempt", verified = false},
    {name = "LI_Taunt_Attempt", address = 0x04DD74, char = "LI", kind = "attempt", verified = false},
    {name = "LI_CommaEX_LuminousIllusion", address = 0x04DD80, char = "LI", kind = "handler", verified = false},  -- Check if meter-gauge = 0x00
    {name = "LI_EX_GloomyPuppetShow", address = 0x04DDA6, char = "LI", kind = "handler", verified = false},  -- Check 0xFF854A Lilith's Soul Flash on-screen
    {name = "LI_SPCL_Taunt", address = 0x04DDE6, char = "LI", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "LI_SPCL_UnfinishedSoulFlash", address = 0x04DE0E, char = "LI", kind = "handler", verified = false},  -- Check 0xFF854C Lilith's Gloomy on-screen
    {name = "LI_SPCL_MysticArrow", address = 0x04DE46, char = "LI", kind = "handler", verified = false},
    {name = "LI_SPCL_SuperJump", address = 0x04DE62, char = "LI", kind = "handler", verified = false},
    {name = "LI_EX_SplendorLove", address = 0x04DEC2, char = "LI", kind = "handler", verified = false},
    {name = "LI_SPCL_MerryTurn", address = 0x04DEDE, char = "LI", kind = "handler", verified = false},
    {name = "LI_SPCL_ShiningBlade", address = 0x04DEFA, char = "LI", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "LI_NotBlockState_Branch_DP", address = 0x04DF10, char = "LI", kind = "table", verified = false},
    {name = "LI_SPCL_SoulFlash", address = 0x04DF2C, char = "LI", kind = "handler", verified = false},  -- Check 0xFF854A Lilith's Soul Flash on-screen
    {name = "LI_SPCL_SoulFlash_Air", address = 0x04DF58, char = "LI", kind = "handler", verified = false},  -- Check 0xFF854A Lilith's Soul Flash on-screen
    {name = "LI_DarkForce_Execute", address = 0x04DF9A, char = "LI", kind = "handler", verified = false},
    {name = "LI_Taunt-Foods_Chance-Table", address = 0x04F178, char = "LI", kind = "chance_table", verified = false},
    {name = "LI_Gloomy-Dance_Chance-Table", address = 0x04FBEC, char = "LI", kind = "chance_table", verified = false},
    {name = "LI_Walk_Speed_Unused", address = 0x0BD96A, char = "LI", kind = "handler", verified = false},  -- EX-Lilith
    {name = "LI_anim_table", address = 0x22F8AA, char = "LI", kind = "anim_table", verified = false},
    {name = "MO_Air-Throw", address = 0x038ADA, char = "MO", kind = "handler", verified = false},  -- Special Move Strength Allocation
    {name = "MO_Dashing", address = 0x038B24, char = "MO", kind = "handler", verified = false},
    {name = "MO_Intro-Human", address = 0x0391F6, char = "MO", kind = "handler", verified = false},  -- Status 2 Value
    {name = "MO_Intro-CPU", address = 0x03926C, char = "MO", kind = "handler", verified = false},  -- Status 2 Value
    {name = "MO_Win_Pose", address = 0x0392BC, char = "MO", kind = "handler", verified = false},  -- Win Pose Value
    {name = "MO_Win-Pose_Write", address = 0x039302, char = "MO", kind = "handler", verified = false},
    {name = "MO_Win-Pose_Chance-Table", address = 0x039322, char = "MO", kind = "chance_table", verified = false},
    {name = "MO_DrawGame-Animate", address = 0x03970A, char = "MO", kind = "handler", verified = false},
    {name = "MO_Handle_Special_Attempt", address = 0x0397C6, char = "MO", kind = "attempt", verified = false},
    {name = "MO_Needle_Attempt", address = 0x0397D4, char = "MO", kind = "attempt", verified = false},
    {name = "MO_Valkyrie_Attempt", address = 0x0397E2, char = "MO", kind = "attempt", verified = false},
    {name = "MO_Shower_Attempt", address = 0x0397F0, char = "MO", kind = "attempt", verified = false},
    {name = "MO_Darkness_Attempt", address = 0x0397FE, char = "MO", kind = "attempt", verified = false},
    {name = "MO_ShadowBlade_Attempt", address = 0x03980C, char = "MO", kind = "attempt", verified = false},
    {name = "MO_SoulFist_Attempt", address = 0x03981A, char = "MO", kind = "attempt", verified = false},
    {name = "MO_SPCL_SoulFist_Air_Attempt", address = 0x039828, char = "MO", kind = "attempt", verified = false},
    {name = "MO_V-Dash_Attempt", address = 0x039836, char = "MO", kind = "attempt", verified = false},
    {name = "MO_Taunt_Attempt", address = 0x039844, char = "MO", kind = "attempt", verified = false},
    {name = "MO_SPCL_Taunt", address = 0x03984E, char = "MO", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "MO_SPCL_V-Dash", address = 0x039870, char = "MO", kind = "handler", verified = false},
    {name = "MO_CommaEX_FinishingShower", address = 0x0398B8, char = "MO", kind = "handler", verified = false},  -- Check if F-Shower projectiles are on-screen
    {name = "MO_SPCL_ShadowBlade", address = 0x0398EE, char = "MO", kind = "handler", verified = true, evidence = "verify_move_breakpoints-morrigan.log"},  -- confirm player is in block-stun, 0xFF8558  [verified 2026-08-06]
    {name = "MO_NotBlockState_Branch_DP", address = 0x039904, char = "MO", kind = "table", verified = false},
    {name = "MO_SPCL_SoulFist", address = 0x039920, char = "MO", kind = "handler", verified = true, evidence = "verify_move_breakpoints-morrigan.log"},  -- MO/LI specific - Projectile on-screen check  [verified 2026-08-06]
    {name = "MO_SoulFist_Air", address = 0x039944, char = "MO", kind = "handler", verified = false, result = "ambiguous", evidence = "verify_move_breakpoints-morrigan.log"},  -- MO/LI specific - Projectile on-screen check  [ambiguous 2026-08-06]
    {name = "MO_CommaEX_DarknessIllusion", address = 0x03997E, char = "MO", kind = "handler", verified = false},  -- Check if meter-gauge = 0x00
    {name = "MO_CommaEX_CrypticNeedle", address = 0x0399A4, char = "MO", kind = "handler", verified = false},  -- Check if meter-gauge = 0x00
    {name = "MO_EX_ValkyrieTurn", address = 0x0399D2, char = "MO", kind = "handler", verified = false},  -- Check if meter-gauge = 0x00
    {name = "MO_SPCL_VectorDrain", address = 0x039A12, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarkForce_Execute", address = 0x039A8A, char = "MO", kind = "handler", verified = false},
    {name = "MO_MainThrowRoutine", address = 0x03AFEA, char = "MO", kind = "handler", verified = false},  -- Attack State Indicator (Stand, Crouch, Jet, Etc.)
    {name = "MO_MatchIntro", address = 0x03B3E2, char = "MO", kind = "handler", verified = false},
    {name = "MO_Slapchop_Deathblow", address = 0x073302, char = "MO", kind = "handler", verified = false},
    {name = "MO_Close-ST.LP", address = 0x09F3B0, char = "MO", kind = "handler", verified = false},
    {name = "MO_FAR-ST.LP", address = 0x09F3D0, char = "MO", kind = "handler", verified = false},
    {name = "MO_Close-ST.MP", address = 0x09F3F0, char = "MO", kind = "handler", verified = false},
    {name = "MO_FAR-ST.MP", address = 0x09F410, char = "MO", kind = "handler", verified = false},
    {name = "MO_CLOSE-ST.HP", address = 0x09F450, char = "MO", kind = "handler", verified = false},
    {name = "MO_FAR-ST.HP", address = 0x09F470, char = "MO", kind = "handler", verified = false},
    {name = "MO_CLOSE-ST.LK", address = 0x09F490, char = "MO", kind = "handler", verified = false},
    {name = "MO_FAR-ST.LK", address = 0x09F4B0, char = "MO", kind = "handler", verified = false},
    {name = "MO_CLOSE-ST.MK", address = 0x09F4D0, char = "MO", kind = "handler", verified = false},
    {name = "MO_FAR-ST.MK", address = 0x09F4F0, char = "MO", kind = "handler", verified = false},
    {name = "MO_CLOSE-ST.HK", address = 0x09F510, char = "MO", kind = "handler", verified = false},
    {name = "MO_CLOSE-ST.HK", address = 0x09F530, char = "MO", kind = "handler", verified = false},
    {name = "MO_Close-ST.HK2", address = 0x09F550, char = "MO", kind = "handler", verified = false},
    {name = "MO_Close-ST.HK3", address = 0x09F570, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air", address = 0x09F590, char = "MO", kind = "handler", verified = false},
    {name = "MO_FAR-ST.HK", address = 0x09F5B0, char = "MO", kind = "handler", verified = false},
    {name = "MO_CR.LP", address = 0x09F5D0, char = "MO", kind = "handler", verified = false},
    {name = "MO_CR.LP1", address = 0x09F5F0, char = "MO", kind = "handler", verified = false},
    {name = "MO_CR.MP", address = 0x09F610, char = "MO", kind = "handler", verified = false},
    {name = "MO_CR.HP", address = 0x09F630, char = "MO", kind = "handler", verified = false},
    {name = "MO_CR.LK", address = 0x09F650, char = "MO", kind = "handler", verified = false},
    {name = "MO_CR.MK", address = 0x09F670, char = "MO", kind = "handler", verified = false},
    {name = "MO_CR.HK", address = 0x09F690, char = "MO", kind = "handler", verified = false},
    {name = "MO_D.LP", address = 0x09F6B0, char = "MO", kind = "handler", verified = false},
    {name = "MO_D.MP", address = 0x09F6D0, char = "MO", kind = "handler", verified = false},
    {name = "MO_D.HP", address = 0x09F6F0, char = "MO", kind = "handler", verified = false},
    {name = "MO_D.LK", address = 0x09F710, char = "MO", kind = "handler", verified = false},
    {name = "MO_D.MK", address = 0x09F730, char = "MO", kind = "handler", verified = false},
    {name = "MO_D.HK", address = 0x09F750, char = "MO", kind = "handler", verified = false},
    {name = "MO_LP-ShadowBlade", address = 0x09F830, char = "MO", kind = "handler", verified = false},
    {name = "MO_LP-ShadowBlade", address = 0x09F850, char = "MO", kind = "handler", verified = false},
    {name = "MO_LP-ShadowBlade", address = 0x09F870, char = "MO", kind = "handler", verified = false},
    {name = "MO_MP-ShadowBlade", address = 0x09F890, char = "MO", kind = "handler", verified = false},
    {name = "MO_MP-ShadowBlade", address = 0x09F8B0, char = "MO", kind = "handler", verified = false},
    {name = "MO_MP-ShadowBlade", address = 0x09F8D0, char = "MO", kind = "handler", verified = false},
    {name = "MO_HP-ShadowBlade", address = 0x09F8F0, char = "MO", kind = "handler", verified = false},
    {name = "MO_HP-ShadowBlade", address = 0x09F910, char = "MO", kind = "handler", verified = false},
    {name = "MO_HP-ShadowBlade", address = 0x09F930, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade", address = 0x09F950, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade2", address = 0x09F970, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade3", address = 0x09F990, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade4", address = 0x09F9B0, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade5", address = 0x09F9D0, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade6", address = 0x09F9F0, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade7", address = 0x09FA10, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-ShadowBlade8", address = 0x09FA30, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion", address = 0x09FA50, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion2", address = 0x09FA70, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion3", address = 0x09FA90, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion4", address = 0x09FAB0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion5", address = 0x09FAD0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion6", address = 0x09FAF0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion7", address = 0x09FB10, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion8", address = 0x09FB30, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion9", address = 0x09FB50, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion10", address = 0x09FB70, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion11", address = 0x09FB90, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion12", address = 0x09FBB0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion13", address = 0x09FBD0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion14", address = 0x09FBF0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air2", address = 0x09FC10, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air3", address = 0x09FC30, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air4", address = 0x09FC50, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air5", address = 0x09FC70, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air6", address = 0x09FC90, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air7", address = 0x09FCB0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air8", address = 0x09FCD0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air9", address = 0x09FCF0, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air10", address = 0x09FD10, char = "MO", kind = "handler", verified = false},
    {name = "MO_DarknessIllusion-Air11", address = 0x09FD30, char = "MO", kind = "handler", verified = false},
    {name = "MO_P-Throw", address = 0x09FD50, char = "MO", kind = "handler", verified = false},
    {name = "MO_Pursuit", address = 0x09FD70, char = "MO", kind = "handler", verified = false},
    {name = "MO_Pursuit2", address = 0x09FD90, char = "MO", kind = "handler", verified = false},
    {name = "MO_ValkyrieTurn", address = 0x09FDB0, char = "MO", kind = "handler", verified = false},
    {name = "MO_ValkyrieTurn2", address = 0x09FDD0, char = "MO", kind = "handler", verified = false},
    {name = "MO_ValkyrieTurn3", address = 0x09FDF0, char = "MO", kind = "handler", verified = false},
    {name = "MO_ValkyrieTurn4", address = 0x09FE10, char = "MO", kind = "handler", verified = false},
    {name = "MO_Air-Throw", address = 0x09FE30, char = "MO", kind = "handler", verified = false},
    {name = "MO_CrypticNeedle2", address = 0x09FE50, char = "MO", kind = "handler", verified = false},
    {name = "MO_VectorDrain", address = 0x09FE70, char = "MO", kind = "handler", verified = false},
    {name = "MO_VectorDrain", address = 0x09FEF0, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-Pursuit", address = 0x09FF10, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-Pursuit2", address = 0x09FF30, char = "MO", kind = "handler", verified = false},
    {name = "MO_K-Throw", address = 0x09FFD0, char = "MO", kind = "handler", verified = false},
    {name = "MO_FAR-ST.HK", address = 0x09FFF0, char = "MO", kind = "handler", verified = false},
    {name = "MO_SoulFist", address = 0x0B5786, char = "MO", kind = "handler", verified = false},
    {name = "MO_SoulFist-Air", address = 0x0B57A6, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-SoulFist", address = 0x0B57C6, char = "MO", kind = "handler", verified = false},
    {name = "MO_ES-SoulFist-Air", address = 0x0B57E6, char = "MO", kind = "handler", verified = false},
    {name = "MO_FinishingShower", address = 0x0B5806, char = "MO", kind = "handler", verified = false},
    {name = "MO_CrypticNeedle", address = 0x0B5826, char = "MO", kind = "handler", verified = false},
    {name = "MO_Walk_Speed_Unused", address = 0x0BD922, char = "MO", kind = "handler", verified = false},  -- EX-Morrigan
    {name = "MO_anim_table", address = 0x178F1C, char = "MO", kind = "anim_table", verified = false},
    {name = "OB_Handle_Special_Attempt", address = 0x0534E8, char = "OB", kind = "attempt", verified = false},  -- Player holds attack button = 1 is LP
    {name = "OB_CommaNage_Attempt", address = 0x053506, char = "OB", kind = "attempt", verified = false},
    {name = "OB_Bricks_Check", address = 0x053514, char = "OB", kind = "handler", verified = false},
    {name = "OB_KimenKudaki-HandGrab_Attempt", address = 0x053522, char = "OB", kind = "attempt", verified = false},
    {name = "OB_KienZan-Uppercut_Attempt", address = 0x053530, char = "OB", kind = "attempt", verified = false},
    {name = "OB_IaiGiri-High_Attempt", address = 0x05353E, char = "OB", kind = "attempt", verified = false},
    {name = "OB_IaiGiri-Low_Attempt", address = 0x05354C, char = "OB", kind = "attempt", verified = false},
    {name = "OB_OniNaburi-TigerKnee_Attempt", address = 0x05355A, char = "OB", kind = "attempt", verified = false},
    {name = "OB_NuKienZan_Attempt", address = 0x053568, char = "OB", kind = "attempt", verified = false},
    {name = "OB_KibiTsukane-SpookyGhost_Attempt", address = 0x053576, char = "OB", kind = "attempt", verified = false},
    {name = "OB_SlapChop_Attempt", address = 0x053584, char = "OB", kind = "attempt", verified = false},
    {name = "OB_Taunt_Attempt", address = 0x053592, char = "OB", kind = "attempt", verified = false},
    {name = "OB_SPCL_KibiTsukane-SpookyGhost", address = 0x05359E, char = "OB", kind = "handler", verified = false},
    {name = "OB_SPCL_NuKienZan", address = 0x0535B8, char = "OB", kind = "handler", verified = false},
    {name = "OB_OniNaburi-TigerKnee", address = 0x0535D2, char = "OB", kind = "handler", verified = false},
    {name = "OB_SPCL_KienZan_Routes", address = 0x0535EC, char = "OB", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "OB_SPCL_KienZan-GuarCan", address = 0x053608, char = "OB", kind = "handler", verified = false},
    {name = "OB_SPCL_KienZan", address = 0x053618, char = "OB", kind = "handler", verified = false},
    {name = "OB_SPCL_IaiGiri-High", address = 0x053624, char = "OB", kind = "handler", verified = false},
    {name = "OB_SPCL_IaiGiri-Low", address = 0x053646, char = "OB", kind = "handler", verified = false},
    {name = "OB_CommeNage", address = 0x053680, char = "OB", kind = "handler", verified = false},
    {name = "OB_EX_KimenKudaki-Hand-Grab", address = 0x0536B8, char = "OB", kind = "handler", verified = false},
    {name = "OB_EX_EnmaIshi-Bricks", address = 0x0536D4, char = "OB", kind = "handler", verified = false},  -- Projectile Counter
    {name = "OB_EX_SlapChop", address = 0x0536FC, char = "OB", kind = "handler", verified = false},  -- Toy-Touch, SlapChop & Pursuit Restriction Timer, 0xFF858A
    {name = "OB_KibiTsukane-SpookyGhost", address = 0x053798, char = "OB", kind = "handler", verified = false},  -- move byte to 0xFF8506, special move allocation
    {name = "OB_SPCL_Taunt", address = 0x0537AE, char = "OB", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "OB_Intro-Bishamon", address = 0x053CF6, char = "OB", kind = "handler", verified = false},
    {name = "OB_DrawGame-Animation#1", address = 0x054320, char = "OB", kind = "handler", verified = false},
    {name = "OB_DrawGame-Animation#2", address = 0x054330, char = "OB", kind = "handler", verified = false},
    {name = "OB_Unknown_Chance-Table", address = 0x05677C, char = "OB", kind = "chance_table", verified = false},
    {name = "OB_Intro", address = 0x1C62E0, char = "OB", kind = "handler", verified = false},
    {name = "OB_Intro", address = 0x1C6340, char = "OB", kind = "handler", verified = false},
    {name = "OB_Intro", address = 0x1C63A0, char = "OB", kind = "handler", verified = false},
    {name = "QB_Handle_Special_Attempt", address = 0x0491F8, char = "QB", kind = "attempt", verified = false},
    {name = "QB_Delta-A_Attempt", address = 0x049206, char = "QB", kind = "attempt", verified = false},
    {name = "QB_C>R_Attempt", address = 0x049214, char = "QB", kind = "attempt", verified = false},
    {name = "QB_+B_Attempt", address = 0x049222, char = "QB", kind = "attempt", verified = false},
    {name = "QB_CommeNage_Attempt", address = 0x049230, char = "QB", kind = "attempt", verified = false},
    {name = "QB_R.M.-GC_Attempt", address = 0x04923E, char = "QB", kind = "attempt", verified = false},
    {name = "QB_SxP-Lightninglegs_Attempt", address = 0x04924C, char = "QB", kind = "attempt", verified = false},
    {name = "QB_Taunt_Attempt", address = 0x04925A, char = "QB", kind = "attempt", verified = false},
    {name = "QB_SPCL_Delta-A", address = 0x049266, char = "QB", kind = "handler", verified = false},
    {name = "QB_SPCL_SxP-LightningLegs", address = 0x049280, char = "QB", kind = "handler", verified = false},
    {name = "QB_SPCL_OM-CommaNage", address = 0x0492AC, char = "QB", kind = "handler", verified = false},
    {name = "QB_SPCL_C>R", address = 0x0492EC, char = "QB", kind = "handler", verified = false},
    {name = "QB_EX_QJ", address = 0x049308, char = "QB", kind = "handler", verified = false},  -- Projectile Counter
    {name = "QB_EX_+B", address = 0x049330, char = "QB", kind = "handler", verified = false},  -- Check if a projectile is on-screen, 0xFF8549
    {name = "QB_Taunt", address = 0x049360, char = "QB", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "QB_SPCL_R.M._G.C.", address = 0x049382, char = "QB", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "QB_DarkForce_Execute", address = 0x0493A8, char = "QB", kind = "handler", verified = false},
    {name = "QB_+B", address = 0x04A3A8, char = "QB", kind = "handler", verified = false},
    {name = "QB_Win-Pose_Chance-Table", address = 0x04A876, char = "QB", kind = "chance_table", verified = false},
    {name = "QB_Walk_Speed_Unused", address = 0x0BD95A, char = "QB", kind = "handler", verified = false},  -- EX-Q-Bee
    {name = "QB_anim_table", address = 0x1FC7CE, char = "QB", kind = "anim_table", verified = false},
    {name = "SA_Ait-Throw", address = 0x046270, char = "SA", kind = "handler", verified = false},
    {name = "SA_Air-Throw", address = 0x0462C8, char = "SA", kind = "handler", verified = false},
    {name = "SA_Win-Pose_Chance-Table", address = 0x0467AE, char = "SA", kind = "chance_table", verified = false},
    {name = "SA_Handle_Special_Attempt", address = 0x046CB2, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigSwing_Attempt", address = 0x046CC0, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigTyphoon-Foot_Attempt", address = 0x046CCE, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigBlow-Punch_Attempt", address = 0x046CDC, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigFreezer_Attempt", address = 0x046CEA, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigPuddle_Attempt", address = 0x046CF8, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigBrunch_Attempt", address = 0x046D06, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigBanana_Attempt", address = 0x046D14, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigBreath_Attempt", address = 0x046D22, char = "SA", kind = "attempt", verified = false},
    {name = "SA_BigTowers_Attempt", address = 0x046D30, char = "SA", kind = "attempt", verified = false},
    {name = "SA_Taunt_Attempt", address = 0x046D3E, char = "SA", kind = "attempt", verified = false},
    {name = "SA_SPCL_BigBreath", address = 0x046D4A, char = "SA", kind = "handler", verified = false},
    {name = "SA_EX_BigBanana", address = 0x046D64, char = "SA", kind = "handler", verified = false},  -- Check if meter-gauge = 0x00
    {name = "SA_SPCL_BigBlow", address = 0x046D86, char = "SA", kind = "handler", verified = false},
    {name = "SA_SPCL_BigTowers", address = 0x046DA2, char = "SA", kind = "handler", verified = false},  -- Projectile Counter
    {name = "SA_SPCL_BigTyphoon-Foot", address = 0x046DC4, char = "SA", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "SA_EX_BigFreezer", address = 0x046DFA, char = "SA", kind = "handler", verified = false},
    {name = "SA_SPCL_BigSwing", address = 0x046E16, char = "SA", kind = "handler", verified = false},
    {name = "SA_SPCL_BigSledge", address = 0x046E32, char = "SA", kind = "handler", verified = false},
    {name = "SA_SPCL_BigBrunch", address = 0x046E4E, char = "SA", kind = "handler", verified = false},
    {name = "SA_EX_BigPuddle", address = 0x046E6A, char = "SA", kind = "handler", verified = false},
    {name = "SA_SPCL_Taunt", address = 0x046E86, char = "SA", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "SA_DarkForce_Execute", address = 0x047E60, char = "SA", kind = "handler", verified = false},
    {name = "SA-DF2Penguins", address = 0x048002, char = "SA", kind = "handler", verified = false},  -- Dark-Force Type-2
    {name = "SA_Unique-DrawGame", address = 0x048FF6, char = "SA", kind = "handler", verified = false},  -- Opponent Character ID = Sasquatch
    {name = "SA_Walk_Speed_Unused", address = 0x0BD94A, char = "SA", kind = "handler", verified = false},  -- EX-Sasquatch
    {name = "SA_anim_table", address = 0x1EC0B0, char = "SA", kind = "anim_table", verified = false},
    {name = "VI_Air-Throw", address = 0x033D56, char = "VI", kind = "handler", verified = false},  -- Special Move Strength Allocation
    {name = "VI_Handle_Special_Attempt", address = 0x034462, char = "VI", kind = "attempt", verified = false},
    {name = "VI_MegaSpike360P_Attempt", address = 0x034470, char = "VI", kind = "attempt", verified = false},
    {name = "VI_GigaBurn-Knee_Attempt", address = 0x03447E, char = "VI", kind = "attempt", verified = false},
    {name = "VI_GyroCrush-Lariat_Attempt", address = 0x03448C, char = "VI", kind = "attempt", verified = false},
    {name = "VI_MegaShock-Throw_Attempt", address = 0x03449A, char = "VI", kind = "attempt", verified = false},
    {name = "VI_MegaForehead-ChargeP_Attempt", address = 0x0344A8, char = "VI", kind = "attempt", verified = false},
    {name = "VI_MegaStake-ChargeP_Attempt", address = 0x0344B6, char = "VI", kind = "attempt", verified = false},
    {name = "VI_ThunderBreak_Attempt", address = 0x0344C4, char = "VI", kind = "attempt", verified = false},
    {name = "VI_MinimumStep_Attempt", address = 0x0344D2, char = "VI", kind = "attempt", verified = false},
    {name = "VI_Taunt_Attempt", address = 0x0344DC, char = "VI", kind = "attempt", verified = false},
    {name = "VI_SPCL_GyroCrush-Lariat", address = 0x0344E8, char = "VI", kind = "handler", verified = false},
    {name = "VI_SPCL_GigaBurn-Knee", address = 0x034502, char = "VI", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "VI_SPCL_MegaShock-Throw", address = 0x034538, char = "VI", kind = "handler", verified = false},
    {name = "VI_SPCL_360P", address = 0x034552, char = "VI", kind = "handler", verified = false},
    {name = "VI_EX_ThunderBreak", address = 0x03456C, char = "VI", kind = "handler", verified = false},  -- Check if a projectile is on-screen
    {name = "VI_SPCL_MegaForehead", address = 0x034590, char = "VI", kind = "handler", verified = false},
    {name = "VI_SPCL_MegaStake", address = 0x0345AC, char = "VI", kind = "handler", verified = false},
    {name = "VI_SPCL_MinimumStep", address = 0x0345C8, char = "VI", kind = "handler", verified = false},  -- Player holds a direction = 2 is back
    {name = "VI_SPCL_Taunt", address = 0x0345EC, char = "VI", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "VI_EX_720", address = 0x034612, char = "VI", kind = "handler", verified = false},
    {name = "VI_SPCL_GigaHammer-NightWarriors", address = 0x03462E, char = "VI", kind = "handler", verified = false},
    {name = "VI_SPCL_GigaBuster-NightWarriors", address = 0x03464A, char = "VI", kind = "handler", verified = false},
    {name = "VI_Intro-Chance-Table", address = 0x035B0C, char = "VI", kind = "chance_table", verified = false},
    {name = "VI_Win_Pose", address = 0x035C86, char = "VI", kind = "handler", verified = false},
    {name = "VI_Win-Pose_ChanceTable", address = 0x035D0C, char = "VI", kind = "chance_table", verified = false},
    {name = "VI_DarkForce_Execute", address = 0x035FBC, char = "VI", kind = "handler", verified = false},
    {name = "VI_Slapchop_Deathblow", address = 0x0360D6, char = "VI", kind = "handler", verified = false},
    {name = "VI_Walk_Speed_Unused", address = 0x0BD912, char = "VI", kind = "handler", verified = false},  -- EX-Victor
    {name = "VI_Slapchop_Deathblow", address = 0x0BF708, char = "VI", kind = "handler", verified = false},
    {name = "VI_anim_table", address = 0x150910, char = "VI", kind = "anim_table", verified = false},
    {name = "ZA_SPCL_Pursuit", address = 0x0367E8, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_Handle_Special_Attempt", address = 0x0368AA, char = "ZA", kind = "attempt", verified = false},
    {name = "ZA_DeathVoltage_Check", address = 0x0368B8, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_DeathPhrase-GC_Attempt", address = 0x0368C6, char = "ZA", kind = "attempt", verified = false},
    {name = "ZA_HellGate_Check", address = 0x0368D4, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_CommaNage_Attempt", address = 0x0368E2, char = "ZA", kind = "attempt", verified = false},
    {name = "ZA_DeathHurricane_Attempt", address = 0x0368F0, char = "ZA", kind = "attempt", verified = false},
    {name = "ZA_EvilScream_Attempt", address = 0x0368FE, char = "ZA", kind = "attempt", verified = false},
    {name = "ZA_SkullSting_Attempt", address = 0x03690C, char = "ZA", kind = "attempt", verified = false},
    {name = "ZA_Taunt_Attempt", address = 0x03691A, char = "ZA", kind = "attempt", verified = false},
    {name = "ZA_SPCL_SkullSting", address = 0x036926, char = "ZA", kind = "handler", verified = false},  -- check if player is in an air-state, 0xFF8438 = 0x01
    {name = "ZA_SPCL_DeathHurricane", address = 0x036960, char = "ZA", kind = "handler", verified = false},  -- check if player is in an air-state, 0xFF8438 = 0x01
    {name = "ZA_EX_DeathVoltage", address = 0x03699E, char = "ZA", kind = "handler", verified = false},  -- check if player is in an air-state, 0xFF8438 = 0x01
    {name = "ZA_SPCL_SkullPunish-CommaNage", address = 0x0369E0, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_EX_EvilScream", address = 0x036A18, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_EX_HellDunk", address = 0x036A34, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_EX_HellGate", address = 0x036A50, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_SPCL_DeathPhrase-GC", address = 0x036A6E, char = "ZA", kind = "handler", verified = false},  -- confirm player is in block-stun, 0xFF8558
    {name = "ZA_SPCL_Taunt", address = 0x036A94, char = "ZA", kind = "handler", verified = false},  -- check if remaining-taunts, 0xFF8579 = 0x00
    {name = "ZA_Taunt_Chance-Table", address = 0x037F12, char = "ZA", kind = "chance_table", verified = false},
    {name = "ZA_Intros_Check", address = 0x03810E, char = "ZA", kind = "handler", verified = false},  -- Opponent Character ID = Bulleta
    {name = "ZA_Win_Pose", address = 0x038164, char = "ZA", kind = "handler", verified = false},  -- Win Pose Value
    {name = "ZA_Win-Pose_Chance-Table", address = 0x0382B4, char = "ZA", kind = "chance_table", verified = false},
    {name = "ZA_Win-Pose-Afro_Chance-Table", address = 0x0382C4, char = "ZA", kind = "chance_table", verified = false},
    {name = "ZA_DarkForce_Execute", address = 0x038538, char = "ZA", kind = "handler", verified = false},
    {name = "ZA_DF-Afro_Chance_Table", address = 0x038578, char = "ZA", kind = "chance_table", verified = false},
    {name = "ZA_Walk_Speed_Unused", address = 0x0BD91A, char = "ZA", kind = "handler", verified = false},  -- EX-Zabel
    {name = "ZA_anim_table", address = 0x1643B6, char = "ZA", kind = "anim_table", verified = false},
  },
}
