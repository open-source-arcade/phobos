local MemoryMap = require './scripts/memory-map'
local util = require './scripts/utilities'
local S = require './scripts/strings'

local rb, rbs, rw, rws, rd, rds = memory.readbyte, memory.readbytesigned, memory.readword, memory.readwordsigned, memory.readdword, memory.readdwordsigned
local wb, ww, wd = memory.writebyte, memory.writeword, memory.writedword

local timers = {
    p1_pushblock_counter = 0
}

local function hex(val)
    val = string.format("%X",val)
    return val
end

local function drawaxis(x,y,axis)
    gui.line(x+axis,y,x-axis,y,'yellow')
    gui.line(x,y-axis,x,y+axis,'red')
end

--Collision Box function
local function collisionbox(adr,playerx,playery,color,flip)

    local hval = rws(adr + 0x0)
    local vval = rws(adr + 0x2)
    local hrad =  rw(adr + 0x4)
    local vrad =  rw(adr + 0x6)

    local hval	 = playerx + hval * flip
    local vval	 = playery - vval
    local left	 = hval - hrad
    local right	 = hval + hrad
    local top	 = vval - vrad
    local bottom = vval + vrad
    
    --gui.line(playerx,playery,left,bottom) To help ID where the box is if your maths is wrong
    -- gui.box(left,top,right,bottom,color)
    return {
        left = left,
        top = top,
        right = right,
        bottom = bottom
    }

end

-- Box data from Jed's VSAV script
local function getHeadBoxTopXY(adr)

    local CamADR = MemoryMap.System.CAMERA_BASE
    local camx = rw(CamADR + 0x20)
    local camy = rw(CamADR + 0x24)
    local px = rw(adr + MemoryMap.Player.X_POS) - camx
    local py = 244 - rw(adr + MemoryMap.Player.Y_POS) + camy
    local anipnt = rd(adr + 0x1C)
    local boxset = rd(adr + 0x64) + rb(anipnt + 0x09)*4
    local special = rd((rb(adr + MemoryMap.Player.CHAR_ID)*4 + 0xbd57a))
    local charid = rb(adr + MemoryMap.Player.CHAR_ID)
    local p2x = rw(MemoryMap.addr(2, MemoryMap.Player.X_POS)) - camx
    local p2y = 244 - rw(MemoryMap.addr(2, MemoryMap.Player.Y_POS)) + camy

    local p1x = rw(MemoryMap.addr(1, MemoryMap.Player.X_POS)) - camx
    local p1y = 244 - rw(MemoryMap.addr(1, MemoryMap.Player.Y_POS)) + camy

 
    local pflip
    if rb(adr + 0x0B) == 0 then
        pflip = 1
        else
        pflip = -1
        end 
    ------------------------
    ----------Head----------
    ------------------------
    local headpnt = rd(adr + 0x80)
    local head = headpnt + (rb(boxset + 0x00) * 0x08)
    -- gui.box(224,34,383,54,{0x00,0xFF,0xFF,0x40})

    -- gui.text(228,36,"Head Pointer: " .. hex(head))
    -- gui.text(228,44,"XP: " .. hex(rw(head + 0x00)))
    -- gui.text(268,44,"YP: " .. hex(rw(head + 0x02)))
    -- gui.text(308,44,"XR: " .. hex(rw(head + 0x04)))
    -- gui.text(348,44,"YR: " .. hex(rw(head + 0x06)))
    local head_box_coords = collisionbox(head,px,py,{0x00,0xFF,0xFF,0x00},pflip) 
    -- drawaxis(px,py,8)
    -- gui.box()
    return {
        head = head_box_coords,
        base = { x = px, y = py }
    }

end

local function draw_projectile_count_limiter( _ , coords)
    local projectile_count_limiter = memory.readbyte(MemoryMap.System.PROJECTILE_COUNT_LIMITER)
    gui.text(135,50, S.timers.PROJECTILE_ALLOCATION_PREFIX.."0x"..util.to_hex(projectile_count_limiter))
