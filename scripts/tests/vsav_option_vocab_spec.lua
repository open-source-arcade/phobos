--[[
  Guards scripts/state/vsav-option-vocab.lua (extracted verbatim from
  dummyState.lua -- see scripts/ARCHITECTURE.md, extraction step 3).
]]

local H = require("harness")
local eq = H.assert.eq

local OptionVocab = require("./scripts/state/vsav-option-vocab")

local function install_stub(options)
	globals = { config = { options = options } }
end

H.test("get_gc_button: maps a known code, defaults unknowns to 'none'", function()
	install_stub({ gc_button = 0x3 })
	eq(OptionVocab.get_gc_button(), "LK")
	install_stub({ gc_button = 0x99 })
	eq(OptionVocab.get_gc_button(), "none")
end)

H.test("get_guard_action: maps a known code (no default -- can return nil)", function()
	install_stub({ guard_action = 0x2 })
	eq(OptionVocab.get_guard_action(), "gc")
end)

H.test("get_pb_type/get_pb_type_rec: share PB_TYPE_NAMES, independent config keys", function()
	install_stub({ pb_type = 0x3, pb_type_rec = 0x7 })
	eq(OptionVocab.get_pb_type(), "medium")
	eq(OptionVocab.get_pb_type_rec(), "random")
end)

H.test("get_counter_attack_button/get_counter_attack_stick: map known codes", function()
	install_stub({ counter_attack_button = 0x6, counter_attack_stick = 0xD })
	eq(OptionVocab.get_counter_attack_button(), "HP")
	eq(OptionVocab.get_counter_attack_stick(), "360")
end)

H.test("get_recording_slot: maps a known slot code, defaults unknowns to 'none'", function()
	install_stub({ recording_slot = 0x3 })
	eq(OptionVocab.get_recording_slot(), "slot_2.mis")
end)

H.test("get_p1_reversal_strength/get_p2_reversal_strength: share REVERSAL_STRENGTH_VALUES, independent config keys", function()
	install_stub({ p1_reversal_strength = 1, p2_reversal_strength = 4 })
	eq(OptionVocab.get_p1_reversal_strength(), 0x00)
	eq(OptionVocab.get_p2_reversal_strength(), 0x06)
end)
