local GamePhase = require 'scripts.state.game-phase'

-- match_begun/CSS detection lives in scripts/state/game-phase.lua now, shared
-- with the dev harnesses: the same question ("what phase is the game in") was
-- being answered independently in the trainer and in every harness, so a
-- correction had to be made in several places. The condition here is unchanged
-- -- both CHAR_ACTIVE bytes == 1 -- it just has one home.
local function get_game_state()
    return {
        match_begun = GamePhase.match_begun(),
        on_css      = GamePhase.on_css(),
        phase       = GamePhase.name(),
        cur_frame   = emu.framecount(),
        prev_frame = emu.framecount() - 1
    }
end
local gameStateModule = {
    ["registerBefore"] = function()
        globals.state.game_state = get_game_state()
    end
}
return gameStateModule