end

local function draw_invuln_timer( player_adr , coords)
    local invuln_timer = memory.readbyte(player_adr + MemoryMap.Player.INVULN_TIMER)
    if invuln_timer ~= 0 then
        gui.rect(coords.base.x - 20, coords.base.y - 100, coords.base.x - 20 + (invuln_timer * 2), coords.base.y - 110, 0x00FF0099,0x00000099)
        gui.text(coords.base.x - 17, coords.base.y - 108, invuln_timer)
        gui.text((coords.base.x - 35), coords.base.y - 108, S.timers.INVULN_LABEL )
    end
end

local function draw_throw_invuln(player_adr, coords)
    local invuln_timer = memory.readbyte(player_adr + MemoryMap.Player.THROW_INVULN_TIMER) 	-- Throw Invulnerability Timer
    if invuln_timer ~= 0 then
        gui.rect(coords.base.x - 20, coords.base.y - 112, coords.base.x - 20 + (invuln_timer * 7), coords.base.y - 122, 0xFFFF0099,0x00000099)
        gui.text(coords.base.x - 17, coords.base.y - 120, invuln_timer)
        gui.text((coords.base.x - 57), coords.base.y - 120, S.timers.THROW_INVULN_LABEL )
    end
end

local function draw_pursuit_timer(player, coords)
  local player_can_pursuit = false --Pursuit Enabled
  if player == 1 then
    player_can_pursuit = globals.state.dummy.p1_can_pursuit
  else
    player_can_pursuit = globals.state.dummy.p2_can_pursuit
  end

  if player_can_pursuit == true and globals.config.options.show_pursuit_indicator == true then
    gui.text(23, 119, S.timers.OPPONENT_OK, "green")
  elseif globals.config.options.show_pursuit_indicator == true then
    gui.text(23, 119, S.timers.OPPONENT_OK, "grey")
  end
end

local function draw_ground_special(player, coords)
  local player_ground_special = false
  if player == 1 then
     player_ground_special = globals.state.dummy.p1_ground_special
  else
     player_ground_special = globals.state.dummy.p2_ground_special
  end

  if player_ground_special == true and globals.config.options.show_pursuit_indicator == true then
    gui.text(23, 111, S.timers.PLAYER_OK, "green")
  elseif globals.config.options.show_pursuit_indicator == true then
    gui.text(23, 111, S.timers.PLAYER_OK, "grey")
  end
end

local function draw_pursuit_OK()
  local player_ground_special = false
  local player_can_pursuit = false

  if globals.ui.controlling_p1 == true then
    player_ground_special = globals.state.dummy.p1_ground_special
    player_can_pursuit = globals.state.dummy.p1_can_pursuit
  else
    player_ground_special = globals.state.dummy.p2_ground_special
    player_can_pursuit = globals.state.dummy.p2_can_pursuit
  end
 
  if player_ground_special == true and player_can_pursuit == true and globals.config.options.show_pursuit_indicator == true
  then
    globals.state.dummy.player_pursuit_ok = true 
    gui.text(23, 127, S.timers.PURSUIT_OK, "green")
  elseif globals.config.options.show_pursuit_indicator == true then
    globals.state.dummy.player_pursuit_ok = false
    gui.text(23, 127, S.timers.PURSUIT_OK, "grey")
  end
  if 
    globals.ui.controlling_p1 == true and 
    globals.stats.p1_last_pursuit_length and 
    globals.stats.p1_last_pursuit_length > 0 and
    globals.config.options.show_pursuit_indicator == true
  then
    gui.text(72,127, globals.stats.p1_last_pursuit_length..S.timers.FRAMES_SUFFIX, "green")
  elseif 
    globals.stats.p2_last_pursuit_length and 
    globals.stats.p2_last_pursuit_length > 0 and
    globals.config.options.show_pursuit_indicator == true
  then
    gui.text(72,27, globals.stats.p2_last_pursuit_length..S.timers.FRAMES_SUFFIX, "green")
  end
  -- print("last 1", globals.stats.p2_last_pursuit_length)
  -- if
  --   globals.ui.controlling_p1 ~= true and 
  --   globals.stats.p2_last_pursuit_length and
  --   globals.stats.p2_last_pursuit_length > 0 
  -- then
  --   gui.text(72,27, globals.stats.p2_last_pursuit_length..S.timers.FRAMES_SUFFIX, "green")
  -- end  
