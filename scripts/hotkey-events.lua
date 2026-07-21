--[[
  Shared hotkey-edge detection, replacing two independently hand-rolled
  copies of the same pattern: controller.lua's handle_hotkeys
  (P1 Coin/Volume Down/Volume Up via joypad.getup()) and stage-select.lua's
  own P1 Coin watch -- the exact same edge condition, separately
  reimplemented.

  joypad.getup() reports a key as *not present* (nil) the frame it's
  released, and false the frame before that -- so "was up last frame
  (false), isn't in the table this frame (nil)" is the release edge
  both files react to. Reproduced exactly via HotkeyEvents.watchJoypadKey.

  (macro.lua also had a third copy, for emulators without
  input.registerhotkey -- removed outright rather than migrated here,
  since hooks/hotkeys.lua calls input.registerhotkey unconditionally at
  boot, meaning that whole fallback path is dead code on this FBNeo
  build. See macro.lua's history for what was removed.)
]]

local RxDelta = require './scripts/rx-delta'

local joypad_producer = Rx.ReplaySubject.create(100)
local joypad_deltas = {}

local HotkeyEvents = {}

-- Called once per frame from hooks/register-before.lua.
function HotkeyEvents.push()
	joypad_producer(joypad.getup())
end

-- Returns a delta subject for a fixed joypad key name (e.g. "P1 Coin").
-- Subscriber should check delta.current == nil and delta.previous == false.
function HotkeyEvents.watchJoypadKey(key_name)
	if not joypad_deltas[key_name] then
		joypad_deltas[key_name] = RxDelta.pluckDeltaSubject(joypad_producer, key_name)
	end
	return joypad_deltas[key_name]
end

return HotkeyEvents
