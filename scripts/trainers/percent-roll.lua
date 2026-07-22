-- Shared frequency roll for the "PERCENT_5" setting shape
-- (S.menu.choices.PERCENT_5: "None"/"25%"/"50%"/"75%"/"100%") -- gc_freq
-- (guardCancel.lua's shouldGC) and p2_block_chance (autoguard.lua's
-- get_block_chance) were near-verbatim duplicates of this exact roll
-- before this refactor.
--
-- Note: the real roll chances below (35/50/65) don't match the displayed
-- labels (25/50/75) -- a pre-existing label/behavior mismatch, confirmed
-- in both original functions, preserved as-is since changing either the
-- label or the probability is a product decision, not this refactor's.
local FREQUENCY_PERCENT = {
  [0x1] = 0,
  [0x2] = 35,
  [0x3] = 50,
  [0x4] = 65,
  [0x5] = 100,
}

local function roll(setting_value)
  local pct = FREQUENCY_PERCENT[setting_value]
  if pct == nil then return false end
  if pct >= 100 then return true end
  return 100 * math.random() < pct
end

return {
  roll = roll,
}
