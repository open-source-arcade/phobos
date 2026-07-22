local PlayerRoles = require './scripts/state/player-roles'

-- Throw-teching is a dummy-side defensive maneuver (same category as GC/
-- pushblock) -- applies to whichever player is currently the dummy, not
-- hardcoded to P2. The p2_throw_tech SETTING NAME itself is left as-is
-- (it's a training_settings.json persistence key -- renaming it would
-- silently drop existing users' saved value), only the logic below is
-- role-aware now.
local throwTechModule = {
    ["registerBefore"] = function(cur_keys)
        local dummy_prefix = "p"..PlayerRoles.dummy_num()
        local key_prefix    = "P"..PlayerRoles.dummy_num()

        if globals.state.dummy[dummy_prefix.."_status_1"] == "Be Thrown" and globals.config.options.p2_throw_tech then
            local towards_btn    = globals.state.dummy[dummy_prefix.."_away_btn"]
            cur_keys[towards_btn] = true
            cur_keys[key_prefix.." Medium Punch"] = true
        end
    end
}

return throwTechModule