end

local function draw_curse_timer(player_adr, coords)
    local curse_timer = memory.readword(player_adr + MemoryMap.Player.CURSE_TIMER) 	-- Curse Timer
    if curse_timer ~= 0 then
        gui.rect(coords.base.x - 20, coords.base.y - 32, coords.base.x - 20 + (curse_timer * 1), coords.base.y - 42, 0xFF00FF99,0x00000099)
        gui.text(coords.base.x - 17, coords.base.y - 40, curse_timer)
        gui.text((coords.base.x - 55), coords.base.y - 40, S.timers.CURSE_LABEL )
    end
end

local function draw_mash_timer(player_adr, coords)
    local mash_timer = memory.readword(player_adr + MemoryMap.Player.MASH_TIMER) 	-- Mash Timer
    if mash_timer ~= 0 then
        gui.rect(coords.base.x - 20, coords.base.y - 112, coords.base.x - 20 + (mash_timer * 2), coords.base.y - 122, 0x00FFFF99,0x00000099)
        gui.text(coords.base.x - 17, coords.base.y - 120, mash_timer)
        gui.text((coords.base.x - 55), coords.base.y - 120, S.timers.MASH_LABEL )
    end
end

local function draw_push_block_timer(player_adr, coords)
    local push_block_timer = memory.readbyte(player_adr + MemoryMap.Player.TECH_HIT_TIMER) 	-- Pushblock timer
    if push_block_timer ~= 0 then
        gui.rect(coords.base.x - 20, coords.base.y - 112, coords.base.x - 20 + (push_block_timer * 3), coords.base.y - 122, 0xFF00FF99,0x00000099)
        gui.text(coords.base.x - 17, coords.base.y - 120, push_block_timer)
        gui.text((coords.base.x - 35), coords.base.y - 120, S.timers.PB_LABEL )
    end
end

local function draw_push_block_push_back_timer(player_adr, coords)
    local push_block_push_back_timer = memory.readword(player_adr + MemoryMap.Player.PUSH_BLOCK_PUSHBACK_TIMER) 	-- Pushblock pushback timer
    if push_block_push_back_timer ~= 0 then
        gui.rect(coords.base.x - 20, coords.base.y - 112, coords.base.x - 20 + (push_block_push_back_timer * 3), coords.base.y - 122, 0xDDA0DD99,0x00000099)
        gui.text(coords.base.x - 17, coords.base.y - 120, push_block_push_back_timer)
        gui.text((coords.base.x - 65), coords.base.y - 120, S.timers.PB_PUSHBACK_LABEL )
    end
end

local function get_move_strength(move_strength)
    local move_strength_display
    if move_strength == 0 then
        move_strength_display = S.timers.MOVE_STRENGTH_NONE_LIGHT
    elseif move_strength == 1 then 
        move_strength_display = S.timers.MOVE_STRENGTH_MEDIUM
    elseif move_strength == 2 then 
        move_strength_display = S.timers.MOVE_STRENGTH_HEAVY
    elseif move_strength == 3 then 
        move_strength_display = S.timers.MOVE_STRENGTH_ES
    else
        move_strength_display = ""
    end
    return move_strength.." ( "..move_strength_display.." )"
end

