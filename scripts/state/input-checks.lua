--[[
  VSAV's motion recognisers, generated from the Ghidra annotations.
  DO NOT HAND-EDIT -- regenerate with:

      tools/anim_names_from_rom.py --write-inputs

  48 entries spanning 0x029DC2..0x02A606.
  MOST sit 8 bytes apart in one run, which is what a dispatch table looks
  like -- but not all: the observed gaps are [8, 10, 22, 30, 1710], so a few entries
  sit well away from the main run and should not be assumed to be part of the
  same table. Reported rather than smoothed over.

  Hook these with memory.registerexec to learn which motion the game itself
  recognised, rather than inferring it from which buttons were held. That is
  the difference between "HP was down while 5HP played" (which can be
  coincidence) and "the game matched this motion".

  UNVERIFIED. These are annotation labels; no hook here has been observed
  firing. Treat a hit as evidence, not proof, exactly like the animation
  labels in anim-names.lua.
]]

local InputChecks = {}

InputChecks.ENTRIES = {
  { addr = 0x029DC2, motion = "P-Vic-DF", label = "INPUT_P-Vic-DF_Check" },
  { addr = 0x029DCA, motion = "236+P", label = "INPUT_236+P_Check" },
  { addr = 0x029DD2, motion = "236+K", label = "INPUT_236+K_Check" },
  { addr = 0x029DDA, motion = "214+P", label = "INPUT_214+P_Check" },
  { addr = 0x029DE2, motion = "214+K", label = "INPUT_214+K_Check" },
  { addr = 0x029DEA, motion = "623+P", label = "INPUT_623+P_Check" },
  { addr = 0x029DF2, motion = "623+K", label = "INPUT_623+K_Check" },
  { addr = 0x029DFA, motion = "263+PP", label = "INPUT_263+PP_Check" },
  { addr = 0x029E02, motion = "263+KK", label = "INPUT_263+KK_Check" },
  { addr = 0x029E0A, motion = "632+P", label = "INPUT_632+P_Check" },
  { addr = 0x029E12, motion = "632+K", label = "INPUT_632+K_Check" },
  { addr = 0x029E1A, motion = "2369+P", label = "INPUT_2369+P_Check" },
  { addr = 0x029E22, motion = "4123+P", label = "INPUT_4123+P_Check" },
  { addr = 0x029E2A, motion = "4123+K", label = "INPUT_4123+K_Check" },
  { addr = 0x029E32, motion = "6324+P", label = "INPUT_6324+P_Check" },
  { addr = 0x029E3A, motion = "6324+K", label = "INPUT_6324+K_Check" },
  { addr = 0x029E42, motion = "63214+K", label = "INPUT_63214+K_Check" },
  { addr = 0x029E4A, motion = "28", label = "INPUT_28_Check" },
  { addr = 0x029E52, motion = "22+P", label = "INPUT_22+P_Check" },
  { addr = 0x029E5A, motion = "22+KK", label = "INPUT_22+KK_Check" },
  { addr = 0x029E62, motion = "22+P/K", label = "INPUT_22+P/K_Check" },
  { addr = 0x029E6A, motion = "LP-MP-Towards-MK-MK", label = "INPUT_LP-MP-Towards-MK-MK_Check" },
  { addr = 0x029E72, motion = "LP-MP-Towards-LK-MK", label = "INPUT_LP-MP-Towards-LK-MK_Check" },
  { addr = 0x029E7A, motion = "LP-LP-Towards-LK-HP", label = "INPUT_LP-LP-Towards-LK-HP_Attempt" },
  { addr = 0x029E82, motion = "MP-LP-Away-LK-MK", label = "INPUT_MP-LP-Away-LK-MK_Check" },
  { addr = 0x029E8A, motion = "Towards-HP-MP-LP-Towards", label = "INPUT_Towards-HP-MP-LP-Towards_Check" },
  { addr = 0x029E92, motion = "MK-LP-2-LK-MP-Check", label = "INPUT_MK-LP-2-LK-MP-Check" },
  { addr = 0x029E9A, motion = "HK-MP-2-MK-HP", label = "INPUT_HK-MP-2-MK-HP_Check" },
  { addr = 0x029EA2, motion = "HK-MP-LK-2-LP-MK-HP", label = "INPUT_HK-MP-LK-2-LP-MK-HP_Check" },
  { addr = 0x029EAA, motion = "HK-LP-2-LK-HP", label = "INPUT_HK-LP-2-LK-HP_Check" },
  { addr = 0x029EB2, motion = "LK-HK-MP-MP-Up", label = "INPUT_LK-HK-MP-MP-Up_Check" },
  { addr = 0x029EBA, motion = "41236+Start", label = "INPUT_41236+Start_Check" },
  { addr = 0x029EC2, motion = "360+P", label = "INPUT_360+P_Check" },
  { addr = 0x029ECA, motion = "360+K", label = "INPUT_360+K_Check" },
  { addr = 0x029ED2, motion = "720+K", label = "INPUT_720+K_Check" },
  { addr = 0x029EDA, motion = "Charge28+P", label = "INPUT_Charge28+P_Check" },
  { addr = 0x029EE2, motion = "Charge28+KK", label = "INPUT_Charge28+KK_Check" },
  { addr = 0x029EEA, motion = "Charge46+P", label = "INPUT_Charge46+P_Check" },
  { addr = 0x029EF2, motion = "Charge46+K", label = "INPUT_Charge46+K_Check" },
  { addr = 0x029EFA, motion = "28+K", label = "INPUT_28+K_Check" },
  { addr = 0x029F02, motion = "64+PP", label = "INPUT_64+PP_Check" },
  { addr = 0x029F0A, motion = "46+P", label = "INPUT_46+P_Check" },
  { addr = 0x029F12, motion = "66", label = "INPUT_66_Check" },
  { addr = 0x029F1C, motion = "44", label = "INPUT_44_Check" },
  { addr = 0x029F3A, motion = "P-x5", label = "INPUT_P-x5_Check" },
  { addr = 0x029F42, motion = "K-x5", label = "INPUT_K-x5_Check" },
  { addr = 0x02A5F0, motion = "2+KK", label = "INPUT_2+KK_Check" },
  { addr = 0x02A606, motion = "Taunts", label = "INPUT_Taunts_Check" },
}

function InputChecks.by_motion(motion)
  for _, e in ipairs(InputChecks.ENTRIES) do
    if e.motion == motion then return e end
  end
  return nil
end

return InputChecks
