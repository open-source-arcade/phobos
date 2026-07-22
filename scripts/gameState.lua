local MemoryMap = require './scripts/memory-map'

local p1_char_active_addr = MemoryMap.CharSelect.P1_CHAR_ACTIVE
local p2_char_active_addr = MemoryMap.CharSelect.P2_CHAR_ACTIVE

local p1_charselect_timer_adr = MemoryMap.CharSelect.P1_TIMER
local p2_charselect_timer_adr = MemoryMap.CharSelect.P2_TIMER

local function match_begun()

    local p1_char_active = memory.readbyte(p1_char_active_addr)
    local p2_char_active = memory.readbyte(p2_char_active_addr)

    return p1_char_active == 1 and p2_char_active == 1 

end

local function get_game_state()
    return {
        match_begun = match_begun(),
        cur_frame   = emu.framecount(),
        prev_frame = emu.framecount() - 1
    }
end
local debounceStarted = nil
local function debounce(func, debounceTime)
  if debounceStarted == nil then 
    debounceStarted = globals.state.current_frame
    func()
    return
  end
  if debounceStarted + debounceTime <  globals.state.current_frame then
    debounceStarted = globals.state.current_frame
    func()
    return
  end
end
local p1_char_palette = 0x00
local gameStateModule = {
    ["registerBefore"] = function()
        globals.state.game_state = get_game_state()
    end
}
return gameStateModule