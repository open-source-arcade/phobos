local MemoryMap = require 'scripts.state.memory-map'
local S = require 'scripts.i18n.strings'
local PlayerRoles = require 'scripts.state.player-roles'
local Frameskip = require 'scripts.state.frameskip'
local Figure    = require 'scripts.state.figure'
local Evidence  = require 'scripts.state.evidence'
local PhaseFeed = require 'scripts.state.phase-feed'

local print_header = function()
	print(S.framedata.HEADER)
end

local print_results = function(c)
	print(string.format("%d\t%d\t%d\t%+d\t%d%s\t%s", 
		c.startup, c.atkrecov, c.hitstun, c.advantage, c.hitfreeze, c.non_projectile, c.freeze_details))
end

-- Driver convention (see scripts/ARCHITECTURE.md): `profile` is a list of
-- per-game entries (`games = {...}` naming the ROM shortnames it applies
-- to, plus that game's addresses/state-read functions), selected by
-- matching emu.romname()/emu.parentname() in registerStart() below. Only
-- VSAV is populated today; vhunt2/vsav2 are declared but never selected.
-- The update_frame_data() algorithm below is written entirely against
-- `game.*` function calls, never a raw address -- genuinely engine/driver-
-- separated already. Sibling implementation of the same convention:
-- scripts/state/cps2-hitboxes.lua.
local profile = {
	{
		games = {"vsav","vhunt2","vsav2"},
		address = {MemoryMap.P1_BASE, MemoryMap.P2_BASE},
		attacking = function(addr) return memory.readbyte(addr + MemoryMap.Player.IS_ATTACKING) == 0x01 end,
		supering  = function(addr) return memory.readbyte(addr + MemoryMap.Player.ACTION_SUB_STATE) == 0x12 end,
		hurt      = function(addr) return memory.readbyte(addr + MemoryMap.Player.BLOCKING_OR_HIT_FLAG) == 0x02 end,
		thrown    = function(addr) return memory.readbyte(addr + MemoryMap.Player.BLOCKING_OR_HIT_FLAG) == 0x06 end,
		hitfreeze = function(addr) return memory.readbyte(addr + MemoryMap.Player.HITFREEZE_TIMER) ~= 0x00 end,
		delay = {startup = -1, atk_recover = 1, hit_recover = 1},
	}
}

for _, game in ipairs(profile) do
	game.update = game.update or {func = emu.registerafter, cycle = 1}
end

--------------------------------------------------------------------------------

local game, player_old, count, register_count, last_frame
local super_mode = false


local function initialize_count()
	count = {active = true, total = 0, total_superfreeze = 0, hitfreeze = 0, non_projectile = "*", freeze_details = ""}
end

local function initialize()
	player_old = {{}, {}}
	register_count, last_frame = 0, 0
	initialize_count()
end

local get_attack_state = {
	[false] = function(addr) --non-super mode
		return game.attacking(addr)
	end,

	[true] = function(addr) --super mode
		return game.supering(addr)
	end,
}

local function update_frame_data()
	if game.address.projectile_slowdown and
		memory.readbyte(game.address[1] + 0x02) ~= 0x04 and memory.readbyte(game.address[2] + 0x02) ~= 0x04 then
		memory.writebyte(game.address.projectile_slowdown, 0) --disable projectile slowdown
	end
	if game.no_frameskip then
		game.no_frameskip() --disable frameskip
	end

	-- player[1] is the attacker/player, player[2] is the defender/dummy,
	-- throughout this whole function -- resolved dynamically via
	-- PlayerRoles instead of always reading physical P1/P2 (game.address
	-- was {P1_BASE, P2_BASE} unconditionally), so frame-data tracking
	-- follows whichever player is currently attacking/being trained on.
	-- Identical to game.address in the default case (player_objects[1]
	-- .base == MemoryMap.P1_BASE, confirmed via register-start.lua).
	local addresses = {PlayerRoles.player().base, PlayerRoles.dummy().base}

	local player = {{}, {}}
	for p = 1, 2 do --get the current status of the players from RAM
		local addr = addresses[p]
		local opp_addr = (p == 1 and addresses[2]) or addresses[1]
		player[p].attacking   = get_attack_state[super_mode](addr)
		player[p].hurt        = game.hurt(addr)
		player[p].thrown      = game.thrown(addr)
		player[p].hitfreeze   = game.hitfreeze(addr, opp_addr)
		player[p].superfreeze = game.superfreeze and game.superfreeze(addr, opp_addr)
	end

	if not count.active and player[1].attacking and not player_old[1].attacking then --check for start of the attack
		initialize_count()
		-- WHERE IN THE FRAMESKIP CYCLE THIS EXCHANGE BEGAN. Two byte reads, and
		-- they are what make this counter's output comparable with the tick
		-- model's at all: `count.total` advances once per emu.registerafter,
		-- i.e. once per DRAWN FRAME, while the model works in logic TICKS, and a
		-- frame is one to two ticks. Without the phase there is no conversion
		-- between them -- which is exactly the gap `game.delay`'s hardcoded
		-- +/-1 fudge factors were standing in for.
		count.speed = memory.readbyte(Frameskip.SPEED_ADDR)
		count.at    = memory.readbyte(Frameskip.COUNTER_ADDR)
	end
	if count.active and not count.startup then --check for hit
		if player[1].superfreeze and not player_old[1].superfreeze and not count.prefreeze then --superfreeze just started
			count.prefreeze = count.total + game.delay.prefreeze
		elseif player_old[1].superfreeze and not player[1].superfreeze then --superfreeze just ended
			count.superfreeze = count.total - count.prefreeze
		end

		if player[2].hurt and not player_old[2].hurt then --attack hit
			count.startup = count.total + game.delay.startup
		elseif player[2].thrown and not player_old[2].thrown then --throw grabbed
			count.startup = count.total
		elseif not player[1].attacking then --attack whiffed; stop counting
			count.active = false
		end
	end

	if count.startup and not count.atkrecov then
		if player_old[1].hurt and not player[1].hurt then --check if the attacker got hit/traded
			count.atkrecov = count.total - count.hitfreeze - count.startup + game.delay.hit_recover
		elseif player_old[1].attacking and not (player[1].attacking or player[1].hurt) then --check for attacker recovery
			count.atkrecov = count.total - count.hitfreeze - count.startup + game.delay.atk_recover
		end
	end

	if count.startup and --check for dummy recovery
		(player_old[2].hurt or player_old[2].thrown) and not (player[2].hurt or player[2].thrown) then
		count.hitstun  = count.total - count.hitfreeze - count.startup + game.delay.hit_recover
	end

	if count.active and count.atkrecov and count.hitstun then --print results and stop counting
		count.advantage = count.hitstun - count.atkrecov

		-- OBSERVE, DO NOT COMPETE. This counter and PhaseModel are not rival
		-- algorithms for one number -- they are two clocks. `count.advantage` is
		-- DISPLAYED FRAMES (this function runs per emu.registerafter);
		-- PhaseModel's `exchange().frames` is misnamed and holds logic TICKS
		-- (it comes from `ahead.block_end`, an animation-block walk). Comparing
		-- them directly is meaningless and would manufacture a disagreement at
		-- every non-zero game_speed.
		--
		-- So convert the model's ticks to frames THROUGH THE CYCLE PHASE this
		-- exchange started on, and let Evidence hold the result. Its ROM rule is
		-- the point: a mismatch raises `conflicts` and records "live data
		-- disagrees with ROM -- check the reader" WITHOUT moving the claim,
		-- because the program image is the authority and a disagreement is a
		-- finding about the reader.
		--
		-- WHY THIS IS WORTH HAVING RATHER THAN JUST PICKING ONE: ten of fifteen
		-- characters pass verify_phase_lanes and five do not (Aulbath 99/115,
		-- Anakaris 27/79, Felicia 25/89, Jedah 20/95, Lei-Lei 17/98). For the
		-- ten, agreement here promotes the figure to MEASURED -- the same number
		-- with earned confidence instead of assumed. For the five, the conflict
		-- becomes VISIBLE AND LOCALISED to one exchange, which is what turns
		-- "Felicia 25/89" from a number in a doc into a specific move to look at.
		local ex = PhaseFeed.last_exchange
		if ex and ex.frames and count.speed and count.at then
			local fig = Figure.of(ex.frames, count.speed, count.at,
			                      ex.exact and Evidence.ROM or Evidence.TENTATIVE,
			                      "PhaseModel.exchange")
			if fig then
				Figure.observe(fig, count.advantage)
				count.figure = fig
				if Figure.conflicted(fig) then
					-- Named, not swallowed. A conflict is a result.
					print(string.format(
						"[framedata] model %s vs counted %+d frames -- %s",
						Figure.describe(fig), count.advantage,
						fig.evidence.why or "disagreement"))
				end
			end
		end
		if not count.non_projectile then --if it was a projectile...
			count.atkrecov = count.atkrecov + count.hitfreeze --...then p1 didn't have any hitfreeze so add it back
		end
		if count.prefreeze then
			count.superfreeze = count.superfreeze + game.delay.superfreeze
			count.postfreeze = count.startup - count.superfreeze + game.delay.postfreeze[count.non_projectile]
			count.startup = count.prefreeze + count.postfreeze
			count.freeze_details = count.prefreeze .. " (" .. count.superfreeze .. ") " .. count.postfreeze
		end
		print_results(count)
		globals.modules.set_last_data(
			string.format("Startup  : %d\nAtkrecov : %d\nHitstun  : %d\nAdvantage: %+d\nHitfreeze: %d", 
			count.startup, count.atkrecov, count.hitstun, count.advantage, count.hitfreeze, count.non_projectile, count.freeze_details)
		)
		count.active = false
	end

	player_old = player

	if (player[1].superfreeze or player[2].superfreeze) then --check for superfreeze
		count.total_superfreeze = count.total_superfreeze + 1
	end
	if player[1].hitfreeze or player[2].hitfreeze then --check for hitfreeze
		count.hitfreeze = count.hitfreeze + 1
	end
	if player[1].hitfreeze then
		count.non_projectile = "" --only a non-projectile would freeze p1 (remove the "*")
	end

	count.total = count.total + 1

	if count.active then --display count if counting
		if globals.config.options.quiet_framedata ~= true then
			emu.message(count.total .. " (" .. count.total_superfreeze .. ")" .. " [" .. count.hitfreeze .. "]")
		end
	end
end

local gc_command = nil
local frameDataModule = {
	["registerLoad"] = function() --prevent strange behavior after loading
		initialize()
	end,
	["registerAfter"] = function(mo_enable_frame_data, command_func)
		gc_command = command_func
		if globals.config.options.mo_enable_frame_data == true then
			register_count = register_count + 1
			if register_count == game.update.cycle then
				update_frame_data()
			end
			if last_frame < emu.framecount() then
				register_count = 0
			end
			last_frame = emu.framecount()
		else
			globals.modules.set_last_data("")
		end
	end,
	["registerStart"] = function(mo_enable_frame_data)
		game = nil
		super_mode = false
		initialize()
		print()
		for n, module in ipairs(profile) do
			for m, shortname in ipairs(module.games) do
				if emu.romname() == shortname or emu.parentname() == shortname then
					game = module
					if game.no_frameskip then
						print(S.framedata.DEBUG_DISABLING_FRAMESKIP)
					end
					if game.address.projectile_slowdown then
						print(S.framedata.DEBUG_DISABLING_PROJ_SLOWDOWN)
					end

					print()
					print_header()
					
					return
				end
			end
		end
		print(S.framedata.NOT_PREPARED_PREFIX .. emu.romname() .. S.framedata.NOT_PREPARED_SUFFIX)
	end
}

return frameDataModule