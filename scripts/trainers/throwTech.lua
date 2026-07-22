local PlayerRoles = require './scripts/state/player-roles'

-- Throw-teching is a dummy-side defensive maneuver (same category as GC/
-- pushblock) -- applies to whichever player is currently the dummy, not
-- hardcoded to P2.
local throwTechModule = {
    ["registerBefore"] = function(cur_keys)
        local dummy_prefix = "p"..PlayerRoles.dummy_num()
        local key_prefix    = "P"..PlayerRoles.dummy_num()

        if globals.state.dummy[dummy_prefix.."_status_1"] == "Be Thrown" and globals.config.options.throw_tech then
            local towards_btn    = globals.state.dummy[dummy_prefix.."_away_btn"]
            cur_keys[towards_btn] = true
            cur_keys[key_prefix.." Medium Punch"] = true
        end
    end
}

return throwTechModule