local function draw_move_strength_display(player_adr)
    -- NOTE: reads P2_BASE for the var named _p1 and P1_BASE for _p2 -- see
    -- MemoryMap.Player.MOVE_STRENGTH_RECEIVED's comment. Preserved as-is.
    local move_strength_p1 = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.MOVE_STRENGTH_RECEIVED))
    local move_strength_display_p1 = get_move_strength(move_strength_p1)

    local move_strength_p2 = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.MOVE_STRENGTH_RECEIVED))
    local move_strength_display_p2 = get_move_strength(move_strength_p2)

    local push_block_push_back_timer_p1 = memory.readword(MemoryMap.addr(1, MemoryMap.Player.PUSH_BLOCK_PUSHBACK_TIMER))
    local push_block_push_back_timer_p2 = memory.readword(MemoryMap.addr(2, MemoryMap.Player.PUSH_BLOCK_PUSHBACK_TIMER))

    gui.text(50,50,S.timers.P1_LAST_HIT_BY_PREFIX..move_strength_display_p2)
    gui.text(50,58,S.timers.P2_LAST_HIT_BY_PREFIX..move_strength_display_p1)
    gui.text(50,66,S.timers.P1_PUSHBACK_TIMER_PREFIX..push_block_push_back_timer_p1)
    gui.text(50,74,S.timers.P2_PUSHBACK_TIMER_PREFIX..push_block_push_back_timer_p2)
end

local record_tech_hit_results = false

local timerModule = {
  ["guiRegister"] = function()
    local p1_coords = getHeadBoxTopXY(MemoryMap.P1_BASE)
    local p2_coords = getHeadBoxTopXY(MemoryMap.P2_BASE)
    if globals.config.options.show_pb_pushback_timer then
      draw_push_block_push_back_timer( MemoryMap.P1_BASE, p1_coords)
      draw_push_block_push_back_timer( MemoryMap.P2_BASE, p2_coords)
    end
    if globals.config.options.show_move_strength then
      draw_move_strength_display()
    end
    if globals.config.options.show_pb_timer then
      draw_push_block_timer( MemoryMap.P1_BASE, p1_coords)
      draw_push_block_timer( MemoryMap.P2_BASE, p2_coords)
    end
    if globals.config.options.show_curse_timer then
      draw_curse_timer( MemoryMap.P1_BASE, p1_coords)
      draw_curse_timer( MemoryMap.P2_BASE, p2_coords)
    end
    if globals.config.options.show_throw_invuln_timer then
      draw_throw_invuln( MemoryMap.P1_BASE, p1_coords)
      draw_throw_invuln( MemoryMap.P2_BASE, p2_coords)
    end
    if globals.config.options.show_mash_timer then
      draw_mash_timer( MemoryMap.P1_BASE, p1_coords)
      draw_mash_timer( MemoryMap.P2_BASE, p2_coords)
    end
    if globals.config.options.show_invuln_timer then
      draw_invuln_timer( MemoryMap.P1_BASE, p1_coords)
      draw_invuln_timer( MemoryMap.P2_BASE, p2_coords)
    end
    if globals.config.options.show_projectile_count_limiter then
      draw_projectile_count_limiter()
    end
    if globals.config.options.show_pursuit_indicator then
      draw_pursuit_timer(1, 23, 119)
    end
    if globals.config.options.show_ground_special then
      draw_ground_special(1, 23, 111)
    end
    if globals.config.options.show_ground_special and globals.config.options.show_pursuit_indicator then
      draw_pursuit_OK(1)
      -- draw_pursuit_OK(2)
    end
  end,
  ["registerBefore"] = function()
    local p1_pushblock_counter = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.PUSHBLOCK_COUNTER))
    local p1_tech_hit_timer = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.TECH_HIT_TIMER))
    if p1_tech_hit_timer > 0 then
        record_tech_hit_results = true
        timers.p1_pushblock_counter = p1_pushblock_counter
    elseif p1_tech_hit_timer == 0 and record_tech_hit_results == true then
        record_tech_hit_results = false
        timers.p1_pushblock_counter = p1_pushblock_counter
    end
    return timers
  end
}

return timerModule