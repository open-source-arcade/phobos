-- Synthetic SEED fixture (hand-authored) demonstrating the replay pattern.
-- Real fixtures are captured in-emulator via state-capture.lua (hotkey 2),
-- which writes scripts/tests/fixtures/capture.lua in this same shape.
--
-- A short P1 dash that transitions into an attack.
return {
  { frame = 1, p1_is_dashing = false, p1_is_attacking = false, p1_in_air = false },
  { frame = 2, p1_is_dashing = true,  p1_is_attacking = false, p1_in_air = false },
  { frame = 3, p1_is_dashing = true,  p1_is_attacking = false, p1_in_air = false },
  { frame = 4, p1_is_dashing = true,  p1_is_attacking = true,  p1_in_air = false },
  { frame = 5, p1_is_dashing = false, p1_is_attacking = true,  p1_in_air = false },
  { frame = 6, p1_is_dashing = false, p1_is_attacking = false, p1_in_air = false },
}
