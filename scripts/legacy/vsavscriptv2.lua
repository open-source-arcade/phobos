------------------------
--Values
------------------------
p2=0x000400
local S = require './scripts/i18n/strings'

local function projectile_onscreen(hud)
	local color
	if memory.readbyte(0xFF84ac) > 0 then
			color = (0xFF0000FF)
		else
			color = (0x00FF00FF)
		end
return color
end	

--Movelist font color 0xRRBBGGAA Red, Blue, Green, Alpha 
fontcolor1 = (0xffffffff)
fontcolor2 = (0x000000ff)

resourcepath = "scrolling-input" .. "/"
recordpath = "scrolling-input" .. "/"
emu = emu or gens

-------------------------------------------
--General Display
-------------------------------------------

local function hud()
--Player 1
	if globals.config.options.show_life == true then
		gui.text(18,16,S.vsavscriptv2.ui.RED_LIFE_PREFIX .. memory.readword(0xFF8452),0xFF0000FF)
		gui.text(99,16,S.vsavscriptv2.ui.WHITE_LIFE_PREFIX .. memory.readword(0xFF8450))
	end
	if globals.config.options.show_meter == true then
		gui.text(34,207,S.vsavscriptv2.ui.METER_PREFIX.. memory.readword(0xFF850A))
	end
	if globals.config.options.show_position == true then
		gui.text(34,198,S.vsavscriptv2.ui.PLACE_PREFIX .. memory.readdword(0xFF8410) .. "," .. memory.readdword(0xFF8414))
	end
	-- gui.text(0,0,S.vsavscriptv2.ui.TAUNTS_PREFIX .. memory.readbyte(0xFF8579))
		
		-- Status
		if memory.readword(0xff854e) == 0x0808 then
		gui.text(18,8,S.vsavscriptv2.ui.CURSED_PREFIX .. memory.readword(0xff8556))
		end
		
		if p1_projectile == true then
		gui.box(60,30,66,34, projectile_onscreen())
		end
		
		-- Darkforce
		if memory.readword(0xFF8510) > 0 then
		gui.text(64,36,S.vsavscriptv2.ui.DARKFORCE_TIMER_PREFIX .. memory.readbyte(0xFF8577))
		end
		
		--Tech Hit
		if memory.readbyte(0xff85ab) > 0 then
		gui.text(130,198,S.vsavscriptv2.ui.TIMER_PREFIX .. memory.readbyte(0xff85ab))
		gui.text(130,190,S.vsavscriptv2.ui.MASH_PREFIX .. memory.readbyte(0xff8570))
		end
		
--Player 2
	if globals.config.options.show_life == true then
		gui.text(315,16,S.vsavscriptv2.ui.RED_LIFE_PREFIX .. memory.readword(0xFF8852),0xFF0000FF)
		gui.text(226,16,S.vsavscriptv2.ui.WHITE_LIFE_PREFIX .. memory.readword(0xFF8850))
	end
	if globals.config.options.show_meter == true then
		gui.text(312,207,S.vsavscriptv2.ui.METER_PREFIX.. memory.readword(0xFF890A))
	end
	if globals.config.options.show_position == true then
		gui.text(260,198,S.vsavscriptv2.ui.PLACE_PREFIX .. memory.readdword(0xFF8810) .. "," .. memory.readdword(0xFF8814))
	end
	-- gui.text(344,0,S.vsavscriptv2.ui.TAUNTS_PREFIX .. memory.readbyte(0xFF8979))
		
		-- Status
		if memory.readword(0xff894e) == 0x0808 then
		gui.text(208,198,S.vsavscriptv2.ui.CURSED_PREFIX .. memory.readword(0xff8956))
		
		elseif memory.readword(0xff8846) == 0x4000 then
		gui.text(208,198,S.vsavscriptv2.ui.BUBBLE_PREFIX .. memory.readword(0xff895c))
		end
		
		if memory.readword(0xFF8910) > 0 then
		gui.text(242,36,S.vsavscriptv2.ui.DARKFORCE_TIMER_PREFIX .. memory.readbyte(0xFF8977))
		end
		
		--Tech Hit
		if memory.readbyte(0xff89ab) > 0 then
		gui.text(208,198,S.vsavscriptv2.ui.TIMER_PREFIX .. memory.readbyte(0xff89ab))
		gui.text(208,190,S.vsavscriptv2.ui.MASH_PREFIX .. memory.readbyte(0xff8970))
		end
end


------------------------------------------------------------------
-- Frame Data by Dammit9x
------------------------------------------------------------------

------------------------------------------------------------------
--Move List
------------------------------------------------------------------

local function movelist()
if memory.readbyte(0xff8782) == 0x00 then
	--Bulleta
	gui.text(58,44,S.vsavscriptv2.move_names.SMILE_MISSILE_H,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8700) == 0x00 then
		gui.text(74,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x100 and memory.readbyte(0xFF8704) < 0x3c then
		gui.text(74,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8700) == 0x02 then
		gui.text(74,52,"4",0xFFFF00FF)
		gui.text(78,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8700) == 0x04 then
		gui.text(74,52,"4",0x00FF00FF)
		gui.text(78,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8700) == 0x06 then
		gui.text(74,52,"4",0x00FF00FF)
		gui.text(78,52,",6",0xFFFF00FF)
		gui.text(86,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8700) == 0x08 then
		gui.text(74,52,"4,6",0x00FF00FF)
		gui.text(90,52,"+ Punch",fontcolor1,fontcolor2)
		end
	
	gui.text(140,44,S.vsavscriptv2.move_names.SMILE_MISSILE_L,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8708) == 0x00 then
		gui.text(156,52,"4,6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x102 and memory.readbyte(0xFF870C) < 0x3c then
		gui.text(156,52,"4,6 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8708) == 0x02 then
		gui.text(156,52,"4",0xFFFF00FF)
		gui.text(160,52,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8708) == 0x04 then
		gui.text(156,52,"4",0x00FF00FF)
		gui.text(160,52,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		elseif memory.readbyte(0xFF8708) == 0x06 then
		gui.text(156,52,"4",0x00FF00FF)
		gui.text(160,52,",6",0xFFFF00FF)
		gui.text(168,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8708) == 0x08 then
		gui.text(156,52,"4,6",0x00FF00FF)
		gui.text(172,52,"+ Kick",fontcolor1,fontcolor2)
		end
	
	gui.text(230,44,S.vsavscriptv2.move_names.CHEER_FIRE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(228,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
			if memory.readword(0xFF8505) == 0x104 and memory.readbyte(0xFF8714) > 0 then -- To check if move is being done, Added to the middle to make it harder to be a false postive. I need a better special move check.
			gui.text(228,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
			end
	
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(228,52,"6",0x00FF00FF)
		gui.text(232,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(228,52,"6,2",0x00FF00FF)
		gui.text(240,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(228,52,"6,2,3",0x00FF00FF)
		gui.text(248,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end

	gui.text(300,44,S.vsavscriptv2.move_names.SHYNESS_STRIKE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(306,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x106 and memory.readbyte(0xFF871C) > 0 then
		gui.text(306,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(306,52,"2",0x00FF00FF)
		gui.text(310,52,",1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(306,52,"2,1",0x00FF00FF)
		gui.text(318,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(306,52,"2,1,4",0x00FF00FF)
		gui.text(326,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
			
	gui.text(58,64,S.vsavscriptv2.move_names.JEALOUSY_FAKE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8741) == 0x00 then
		gui.text(64,72,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x104 and memory.readbyte(0xFF8744) > 0 then
		gui.text(64,72,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8741) == 0x02 then
		gui.text(64,72,"6",0x00FF00FF)
		gui.text(68,72,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8741) == 0x04 then
		gui.text(64,72,"6,2",0x00FF00FF)
		gui.text(76,72,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8741) == 0x06 then
		gui.text(64,72,"6,2,3",0x00FF00FF)
		gui.text(84,72," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
	
	gui.text(140,64,S.vsavscriptv2.move_names.SENTIMENTAL_TYPHOON,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(148,72,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF873C) > 0 then
		gui.text(148,72,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(148,72,"6",0x00FF00FF)
		gui.text(152,72,",3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(148,72,"6,3",0x00FF00FF)
		gui.text(160,72,",2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(148,72,"6,3,2",0x00FF00FF)
		gui.text(168,72,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x08 then
		gui.text(148,72,"6,3,2,4",0x00FF00FF)
		gui.text(176,72," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
	
	gui.text(230,64,S.vsavscriptv2.move_names.HOP_MISSILE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8728) == 0x00 then
		gui.text(234,72,"2,8 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF872C) > 0 then
		gui.text(234,72,"2,8 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8728) == 0x02 then
		gui.text(234,72,"2",0xFFFF00FF)
		gui.text(238,72,",8 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8728) == 0x04 then
		gui.text(234,72,"2",0x00FF00FF)
		gui.text(238,72,",8 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8728) == 0x06 then
		gui.text(234,72,"2",0x00FF00FF)
		gui.text(238,72,",8",0xFFFF00FF)
		gui.text(246,72," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8728) == 0x08 then
		gui.text(234,72,"2,8",0x00FF00FF)
		gui.text(250,72,"+ Punch",fontcolor1,fontcolor2)
		end
	
	gui.text(300,64,S.vsavscriptv2.move_names.COOL_HUNTING,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8749) == 0x00 then
		gui.text(300,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0114 and memory.readbyte(0xFF874C) > 0 then
		gui.text(300,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8749) == 0x02 then
		gui.text(300,72,"4",0x00FF00FF)
		gui.text(304,72,",1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8749) == 0x04 then
		gui.text(300,72,"4,1",0x00FF00FF)
		gui.text(312,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8749) == 0x06 then
		gui.text(300,72,"4,1,2",0x00FF00FF)
		gui.text(320,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8749) == 0x08 then
		gui.text(300,72,"4,1,2,3",0x00FF00FF)
		gui.text(328,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
	
	gui.text(100,84,S.vsavscriptv2.move_names.BEAUTIFUL_MEMORY,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(108,92,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF8734) > 0 then
		gui.text(108,92,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(108,92,"4",0x00FF00FF)
		gui.text(112,92,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(108,92,"4,1",0x00FF00FF)
		gui.text(120,92,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(108,92,"4,1,2",0x00FF00FF)
		gui.text(128,92,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8731) == 0x08 then
		gui.text(108,92,"4,1,2,3",0x00FF00FF)
		gui.text(136,92," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
	
	gui.text(260,84,S.vsavscriptv2.move_names.APPLE_FOR_YOU,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(262,92,"6,3,2,4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF8724) > 0 then
		gui.text(262,92,"6,3,2,4 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(262,92,"6",0x00FF00FF)
		gui.text(266,92,",3,2,4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(262,92,"6,3",0x00FF00FF)
		gui.text(274,92,",2,4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(262,92,"6,3,2",0x00FF00FF)
		gui.text(282,92,",4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x08 then
		gui.text(262,92,"6,3,2,4",0x00FF00FF)
		gui.text(290,92," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
	
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x01 then
	--Demitri
	gui.text(58,44,S.vsavscriptv2.move_names.CHAOS_FLARE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(54,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(54,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(54,52,"2",0x00FF00FF)
		gui.text(58,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(54,52,"2,3",0x00FF00FF)
		gui.text(66,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(54,52,"2,3,6",0x00FF00FF)
		gui.text(74,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(120,44,S.vsavscriptv2.move_names.DEMON_CRADLE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(118,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x104 and memory.readbyte(0xFF870C) > 0 then
		gui.text(118,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(118,52,"6",0x00FF00FF)
		gui.text(122,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(118,52,"6,2",0x00FF00FF)
		gui.text(130,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(118,52,"6,2,3",0x00FF00FF)
		gui.text(138,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(186,44,S.vsavscriptv2.move_names.BAT_SPIN,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(178,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x10C and memory.readbyte(0xFF871c) > 0 then
		gui.text(178,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(178,52,"2",0x00FF00FF)
		gui.text(182,52,",1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(178,52,"2,1",0x00FF00FF)
		gui.text(190,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(178,52,"2,1,4",0x00FF00FF)
		gui.text(198,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
			
		end
		
	gui.text(232,44,S.vsavscriptv2.move_names.NEGATIVE_STOLEN,fontcolor1,fontcolor2)
		gui.box(240,52,282,54,0x00000000,0x000000FF)
		gui.text(240,55,"360 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8710) == 0x02 then
		gui.box(240,52,250.5,54,0xFF0000FF,0x00000000)
		
		if memory.readword(0xFF8505) == 0x108 and memory.readbyte(0xFF8714) > 0 then
		gui.text(240,55,"360 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
			
		elseif memory.readbyte(0xFF8710) == 0x04 then
		gui.box(240,52,261,54,0xFFFF00FF,0x00000000)
		
		elseif memory.readbyte(0xFF8710) == 0x06 then
		gui.box(240,52,271.5,54,0xFFFF00FF,0x00000000)
		
		elseif memory.readbyte(0xFF8710) == 0x08 then
		gui.box(240,52,282,54,0x00FF00FF,0x00000000)
		end
	
	gui.text(300,44,S.vsavscriptv2.move_names.MIDNIGHT_BLISS,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(308,52,"2,6,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x110 and memory.readbyte(0xFF872C) > 0 then
		gui.text(308,52,"2,6,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(308,52,"2",0x00FF00FF)
		gui.text(312,52,",6,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(308,52,"2,6",0x00FF00FF)
		gui.text(320,52,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(308,52,"2,6,3",0x00FF00FF)
		gui.text(328,52," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
	
	gui.text(118,68,S.vsavscriptv2.move_names.DEMON_PILLION,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(124,76,"2,6,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x10E and memory.readbyte(0xFF8724) > 0 then
		gui.text(124,76,"2,6,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(124,76,"2",0x00FF00FF)
		gui.text(128,76,",6,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(124,76,"2,6",0x00FF00FF)
		gui.text(136,76,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(124,76,"2,6,3",0x00FF00FF)
		gui.text(144,76," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	gui.text(228,68,S.vsavscriptv2.move_names.MIDNIGHT_PLEASURE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(236,76,"LP,MP,6,MK,MK",fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x114 and memory.readbyte(0xFF8734) > 0 then
		gui.text(236,76,"LP,MP,6,MK,MK",0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(236,76,"LP",0x00FF00FF)
		gui.text(244,76,",MP,6,MK,MK",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(236,76,"LP,MP",0x00FF00FF)
		gui.text(256,76,",6,MK,MK",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(236,76,"LP,MP,6",0x00FF00FF)
		gui.text(264,76,",MK,MK",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x08 then
		gui.text(236,76,"LP,MP,6,MK,",0x00FF00FF)
		gui.text(280,76,"MK",fontcolor1,fontcolor2)
		end
	
	p1_projectile = true
	return


elseif memory.readbyte(0xff8782) == 0x02 then
	--Gallon
	gui.text(56,44,S.vsavscriptv2.move_names.BEAST_CANNON,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(54,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF8724) > 0 then
		gui.text(54,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end

		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(54,52,"2",0x00FF00FF)
		gui.text(58,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(54,52,"2,3",0x00FF00FF)
		gui.text(66,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(54,52,"2,3,6",0x00FF00FF)
		gui.text(74,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end

	gui.text(118,44,S.vsavscriptv2.move_names.BEAST_CANNON_D,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(124,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF872C) > 0 then
		gui.text(124,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(124,52,"6",0x00FF00FF)
		gui.text(128,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(124,52,"6,2",0x00FF00FF)
		gui.text(136,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(124,52,"6,2,3",0x00FF00FF)
		gui.text(144,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(194,44,S.vsavscriptv2.move_names.CLIMB_RAZOR,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8700) == 0x00 then
		gui.text(196,52,"2,8 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) < 0x00 then
		gui.text(196,52,"2,8 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8700) == 0x02 then
		gui.text(196,52,"2",0xFFFF00FF)
		gui.text(200,52,",8 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8700) == 0x04 then
		gui.text(196,52,"2",0x00FF00FF)
		gui.text(200,52,",8 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8700) == 0x06 then
		gui.text(196,52,"2",0x00FF00FF)
		gui.text(200,52,",8",0xFFFF00FF)
		gui.text(208,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8700) == 0x08 then
		gui.text(196,52,"2,8",0x00FF00FF)
		gui.text(212,52,"+ Kick",fontcolor1,fontcolor2)
		end
		
	gui.text(248,44,S.vsavscriptv2.move_names.MILLION_FLICKER,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(252,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF870C) > 0 then
		gui.text(252,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(252,52,"2",0x00FF00FF)
		gui.text(256,52,",1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(252,52,"2,1",0x00FF00FF)
		gui.text(264,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(252,52,"2,1,4",0x00FF00FF)
		gui.text(272,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end

	gui.text(318,44,S.vsavscriptv2.move_names.WILD_CIRCULAR,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(316,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0114 and memory.readbyte(0xFF873C) > 0 then
		gui.text(316,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(316,52,"6",0x00FF00FF)
		gui.text(320,52,",3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(316,52,"6,3",0x00FF00FF)
		gui.text(328,52,",2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(316,52,"6,3,2",0x00FF00FF)
		gui.text(336,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x08 then
		gui.text(316,52,"6,3,2,4",0x00FF00FF)
		gui.text(344,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(124,64,S.vsavscriptv2.move_names.DRAGON_CANNON,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(126,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF8714) > 0 then
		gui.text(126,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(126,72,"4",0x00FF00FF)
		gui.text(130,72,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(126,72,"4,1",0x00FF00FF)
		gui.text(138,72,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(126,72,"4,1,2",0x00FF00FF)
		gui.text(146,72,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x08 then
		gui.text(126,72,"4,1,2,3",0x00FF00FF)
		gui.text(154,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	gui.text(254,64,S.vsavscriptv2.move_names.MOMENT_SLICE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8741) == 0x00 then
		gui.text(252,72,"LP,MP,6,LK,MK",fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF8744) > 0 then
		gui.text(252,72,"LP,MP,6,LK,MK",0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8741) == 0x02 then
		gui.text(252,72,"LP",0x00FF00FF)
		gui.text(260,72,",MP,6,LK,MK",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x04 then
		gui.text(252,72,"LP,MP",0x00FF00FF)
		gui.text(272,72,",6,LK,MK",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8741) == 0x06 then
		gui.text(252,72,"LP,MP,6",0x00FF00FF)
		gui.text(280,72,",LK,MK",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x08 then
		gui.text(252,72,"LP,MP,6,LK",0x00FF00FF)
		gui.text(292,72,",MK",fontcolor1,fontcolor2)
		end
	
	p1_projectile = false
	return

elseif memory.readbyte(0xff8782) == 0x03 then
 	--Victor
	gui.text(58,44,S.vsavscriptv2.move_names.MEGA_SHOCK,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(54,52,"2,3,6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF872C) > 0 then
		gui.text(54,52,"2,3,6 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(54,52,"2",0x00FF00FF)
		gui.text(58,52,",3,6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(54,52,"2,3",0x00FF00FF)
		gui.text(66,52,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(54,52,"2,3,6",0x00FF00FF)
		gui.text(74,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
			
	gui.text(120,44,S.vsavscriptv2.move_names.MEGA_SPIKE,fontcolor1,fontcolor2)
		gui.box(118,52,160,54,0x00000000,0x000000FF)
		gui.text(118,55,"360 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8720) == 0x02 then
		gui.box(118,52,128.5,54,0xFF0000FF,0x00000000)
		
		if memory.readword(0xFF8505) == 0x010e and memory.readbyte(0xFF8724) > 0 then
		gui.text(118,55,"360 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8720) == 0x04 then
		gui.box(118,52,139,54,0xFFFF00FF,0x00000000)
		
		elseif memory.readbyte(0xFF8720) == 0x06 then
		gui.box(118,52,149.5,54,0xFFFF00FF,0x00000000)
		
		elseif memory.readbyte(0xFF8720) == 0x08 then
		gui.box(118,52,160,54,0x00FF00FF,0x00000000)
		end
	
	gui.text(178,44,S.vsavscriptv2.move_names.GIGA_STAKE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8748) == 0x00 then
		gui.text(176,52,"2,8 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0114 and memory.readbyte(0xFF874C) > 0 then
		gui.text(176,52,"2,8 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end

		elseif memory.readbyte(0xFF8748) == 0x02 then
		gui.text(176,52,"2",0xFFFF00FF)
		gui.text(180,52,",8 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8748) == 0x04 then
		gui.text(176,52,"2",0x00FF00FF)
		gui.text(180,52,",8 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8748) == 0x06 then
		gui.text(176,52,"2",0x00FF00FF)
		gui.text(180,52,",8",0xFFFF00FF)
		gui.text(188,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8748) == 0x08 then
		gui.text(176,52,"2,8",0x00FF00FF)
		gui.text(192,52,"+ Punch",fontcolor1,fontcolor2)
		end
		
	gui.text(228,44,S.vsavscriptv2.move_names.GIGA_FOREHEAD,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8740) == 0x00 then
		gui.text(232,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0112 and memory.readbyte(0xFF8744) > 0 then
		gui.text(232,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8740) == 0x02 then
		gui.text(232,52,"4",0xFFFF00FF)
		gui.text(236,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8740) == 0x04 then
		gui.text(232,52,"4",0x00FF00FF)
		gui.text(236,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8740) == 0x06 then
		gui.text(232,52,"4",0x00FF00FF)
		gui.text(236,52,",6",0xFFFF00FF)
		gui.text(244,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8740) == 0x08 then
		gui.text(232,52,"4,6",0x00FF00FF)
		gui.text(248,52,"+ Punch",fontcolor1,fontcolor2)
		end
		
	gui.text(300,44,S.vsavscriptv2.move_names.GIGA_BURN,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(294,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF870C) > 0 then
		gui.text(294,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)--0x0102
		end

		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(294,52,"6",0x00FF00FF)
		gui.text(298,52,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(294,52,"6,2",0x00FF00FF)
		gui.text(306,52,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(294,52,"6,2,3",0x00FF00FF)
		gui.text(314,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(60,64,S.vsavscriptv2.move_names.GYRO_CRUSH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(54,72,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(54,72,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(54,72,"2",0x00FF00FF)
		gui.text(58,72,",1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(54,72,"2,1",0x00FF00FF)
		gui.text(66,72,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(54,72,"2,1,4",0x00FF00FF)
		gui.text(74,72," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(172,64,S.vsavscriptv2.move_names.THUNDER_BREAK,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8738) == 0x00 then
		gui.text(182,72,"2,8 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF873C) > 0 then
		gui.text(182,72,"2,8 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8738) == 0x02 then
		gui.text(182,72,"2",0xFFFF00FF)
		gui.text(186,72,",8 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8738) == 0x04 then
		gui.text(182,72,"2",0x00FF00FF)
		gui.text(186,72,",8 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8738) == 0x06 then
		gui.text(182,72,"2",0x00FF00FF)
		gui.text(186,72,",8",0xFFFF00FF)
		gui.text(194,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8738) == 0x08 then
		gui.text(182,72,"2,8",0x00FF00FF)
		gui.text(198,72,"+ KK",fontcolor1,fontcolor2)
		end
		
	gui.text(294,64,S.vsavscriptv2.move_names.GERDENHEIM_3,fontcolor1,fontcolor2)
		gui.box(296,72,338,74,0x00000000,0x000000FF)
		gui.text(302,75,"720 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8758) == 0x02 then
		gui.box(296,72,306.5,74,0xFF0000FF,0x00000000)
		
		if memory.readword(0xFF8505) == 0x0118 and memory.readbyte(0xFF875C) > 0 then
		gui.text(302,75,"720 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8758) == 0x04 then
		gui.box(296,72,317,74,0xFF8800FF,0x00000000)
		
		elseif memory.readbyte(0xff8758) == 0x06 then
		gui.box(296,72,327.5,74,0xFFFF00FF,0x00000000)
	
		elseif memory.readbyte(0xff8758) == 0x08 then
		gui.box(296,72,338,74,0x00FF00FF,0x00000000)
		
		end

	p1_projectile = false
	return

elseif memory.readbyte(0xff8782) == 0x04 then
	--Zabel
	gui.text(58,44,S.vsavscriptv2.move_names.DEATH_HURRICANE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(64,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF870C) > 0 then
		gui.text(64,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)		
		end
		
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(64,52,"2",0x00FF00FF)
		gui.text(68,52,",1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(64,52,"2,1",0x00FF00FF)
		gui.text(76,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(64,52,"2,1,4",0x00FF00FF)
		gui.text(84,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
			
	gui.text(130,44,S.vsavscriptv2.move_names.SKULL_STING,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8700) == 0x00 then
		gui.text(132,52,"2,8 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) < 0 then
		gui.text(132,52,"2,8 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end

		elseif memory.readbyte(0xFF8700) == 0x02 then
		gui.text(132,52,"2",0xFFFF00FF)
		gui.text(136,52,",8 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8700) == 0x04 then
		gui.text(132,52,"2",0x00FF00FF)
		gui.text(136,52,",8 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8700) == 0x06 then
		gui.text(132,52,"2",0x00FF00FF)
		gui.text(136,52,",8",0xFFFF00FF)
		gui.text(148,52,"+ Kick",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8700) == 0x08 then
		gui.text(132,52,"2,8",0x00FF00FF)
		gui.text(144,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(200,44,S.vsavscriptv2.move_names.HELL_GATE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(190,52,"4,1,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF872C) > 0 then
		gui.text(190,52,"4,1,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(190,52,"4",0x00FF00FF)
		gui.text(194,52,",1,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(190,52,"4,1",0x00FF00FF)
		gui.text(202,52,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(190,52,"4,1,2",0x00FF00FF)
		gui.text(210,52,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x08 then
		gui.text(190,52,"4,1,2,3",0x00FF00FF)
		gui.text(222,52,"+ Kick",fontcolor1,fontcolor2)
		end
		
	gui.text(260,44,S.vsavscriptv2.move_names.DEATH_PHRASE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(260,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF872C) > 0 then
		gui.text(260,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
				
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(260,52,"6",0x00FF00FF)
		gui.text(264,52,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(260,52,"6,2",0x00FF00FF)
		gui.text(272,52,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(260,52,"6,2,3",0x00FF00FF)
		gui.text(280,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(94,64,S.vsavscriptv2.move_names.EVIL_SCREAM,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8718) == 0x00 then
		gui.text(100,72,"6,4 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF871C) > 0 then
		gui.text(100,72,"6,4 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8718) == 0x02 then
		gui.text(100,72,"6",0xFFFF00FF)
		gui.text(104,72,",4 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8718) == 0x04 then
		gui.text(100,72,"6",0x00FF00FF)
		gui.text(104,72,",4 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8718) == 0x06 then
		gui.text(100,72,"6",0x00FF00FF)
		gui.text(104,72,",4",0xFFFF00FF)
		gui.text(112,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8718) == 0x08 then
		gui.text(100,72,"6,4",0x00FF00FF)
		gui.text(112,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
		
	gui.text(165,64,S.vsavscriptv2.move_names.DEATH_VOLTAGE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(167,72,"6,3,2,4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF8714) > 0 then
		gui.text(167,72,"6,3,2,4 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(167,72,"6",0x00FF00FF)
		gui.text(171,72,",3,2,4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(167,72,"6,3",0x00FF00FF)
		gui.text(179,72,",2,4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(167,72,"6,3,2",0x00FF00FF)
		gui.text(187,72,",4 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x08 then
		gui.text(167,72,"6,3,2,4",0x00FF00FF)
		gui.text(195,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	gui.text(230,64,S.vsavscriptv2.move_names.HELL_DUNK,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(228,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF873C) > 0 then
		gui.text(228,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(228,72,"6",0x00FF00FF)
		gui.text(232,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(228,72,"6,2",0x00FF00FF)
		gui.text(240,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(228,72,"6,2,3",0x00FF00FF)
		gui.text(248,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end

	p1_projectile = false
	return

elseif memory.readbyte(0xff8782) == 0x05 then
	--Morrigan
	gui.text(66,44,S.vsavscriptv2.move_names.SOUL_FIST,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF870C) > 0 or
		memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF870C) > 0 then -- Air Fireball
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(58,52,"2",0x00FF00FF)
		gui.text(62,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(58,52,"2,3",0x00FF00FF)
		gui.text(70,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(58,52,"2,3,6",0x00FF00FF)
		gui.text(78,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
	
	gui.text(122,44,S.vsavscriptv2.move_names.SHADOW_BLADE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(120,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF871C) > 0 then
		gui.text(120,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end		
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(120,52,"6",0x00FF00FF)
		gui.text(124,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(120,52,"6,2",0x00FF00FF)
		gui.text(132,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(120,52,"6,2,3",0x00FF00FF)
		gui.text(140,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(186,44,S.vsavscriptv2.move_names.VECTOR_DRAIN,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(180,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF8724) > 0 then
		gui.text(180,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(180,52,"6",0x00FF00FF)
		gui.text(184,52,",3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(180,52,"6,3",0x00FF00FF)
		gui.text(192,52,",2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(180,52,"6,3,2",0x00FF00FF)
		gui.text(200,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x08 then
		gui.text(180,52,"6,3,2,4",0x00FF00FF)
		gui.text(208,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end

	gui.text(256,44,S.vsavscriptv2.move_names.VALKYRIE_TURN,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(250,52,"6,3,2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF873C) > 0 then
		gui.text(250,52,"6,3,2,1,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(250,52,"6",0x00FF00FF)
		gui.text(254,52,",3,2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(250,52,"6,3",0x00FF00FF)
		gui.text(262,52,",2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(250,52,"6,3,2",0x00FF00FF)
		gui.text(270,52,",1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x08 then
		gui.text(250,52,"6,3,2,1",0x00FF00FF)
		gui.text(278,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x0A then
		gui.text(250,52,"6,3,2,1,4",0x00FF00FF)
		gui.text(286,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(58,64,S.vsavscriptv2.move_names.DARKNESS_ILLUSION,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(66,72,"LP,LP,6,LK,HP",fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF8734) > 0 then
		gui.text(66,72,"LP,LP,6,LK,HP",0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(66,72,"LP",0x00FF00FF)
		gui.text(74,72,",LP,6,LK,HP",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(66,72,"LP,LP",0x00FF00FF)
		gui.text(86,72,",6,LK,HP",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(66,72,"LP,LP,6",0x00FF00FF)
		gui.text(94,72,",LK,HP",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x08 then
		gui.text(66,72,"LP,LP,6,LK",0x00FF00FF)
		gui.text(106,72,",HP",fontcolor1,fontcolor2)
		end

	gui.text(134,64,S.vsavscriptv2.move_names.FINISHING_SHOWER,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(140,72,"MP,LP,4,LK,MK",fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(140,72,"MP,LP,4,LK,MK",0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(140,72,"MP",0x00FF00FF)
		gui.text(148,72,",LP,4,LK,MK",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(140,72,"MP,LP",0x00FF00FF)
		gui.text(160,72,",4,LK,MK",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(140,72,"MP,LP,4",0x00FF00FF)
		gui.text(168,72,",LK,MK",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x08 then
		gui.text(140,72,"MP,LP,4,LK",0x00FF00FF)
		gui.text(180,72,",MK",fontcolor1,fontcolor2)
		end
		
	gui.text(206,64,S.vsavscriptv2.move_names.CRYPTIC_NEEDLE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8741) == 0x00 then
		gui.text(210,72,"6,HP,MP,LP,6",fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF8744) > 0 then
		gui.text(210,72,"6,HP,MP,LP,6",0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8741) == 0x02 then
		gui.text(210,72,"6",0x00FF00FF)
		gui.text(214,72,",HP,MP,LP,6",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x04 then
		gui.text(210,72,"6,HP",0x00FF00FF)
		gui.text(226,72,",MP,LP,6",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x06 then
		gui.text(210,72,"6,HP,MP",0x00FF00FF)
		gui.text(238,72,",LP,6",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x08 then
		gui.text(210,72,"6,HP,MP,LP",0x00FF00FF)
		gui.text(250,72,",6",fontcolor1,fontcolor2)
		end	
	
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x06 then
	--Anakaris
	gui.text(58,44,S.vsavscriptv2.move_names.THE_DANCE_OF_COFFINS,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(66,52,"2,2 + "..S.vsavscriptv2.notation.ANY_ATTACK,fontcolor1,fontcolor2) -- .. memory.readbyte(0xFF8701),fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(66,52,"2,2 + "..S.vsavscriptv2.notation.ANY_ATTACK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(66,52,"2",0x00FF00FF)
		gui.text(70,52,",2 + "..S.vsavscriptv2.notation.ANY_ATTACK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(66,52,"2,2",0x00FF00FF)
		gui.text(82,52,"+ Any Attack",fontcolor1,fontcolor2)
		end
	
	gui.text(144,44,S.vsavscriptv2.move_names.ROYAL_JUDGEMENT,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(148,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF871c) > 0 then
		gui.text(148,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(148,52,"2",0x00FF00FF)
		gui.text(152,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(148,52,"2,3",0x00FF00FF)
		gui.text(160,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(148,52,"2,3,6",0x00FF00FF)
		gui.text(168,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
			
	gui.text(216,44,S.vsavscriptv2.move_names.MUMMY_DROP,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(210,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF871c) > 0 then
		gui.text(210,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(210,52,"2",0x00FF00FF)
		gui.text(214,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(210,52,"2,3",0x00FF00FF)
		gui.text(222,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(210,52,"2,3,6",0x00FF00FF)
		gui.text(230,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
	
	gui.text(270,44,S.vsavscriptv2.move_names.SPELL_OF_TURNING_EAT,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(288,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x102 and memory.readbyte(0xFF870c) > 0 then
		gui.text(288,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(288,52,"2",0x00FF00FF)
		gui.text(292,52,",1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(288,52,"2,1",0x00FF00FF)
		gui.text(300,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(288,52,"2,1,4",0x00FF00FF)
		gui.text(308,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
	
	gui.text(270,64,S.vsavscriptv2.move_names.SPELL_OF_TURNING_SPIT,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(288,72,"2,3,6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x104 and memory.readbyte(0xFF8714) > 0 then
		gui.text(288,72,"2,3,6 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(288,72,"2",0x00FF00FF)
		gui.text(292,72,",3,6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(288,72,"2,3",0x00FF00FF)
		gui.text(300,72,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(288,72,"2,3,6",0x00FF00FF)
		gui.text(308,72," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
	
	gui.text(68,64,S.vsavscriptv2.move_names.COBRA_BLOW,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8720) == 0x00 then
		gui.text(66,72,"4,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x108 and memory.readbyte(0xFF8724) > 0 then
		gui.text(66,72,"4,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end

		elseif memory.readbyte(0xFF8720) == 0x02 then
		gui.text(66,72,"4",0xFFFF00FF)
		gui.text(70,72,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8720) == 0x04 then
		gui.text(66,72,"4",0x00FF00FF)
		gui.text(70,72,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8720) == 0x06 then
		gui.text(66,72,"4",0x00FF00FF)
		gui.text(70,72,",6",0xFFFF00FF)
		gui.text(78,72," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8720) == 0x08 then
		gui.text(66,72,"4,6",0x00FF00FF)
		gui.text(82,72,"+ Punch",fontcolor1,fontcolor2)
		end
	
	gui.text(118,64,S.vsavscriptv2.move_names.THE_WORD_OF_TRUTH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(128,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x118 and memory.readbyte(0xFF8734) > 0 then
		gui.text(128,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(128,72,"6",0x00FF00FF)
		gui.text(132,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(128,72,"6,2",0x00FF00FF)
		gui.text(140,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(128,72,"6,2,3",0x00FF00FF)
		gui.text(148,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
	
	gui.text(196,64,S.vsavscriptv2.move_names.THE_PIT_OF_BLAME,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8751) == 0x00 then
		gui.text(208,72,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		if memory.readword(0xFF8505) == 0x0116 and memory.readbyte(0xFF8754) > 0 then
		gui.text(208,72,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8751) == 0x02 then
		gui.text(208,72,"6",0x00FF00FF)
		gui.text(212,72,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)

		elseif memory.readbyte(0xFF8751) == 0x04 then
		gui.text(208,72,"6,2",0x00FF00FF)
		gui.text(220,72,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8751) == 0x06 then
		gui.text(208,72,"6,2,3",0x00FF00FF)
		gui.text(228,72," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
	
	gui.text(56,82,S.vsavscriptv2.move_names.THE_PIT_TO_THE_UNDERWORLD,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(78,90,"4,1,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF873C) > 0 then
		gui.text(78,90,"4,1,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
	
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(78,90,"4",0x00FF00FF)
		gui.text(82,90,",1,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(78,90,"4,1",0x00FF00FF)
		gui.text(90,90,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(78,90,"4,1,2",0x00FF00FF)
		gui.text(98,90,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x08 then
		gui.text(78,90,"4,1,2,3",0x00FF00FF)
		gui.text(106,90," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
	
	gui.text(162,82,S.vsavscriptv2.move_names.PHARAOH_MAGIC,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8741) == 0x00 then
		gui.text(162,90,"MK,LP,2,LK,MP",fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF8744) > 0 then
		gui.text(162,90,"MK,LP,2,LK,MP",0x00FF00FF)
		end	
	
		elseif memory.readbyte(0xFF8741) == 0x02 then
		gui.text(162,90,"MK",0x00FF00FF)
		gui.text(170,90,",LP,2,LK,MP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8741) == 0x04 then
		gui.text(162,90,"MK,LP",0x00FF00FF)
		gui.text(182,90,",2,LK,MP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8741) == 0x06 then
		gui.text(162,90,"MK,LP,2",0x00FF00FF)
		gui.text(190,90,",LK,MP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8741) == 0x08 then
		gui.text(162,90,"MK,LP,2,LK",0x00FF00FF)
		gui.text(202,90,",MP",fontcolor1,fontcolor2)
		end
	
	gui.text(220,82,S.vsavscriptv2.move_names.PHARAOH_SALVATION,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8749) == 0x00 then
		gui.text(228,90,"HK,MP,2,MK,HP",fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x0114 and memory.readbyte(0xFF874C) > 0 then
		gui.text(228,90,"HK,MP,2,MK,HP",0x00FF00FF)
		end

		elseif memory.readbyte(0xFF8749) == 0x02 then
		gui.text(228,90,"HK",0x00FF00FF)
		gui.text(236,90,",MP,2,MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8749) == 0x04 then
		gui.text(228,90,"HK,MP",0x00FF00FF)
		gui.text(248,90,",2,MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8749) == 0x06 then
		gui.text(228,90,"HK,MP,2",0x00FF00FF)
		gui.text(256,90,",MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8749) == 0x08 then
		gui.text(228,90,"HK,MP,2,MK",0x00FF00FF)
		gui.text(268,90,",HP",fontcolor1,fontcolor2)
		end

	gui.text(296,82,S.vsavscriptv2.move_names.PHARAOH_DECORATION,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8759) == 0x00 then
		gui.text(294,90,"HK,MP,LK,2,LP,MK,HP",fontcolor1,fontcolor2)
	
		if memory.readword(0xFF8505) == 0x011C and memory.readbyte(0xFF875C) > 0 then
		gui.text(294,90,"HK,MP,LK,2,LP,MK,HP",0x00FF00FF)
		end
	
		elseif memory.readbyte(0xFF8759) == 0x02 then
		gui.text(294,90,"HK",0x00FF00FF)
		gui.text(302,90,",MP,LK,2,LP,MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8759) == 0x04 then
		gui.text(294,90,"HK,MP",0x00FF00FF)
		gui.text(314,90,",LK,2,LP,MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8759) == 0x06 then
		gui.text(294,90,"HK,MP,LK",0x00FF00FF)
		gui.text(326,90,",2,LP,MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8759) == 0x08 then
		gui.text(294,90,"HK,MP,LK,2",0x00FF00FF)
		gui.text(334,90,",LP,MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8759) == 0x0A then
		gui.text(294,90,"HK,MP,LK,2,LP",0x00FF00FF)
		gui.text(346,90,",MK,HP",fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8759) == 0x0C then
		gui.text(294,90,"HK,MP,LK,2,LP,MK",0x00FF00FF)
		gui.text(358,90,",HP",fontcolor1,fontcolor2)
		end
	
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x07 then
	--Felicia
	gui.text(58,44,S.vsavscriptv2.move_names.ROLLING_BUNKLER,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(62,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF870C) > 0 then
		gui.text(62,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(62,52,"2",0x00FF00FF)
		gui.text(66,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(62,52,"2,3",0x00FF00FF)
		gui.text(74,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(62,52,"2,3,6",0x00FF00FF)
		gui.text(82,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
			
	gui.text(132,44,S.vsavscriptv2.move_names.CAT_SPIKE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(126,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF871C) > 0 then
		gui.text(126,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(126,52,"6",0x00FF00FF)
		gui.text(130,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(126,52,"6,2",0x00FF00FF)
		gui.text(138,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(126,52,"6,2,3",0x00FF00FF)
		gui.text(146,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(192,44,S.vsavscriptv2.move_names.DELTA_KICK,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(188,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF8714) > 0 then
		gui.text(188,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(188,52,"6",0x00FF00FF)
		gui.text(192,52,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(188,52,"6,2",0x00FF00FF)
		gui.text(200,52,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(188,52,"6,2,3",0x00FF00FF)
		gui.text(208,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(260,44,S.vsavscriptv2.move_names.HELL_CAT,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(248,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF8724) > 0 then
		gui.text(248,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(248,52,"6",0x00FF00FF)
		gui.text(252,52,",3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(248,52,"6,3",0x00FF00FF)
		gui.text(260,52,",2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(248,52,"6,3,2",0x00FF00FF)
		gui.text(268,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x08 then
		gui.text(248,52,"6,3,2,4",0x00FF00FF)
		gui.text(276,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(318,44,S.vsavscriptv2.move_names.DANCING_FLASH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(320,52,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF872C) > 0 then
		gui.text(320,52,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(320,52,"4",0x00FF00FF)
		gui.text(324,52,",1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(320,52,"4,1",0x00FF00FF)
		gui.text(332,52,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(320,52,"4,1,2",0x00FF00FF)
		gui.text(340,52,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x08 then
		gui.text(320,52,"4,1,2,3",0x00FF00FF)
		gui.text(348,52," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
		
	gui.text(58,64,S.vsavscriptv2.move_names.PLEASE_HELP_ME,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(62,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF8734) > 0 then
		gui.text(62,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(62,72,"4",0x00FF00FF)
		gui.text(66,72,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(62,72,"4,1",0x00FF00FF)
		gui.text(74,72,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(62,72,"4,1,2",0x00FF00FF)
		gui.text(82,72,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x08 then
		gui.text(62,72,"4,1,2,3",0x00FF00FF)
		gui.text(90,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x08 then
	--Bishamon
	gui.text(66,44,S.vsavscriptv2.move_names.KARAME_DAMA,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(58,52,"4,1,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF871C) > 0 then
		gui.text(58,52,"4,1,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(58,52,"4",0x00FF00FF)
		gui.text(62,52,",1,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(58,52,"4,1",0x00FF00FF)
		gui.text(70,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(58,52,"4,1,2",0x00FF00FF)
		gui.text(78,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x08 then
		gui.text(58,52,"4,1,2,3",0x00FF00FF)
		gui.text(86,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(130,44,S.vsavscriptv2.move_names.TSUJI_HAYATE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(128,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0116 and memory.readbyte(0xFF8734) > 0 or
		memory.readword(0xFF8505) == 0x0118 and memory.readbyte(0xFF8734) > 0 then 
		gui.text(128,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(128,52,"2",0x00FF00FF)
		gui.text(132,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(128,52,"2,3",0x00FF00FF)
		gui.text(140,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(128,52,"2,3,6",0x00FF00FF)
		gui.text(148,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
	
	gui.text(190,44,S.vsavscriptv2.move_names.IAI_GIRI_H,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8708) == 0x00 then
		gui.text(194,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF870C) > 0 then
		gui.text(194,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8708) == 0x02 then
		gui.text(194,52,"4",0xFFFF00FF)
		gui.text(198,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8708) == 0x04 then
		gui.text(194,52,"4",0x00FF00FF)
		gui.text(198,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8708) == 0x06 then
		gui.text(194,52,"4",0x00FF00FF)
		gui.text(198,52,",6",0xFFFF00FF)
		gui.text(206,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8708) == 0x08 then
		gui.text(194,52,"4,6",0x00FF00FF)
		gui.text(206,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(246,44,S.vsavscriptv2.move_names.IAI_GIRI_L,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8710) == 0x00 then
		gui.text(250,52,"4,6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF8714) > 0 then
		gui.text(250,52,"4,6 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8710) == 0x02 then
		gui.text(250,52,"4",0xFFFF00FF)
		gui.text(254,52,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8710) == 0x04 then
		gui.text(250,52,"4",0x00FF00FF)
		gui.text(254,52,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8710) == 0x06 then
		gui.text(250,52,"4",0x00FF00FF)
		gui.text(254,52,",6",0xFFFF00FF)
		gui.text(262,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8710) == 0x08 then
		gui.text(250,52,"4,6",0x00FF00FF)
		gui.text(262,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(312,44,S.vsavscriptv2.move_names.KIENZAN,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(300,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(300,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(300,52,"6",0x00FF00FF)
		gui.text(304,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(300,52,"6,2",0x00FF00FF)
		gui.text(312,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(300,52,"6,2,3",0x00FF00FF)
		gui.text(320,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(58,64,S.vsavscriptv2.move_names.KIRISUTE_GOMEN,fontcolor1,fontcolor2)
		gui.box(64,72,106,74,0x00000000,0x000000FF)
		gui.text(64,75,"360 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8720) == 0x02 then
		gui.box(64,72,74.5,74,0xFF0000FF,0x00000000)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF8724) > 0 then
		gui.text(64,75,"360 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8720) == 0x04 then
		gui.box(64,72,85,74,0xFFFF00FF,0x00000000)
		
		elseif memory.readbyte(0xFF8720) == 0x06 then
		gui.box(64,72,95.5,74,0xFFFF00FF,0x00000000)
		
		elseif memory.readbyte(0xFF8720) == 0x08 then
		gui.box(64,72,106,74,0x00FF00FF,0x00000000)
		end
		
	gui.text(130,64,S.vsavscriptv2.move_names.TOGAKUBI_SARASHI,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(148,72,"2,2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0112 and memory.readbyte(0xFF873C) > 0 then
		gui.text(148,72,"2,2 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(148,72,"2",0x00FF00FF)
		gui.text(152,72,",2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(148,72,"2,2",0x00FF00FF)
		gui.text(160,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
		
	gui.text(200,64,S.vsavscriptv2.move_names.ONI_KUBI_HINERI,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8749) == 0x00 then
		gui.text(206,72,"6,3,2,4 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF874C) > 0 then
		gui.text(206,72,"6,3,2,4 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8749) == 0x02 then
		gui.text(206,72,"6",0x00FF00FF)
		gui.text(210,72,",3,2,4 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8749) == 0x04 then
		gui.text(206,72,"6,3",0x00FF00FF)
		gui.text(218,72,",2,4 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8749) == 0x06 then
		gui.text(206,72,"6,3,2",0x00FF00FF)
		gui.text(226,72,",4 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8749) == 0x08 then
		gui.text(206,72,"6,3,2,4",0x00FF00FF)
		gui.text(234,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
	
	gui.text(274,64,S.vsavscriptv2.move_names.ENMA_SEKI,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8741) == 0x00 then
		gui.text(270,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF8744) > 0 then
		gui.text(270,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8741) == 0x02 then
		gui.text(270,72,"4",0x00FF00FF)
		gui.text(274,72,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x04 then
		gui.text(270,72,"4,1",0x00FF00FF)
		gui.text(282,72,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x06 then
		gui.text(270,72,"4,1,2",0x00FF00FF)
		gui.text(290,72,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x08 then
		gui.text(270,72,"4,1,2,3",0x00FF00FF)
		gui.text(298,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x09 then
	--Aulbath
	gui.text(60,44,S.vsavscriptv2.move_names.SONIC_WAVE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8700) == 0x00 then
		gui.text(58,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(58,52,"4,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8700) == 0x02 then
		gui.text(58,52,"4",0xFFFF00FF)
		gui.text(62,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8700) == 0x04 then
		gui.text(58,52,"4",0x00FF00FF)
		gui.text(62,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8700) == 0x06 then
		gui.text(58,52,"4",0x00FF00FF)
		gui.text(62,52,",6",0xFFFF00FF)
		gui.text(70,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8700) == 0x08 then
		gui.text(58,52,"4,6",0x00FF00FF)
		gui.text(70,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(120,44,S.vsavscriptv2.move_names.POISON_CLOUD,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8708) == 0x00 then
		gui.text(124,52,"4,6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF870C) > 0 then
		gui.text(124,52,"4,6 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8708) == 0x02 then
		gui.text(124,52,"4",0xFFFF00FF)
		gui.text(128,52,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8708) == 0x04 then
		gui.text(124,52,"4",0x00FF00FF)
		gui.text(128,52,",6 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8708) == 0x06 then
		gui.text(124,52,"4",0x00FF00FF)
		gui.text(128,52,",6",0xFFFF00FF)
		gui.text(136,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8708) == 0x08 then
		gui.text(124,52,"4,6",0x00FF00FF)
		gui.text(136,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(184,44,S.vsavscriptv2.move_names.CYRSTAL_LANCER,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(182,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF8714) > 0 then
		gui.text(182,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(182,52,"6",0x00FF00FF)
		gui.text(186,52,",3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(182,52,"6,3",0x00FF00FF)
		gui.text(194,52,",2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(182,52,"6,3,2",0x00FF00FF)
		gui.text(202,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x08 then
		gui.text(182,52,"6,3,2,4",0x00FF00FF)
		gui.text(210,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(264,44,S.vsavscriptv2.move_names.GEMS_ANGER,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(256,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF871C) > 0 then
		gui.text(256,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(256,52,"6",0x00FF00FF)
		gui.text(260,52,",3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(256,52,"6,3",0x00FF00FF)
		gui.text(268,52,",2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(256,52,"6,3,2",0x00FF00FF)
		gui.text(276,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x08 then
		gui.text(256,52,"6,3,2,4",0x00FF00FF)
		gui.text(284,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(324,44,S.vsavscriptv2.move_names.TRICK_FISH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8749) == 0x00 then
		gui.text(320,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0112 and memory.readbyte(0xFF874C) > 0 then
		gui.text(320,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8749) == 0x02 then
		gui.text(320,52,"6",0x00FF00FF)
		gui.text(324,52,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8749) == 0x04 then
		gui.text(320,52,"6,2",0x00FF00FF)
		gui.text(332,52,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8749) == 0x06 then
		gui.text(320,52,"6,2,3",0x00FF00FF)
		gui.text(340,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(58,64,S.vsavscriptv2.move_names.WATER_JAIL,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8741) == 0x00 then
		gui.text(58,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF8744) > 0 then
		gui.text(58,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8741) == 0x02 then
		gui.text(58,72,"6",0x00FF00FF)
		gui.text(62,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x04 then
		gui.text(58,72,"6,2",0x00FF00FF)
		gui.text(70,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x06 then
		gui.text(58,72,"6,2,3",0x00FF00FF)
		gui.text(78,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
		
	gui.text(112,64,S.vsavscriptv2.move_names.AQUA_SPREAD_P,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(120,72,"6,3,2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF872C) > 0 then
		gui.text(120,72,"6,3,2 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(120,72,"6",0x00FF00FF)
		gui.text(124,72,",3,2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(120,72,"6,3",0x00FF00FF)
		gui.text(132,72,",2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(120,72,"6,3,2",0x00FF00FF)
		gui.text(140,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
		
	gui.text(180,64,S.vsavscriptv2.move_names.AQUA_SPREAD_K,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(188,72,"6,3,2 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF8724) > 0 then
		gui.text(188,72,"6,3,2 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(188,72,"6",0x00FF00FF)
		gui.text(192,72,",3,2 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(188,72,"6,3",0x00FF00FF)
		gui.text(200,72,",2 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(188,72,"6,3,2",0x00FF00FF)
		gui.text(208,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	gui.text(254,64,S.vsavscriptv2.move_names.SEA_RAGE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(246,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF873C) > 0 then
		gui.text(246,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(246,72,"4",0x00FF00FF)
		gui.text(250,72,",1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(246,72,"4,1",0x00FF00FF)
		gui.text(258,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(246,72,"4,1,2",0x00FF00FF)
		gui.text(266,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8739) == 0x08 then
		gui.text(246,72,"4,1,2,3",0x00FF00FF)
		gui.text(274,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
		
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x0A then
	--Sasquatch
	gui.text(68,44,S.vsavscriptv2.move_names.BIG_BRUNCH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(58,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF8714) > 0 then
		gui.text(58,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(58,52,"6",0x00FF00FF)
		gui.text(62,52,",3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(58,52,"6,3",0x00FF00FF)
		gui.text(70,52,",2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(58,52,"6,3,2",0x00FF00FF)
		gui.text(78,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x08 then
		gui.text(58,52,"6,3,2,4",0x00FF00FF)
		gui.text(86,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(126,44,S.vsavscriptv2.move_names.BIG_SWING,fontcolor1,fontcolor2)
		gui.box(124,52,162,54,0x00000000,0x000000FF)
		gui.text(124,55,"360 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
			if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF871C) > 0 then
		gui.text(124,55,"360 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
			if memory.readbyte(0xFF8718) == 0x02 then
		gui.box(124,52,133.5,54,0xFF0000FF,0x000000FF)
			
		elseif memory.readbyte(0xFF8718) == 0x04 then
		gui.box(124,52,143,54,0xFF6600FF,0x000000FF)
			
		elseif memory.readbyte(0xFF8718) == 0x06 then
		gui.box(124,52,152.5,54,0xFFFF00FF,0x000000FF)
			
		elseif memory.readbyte(0xFF8718) == 0x08 then
		gui.box(124,52,162,54,0x00FF00FF,0x000000FF)
		end
		
	gui.text(180,44,S.vsavscriptv2.move_names.BIG_TYPHOON,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(178,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF870C) > 0 then
		gui.text(178,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(178,52,"6",0x00FF00FF)
		gui.text(182,52,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(178,52,"6,2",0x00FF00FF)
		gui.text(190,52,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(178,52,"6,2,3",0x00FF00FF)
		gui.text(198,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
	
	gui.text(240,44,S.vsavscriptv2.move_names.BIG_BREATH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8739) == 0x00 then
		gui.text(234,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF873C) > 0 then
		gui.text(234,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8739) == 0x02 then
		gui.text(234,52,"2",0x00FF00FF)
		gui.text(238,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x04 then
		gui.text(234,52,"2,3",0x00FF00FF)
		gui.text(246,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8739) == 0x06 then
		gui.text(234,52,"2,3,6",0x00FF00FF)
		gui.text(254,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(302,44,S.vsavscriptv2.move_names.BIG_TOWERS,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(300,52,"2,2 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF8704) > 0 then
		gui.text(300,52,"2,2 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(300,52,"2",0x00FF00FF)
		gui.text(304,52,",2 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(300,52,"2,2",0x00FF00FF)
		gui.text(312,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(68,64,S.vsavscriptv2.move_names.BIG_BLOW,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8741) == 0x00 then
		gui.text(58,72,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
			if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF8744) > 0 then
			gui.text(58,72,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
			end	
		elseif memory.readbyte(0xFF8741) == 0x02 then
		gui.text(58,72,"6",0x00FF00FF)
		gui.text(62,72,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x04 then
		gui.text(58,72,"6,2",0x00FF00FF)
		gui.text(70,72,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8741) == 0x06 then
		gui.text(58,72,"6,2,3",0x00FF00FF)
		gui.text(78,72," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(120,64,S.vsavscriptv2.move_names.BIG_SLEDGE,fontcolor1,fontcolor2)
		gui.box(120,72,158,74,0x00000000,0x000000FF)
		gui.text(122,75,"720 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF874C) > 0 then
		gui.text(122,75,"720 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		if memory.readbyte(0xFF8748) == 0x02 then
		gui.box(120,72,129.5,74,0xFF0000FF,0x000000FF)
		
		elseif memory.readbyte(0xFF8748) == 0x04 then
		gui.box(120,72,139,74,0xFF0000FF,0x000000FF)
			
		elseif memory.readbyte(0xFF8748) == 0x06 then
		gui.box(120,72,148.5,74,0x44FF00FF,0x000000FF)
			
		elseif memory.readbyte(0xFF8748) == 0x08 then
		gui.box(120,72,158,74,0x00FF00FF,0x000000FF)
		end
		
	gui.text(174,64,S.vsavscriptv2.move_names.BIG_FREEZER,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(172,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF8724) > 0 then
		gui.text(172,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(172,72,"4",0x00FF00FF)
		gui.text(176,72,",1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(172,72,"4,1",0x00FF00FF)
		gui.text(184,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(172,72,"4,1,2",0x00FF00FF)
		gui.text(192,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x08 then
		gui.text(172,72,"4,1,2,3",0x00FF00FF)
		gui.text(200,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		end

	gui.text(234,64,S.vsavscriptv2.move_names.BIG_EISBAHN,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(232,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0112 and memory.readbyte(0xFF872C) > 0 then
		gui.text(232,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(232,72,"4",0x00FF00FF)
		gui.text(236,72,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(232,72,"4,1",0x00FF00FF)
		gui.text(244,72,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(232,72,"4,1,2",0x00FF00FF)
		gui.text(252,72,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x08 then
		gui.text(232,72,"4,1,2,3",0x00FF00FF)
		gui.text(260,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		end
		
	gui.text(318,64,S.vsavscriptv2.move_names.BANANA,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(294,72,"4,1,2,3,6 + "..S.vsavscriptv2.notation.TAUNT,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF872C) > 0 then
		gui.text(294,72,"4,1,2,3,6 + "..S.vsavscriptv2.notation.TAUNT,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(294,72,"4",0x00FF00FF)
		gui.text(298,72,",1,2,3,6 + "..S.vsavscriptv2.notation.TAUNT,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(294,72,"4,1",0x00FF00FF)
		gui.text(306,72,",2,3,6 + "..S.vsavscriptv2.notation.TAUNT,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(294,72,"4,1,2",0x00FF00FF)
		gui.text(314,72,",3,6 + "..S.vsavscriptv2.notation.TAUNT,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x08 then
		gui.text(294,72,"4,1,2,3",0x00FF00FF)
		gui.text(322,72,",6 + "..S.vsavscriptv2.notation.TAUNT,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x0A then
		gui.text(294,72,"4,1,2,3,6",0x00FF00FF)
		gui.text(330,72," + "..S.vsavscriptv2.notation.TAUNT,fontcolor1,fontcolor2)
		
		end
		
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x0C then
	--Q-Bee
	gui.text(78,44,S.vsavscriptv2.move_names.C_R,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(58,52,"4,1,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF871C) > 0 then
		gui.text(58,52,"4,1,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(58,52,"4",0x00FF00FF)
		gui.text(62,52,",1,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(58,52,"4,1",0x00FF00FF)
		gui.text(70,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(58,52,"4,1,2",0x00FF00FF)
		gui.text(78,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x08 then
		gui.text(58,52,"4,1,2,3",0x00FF00FF)
		gui.text(86,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
	
	gui.text(140,44,S.vsavscriptv2.move_names.DELTA_A,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(130,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(130,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(130,52,"2",0x00FF00FF)
		gui.text(134,52,",1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(130,52,"2,1",0x00FF00FF)
		gui.text(142,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(130,52,"2,1,4",0x00FF00FF)
		gui.text(150,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
	
	gui.text(204,44,S.vsavscriptv2.move_names.SXP,fontcolor1,fontcolor2) 
		gui.text(190,52,S.vsavscriptv2.move_names.MASH_KICKS,fontcolor1,fontcolor2)
		-- Box Outlines
		gui.box(190,60,228,63,0x00000000,0x000000FF) --Light
		gui.box(190,64,228,67,0x00000000,0x000000FF) --Medium
		gui.box(190,68,228,71,0x00000000,0x000000FF) --Hard
	--Light
		if memory.readbyte(0xFF870B) == 0x01 then
		gui.box(190,60,199.5,63,0x00ffffFF,0x000000FF)
		
		elseif memory.readbyte(0xFF870B) == 0x02 then
		gui.box(190,60,209,63,0x00ffffFF,0x000000FF)
		
		elseif memory.readbyte(0xFF870B) == 0x03 then
		gui.box(190,60,218.5,63,0x00ffffFF,0x000000FF)
		
		elseif memory.readbyte(0xFF870B) == 0x04 then
		gui.box(190,60,228,63,0x00ffffFF,0x000000FF)
		end
	
	--Medium
		if memory.readbyte(0xFF870D) == 0x01 then
		gui.box(190,64,199.5,67,0xFFff00FF,0x000000FF)
		
		elseif memory.readbyte(0xFF870D) == 0x02 then
		gui.box(190,64,209,67,0xFFff00FF,0x000000FF)
		
		elseif memory.readbyte(0xFF870D) == 0x03 then
		gui.box(190,64,218.5,67,0xFFff00FF,0x000000FF)
		
		elseif memory.readbyte(0xFF870D) == 0x04 then
		gui.box(190,64,228,67,0xFFff00FF,0x000000FF)
		end
	
	--Hard
		if memory.readbyte(0xFF870F) == 0x01 then
		gui.box(190,68,199.5,71,0xFF0000FF,0x000000FF)
		
		elseif memory.readbyte(0xFF870F) == 0x02 then
		gui.box(190,68,209,71,0xFF0000FF,0x000000FF)
		
		elseif memory.readbyte(0xFF870F) == 0x03 then
		gui.box(190,68,218.5,71,0xFF0000FF,0x000000FF)
		
		elseif memory.readbyte(0xFF870F) == 0x04 then
		gui.box(190,68,228,71,0xFF0000FF,0x000000FF)
		end
		
	gui.text(256,44,S.vsavscriptv2.move_names.R_M,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(240,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF8734) > 0 then
		gui.text(240,52,"6,2,3 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(240,52,"6",0x00FF00FF)
		gui.text(244,52,",2,3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(240,52,"6,2",0x00FF00FF)
		gui.text(252,52,",3 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(240,52,"6,2,3",0x00FF00FF)
		gui.text(260,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		end
		
	gui.text(322,44,S.vsavscriptv2.move_names.O_M,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(300,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF8714) > 0 then
		gui.text(300,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(300,52,"6",0x00FF00FF)
		gui.text(304,52,",3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(300,52,"6,3",0x00FF00FF)
		gui.text(312,52,",2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(300,52,"6,3,2",0x00FF00FF)
		gui.text(320,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x08 then
		gui.text(300,52,"6,3,2,4",0x00FF00FF)
		gui.text(328,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
	
		end
	
	gui.text(116,64,S.vsavscriptv2.move_names.QJ,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(100,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF8724) > 0 then
		gui.text(100,72,"6,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(100,72,"6",0x00FF00FF)
		gui.text(104,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(100,72,"6,2",0x00FF00FF)
		gui.text(112,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(100,72,"6,2,3",0x00FF00FF)
		gui.text(120,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		end
		
	gui.text(280,64,S.vsavscriptv2.move_names.B,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(260,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF872C) > 0 then
		gui.text(260,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(260,72,"4",0x00FF00FF)
		gui.text(264,72,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(260,72,"4,1",0x00FF00FF)
		gui.text(272,72,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(260,72,"4,1,2",0x00FF00FF)
		gui.text(280,72,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x08 then
		gui.text(260,72,"4,1,2,3",0x00FF00FF)
		gui.text(288,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x0D then
	--Lei-Lei
	gui.text(70,44,S.vsavscriptv2.move_names.ANKIHOU,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF8704) > 0 then
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(58,52,"2",0x00FF00FF)
		gui.text(62,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(58,52,"2,3",0x00FF00FF)
		gui.text(70,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(58,52,"2,3,6",0x00FF00FF)
		gui.text(78,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
	
	gui.text(128,44,S.vsavscriptv2.move_names.HENKYOUKI,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(120,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF870C) > 0 then
		gui.text(120,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(120,52,"2",0x00FF00FF)
		gui.text(124,52,",1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(120,52,"2,1",0x00FF00FF)
		gui.text(132,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(120,52,"2,1,4",0x00FF00FF)
		gui.text(140,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(190,44,S.vsavscriptv2.move_names.SENPUUBU,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(180,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF8714) > 0 then
		gui.text(180,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(180,52,"6",0x00FF00FF)
		gui.text(184,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(180,52,"6,2",0x00FF00FF)
		gui.text(192,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(180,52,"6,2,3",0x00FF00FF)
		gui.text(200,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
	
	gui.text(250,44,S.vsavscriptv2.move_names.HOUTENGEKI,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(240,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF8724) > 0 then
		gui.text(240,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(240,52,"6",0x00FF00FF)
		gui.text(244,52,",3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(240,52,"6,3",0x00FF00FF)
		gui.text(252,52,",2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(240,52,"6,3,2",0x00FF00FF)
		gui.text(260,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x08 then
		gui.text(240,52,"6,3,2,4",0x00FF00FF)
		gui.text(268,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(316,44,S.vsavscriptv2.move_names.CHIREITOU,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(310,52,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF872C) > 0 then
		gui.text(310,52,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(310,52,"4",0x00FF00FF)
		gui.text(314,52,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(310,52,"4,1",0x00FF00FF)
		gui.text(322,52,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(310,52,"4,1,2",0x00FF00FF)
		gui.text(330,52,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x08 then
		gui.text(310,52,"4,1,2,3",0x00FF00FF)
		gui.text(338,52," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	gui.text(130,64,S.vsavscriptv2.move_names.TENRAIHA,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(120,72,"LK,HK,MP,MP,8",fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF8734) > 0 then
		gui.text(120,72,"LK,HK,MP,MP,8",0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(120,72,"LK",0x00FF00FF)
		gui.text(128,72,",HK,MP,MP,8",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(120,72,"LK,HK",0x00FF00FF)
		gui.text(140,72,",MP,MP,8",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(120,72,"LK,HK,MP",0x00FF00FF)
		gui.text(152,72,",MP,8",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x08 then
		gui.text(120,72,"LK,HK,MP,MP",0x00FF00FF)
		gui.text(164,72,",8",fontcolor1,fontcolor2)
		end
		
	gui.text(252,64,S.vsavscriptv2.move_names.CHUUKADAN,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(246,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010E and memory.readbyte(0xFF871C) > 0 then
		gui.text(246,72,"4,1,2,3 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(246,72,"4",0x00FF00FF)
		gui.text(250,72,",1,2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(246,72,"4,1",0x00FF00FF)
		gui.text(258,72,",2,3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x06 then
		gui.text(246,72,"4,1,2",0x00FF00FF)
		gui.text(266,72,",3 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8719) == 0x08 then
		gui.text(246,72,"4,1,2,3",0x00FF00FF)
		gui.text(274,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
		
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x0E then
	--Lilith
	gui.text(64,44,S.vsavscriptv2.move_names.SOUL_FLASH,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0102 and memory.readbyte(0xFF8704) > 0 or
		memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF8704) > 0 then
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(58,52,"2",0x00FF00FF)
		gui.text(62,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(58,52,"2,3",0x00FF00FF)
		gui.text(70,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(58,52,"2,3,6",0x00FF00FF)
		gui.text(78,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(120,44,S.vsavscriptv2.move_names.SHINING_FLASH,fontcolor1,fontcolor2)
		if memory.readbyte(0xff8711) == 0x00 then
		gui.text(120,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8714) > 0 then
		gui.text(120,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xff8711) == 0x02 then
		gui.text(120,52,"6",0x00FF00FF)
		gui.text(124,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8711) == 0x04 then
		gui.text(120,52,"6,2",0x00FF00FF)
		gui.text(132,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8711) == 0x06 then
		gui.text(120,52,"6,2,3",0x00FF00FF)
		gui.text(140,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(184,44,S.vsavscriptv2.move_names.MERRY_TURN,fontcolor1,fontcolor2)
		if memory.readbyte(0xff8719) == 0x00 then
		gui.text(180,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF871C) > 0 then
		gui.text(180,52,"2,1,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xff8719) == 0x02 then
		gui.text(180,52,"2",0x00FF00FF)
		gui.text(184,52,",1,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8719) == 0x04 then
		gui.text(180,52,"2,1",0x00FF00FF)
		gui.text(192,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8719) == 0x06 then
		gui.text(180,52,"2,1,4",0x00FF00FF)
		gui.text(200,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(240,44,S.vsavscriptv2.move_names.MYSTIC_ARROW,fontcolor1,fontcolor2)
		if memory.readbyte(0xff8731) == 0x00 then
		gui.text(234,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF8734) > 0 then
		gui.text(234,52,"6,3,2,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xff8731) == 0x02 then
		gui.text(234,52,"6",0x00FF00FF)
		gui.text(238,52,",3,2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8731) == 0x04 then
		gui.text(234,52,"6,3",0x00FF00FF)
		gui.text(246,52,",2,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8731) == 0x06 then
		gui.text(234,52,"6,3,2",0x00FF00FF)
		gui.text(254,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8731) == 0x08 then
		gui.text(234,52,"6,3,2,4",0x00FF00FF)
		gui.text(262,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(300,44,S.vsavscriptv2.move_names.GLOOMY_PUPPET_SHOW,fontcolor1,fontcolor2)
		if memory.readbyte(0xff8741) == 0x00 then
		gui.text(312,52,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0116 and memory.readbyte(0xFF8744) > 0 then
		gui.text(312,52,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xff8741) == 0x02 then
		gui.text(312,52,"4",0x00FF00FF)
		gui.text(316,52,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8741) == 0x04 then
		gui.text(312,52,"4,1",0x00FF00FF)
		gui.text(324,52,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8741) == 0x06 then
		gui.text(312,52,"4,1,2",0x00FF00FF)
		gui.text(332,52,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8741) == 0x08 then
		gui.text(312,52,"4,1,2,3",0x00FF00FF)
		gui.text(340,52," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	gui.text(120,64,S.vsavscriptv2.move_names.SPLENDOR_LOVE,fontcolor1,fontcolor2)
		if memory.readbyte(0xff8721) == 0x00 then
		gui.text(126,72,"6,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF8724) > 0 then
		gui.text(126,72,"6,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xff8721) == 0x02 then
		gui.text(126,72,"6",0x00FF00FF)
		gui.text(130,72,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8721) == 0x04 then
		gui.text(126,72,"6,2",0x00FF00FF)
		gui.text(138,72,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8721) == 0x06 then
		gui.text(126,72,"6,2,3",0x00FF00FF)
		gui.text(146,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
		
	gui.text(232,64,S.vsavscriptv2.move_names.LUMINOUS_ILLIUSON,fontcolor1,fontcolor2)
		if memory.readbyte(0xff8749) == 0x00 then
		gui.text(240,72,"LP,LP,6,LK,HP",fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0118 and memory.readbyte(0xFF874C) > 0 then
		gui.text(240,72,"LP,LP,6,LK,HP",0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xff8749) == 0x02 then
		gui.text(240,72,"LP",0x00FF00FF)
		gui.text(248,72,",LP,6,LK,HP",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8749) == 0x04 then
		gui.text(240,72,"LP,LP",0x00FF00FF)
		gui.text(260,72,",6,LK,HP",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8749) == 0x06 then
		gui.text(240,72,"LP,LP,6",0x00FF00FF)
		gui.text(268,72,",LK,HP",fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xff8749) == 0x08 then
		gui.text(240,72,"LP,LP,6,LK",0x00FF00FF)
		gui.text(280,72,",HP",fontcolor1,fontcolor2)
		
		end
		
	p1_projectile = true
	return

elseif memory.readbyte(0xff8782) == 0x0F then
	--Jedah
	gui.text(66,44,S.vsavscriptv2.move_names.DIO_SEHGA,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8701) == 0x00 then
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0100 and memory.readbyte(0xFF8704) > 0 then
		gui.text(58,52,"2,3,6 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8701) == 0x02 then
		gui.text(58,52,"2",0x00FF00FF)
		gui.text(62,52,",3,6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x04 then
		gui.text(58,52,"2,3",0x00FF00FF)
		gui.text(70,52,",6 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8701) == 0x06 then
		gui.text(58,52,"2,3,6",0x00FF00FF)
		gui.text(78,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(124,44,S.vsavscriptv2.move_names.NERO_FATICA,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8729) == 0x00 then
		gui.text(120,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF872C) > 0 then
		gui.text(120,52,"2,1,4 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8729) == 0x02 then
		gui.text(120,52,"2",0x00FF00FF)
		gui.text(124,52,",1,4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x04 then
		gui.text(120,52,"2,1",0x00FF00FF)
		gui.text(132,52,",4 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8729) == 0x06 then
		gui.text(120,52,"2,1,4",0x00FF00FF)
		gui.text(140,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(180,44,S.vsavscriptv2.move_names.IRA_SPINTA_A,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8721) == 0x00 then
		gui.text(180,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010A and memory.readbyte(0xFF8724) > 0 then
		gui.text(180,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8721) == 0x02 then
		gui.text(180,52,"6",0x00FF00FF)
		gui.text(184,52,",3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x04 then
		gui.text(180,52,"6,3",0x00FF00FF)
		gui.text(192,52,",2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x06 then
		gui.text(180,52,"6,3,2",0x00FF00FF)
		gui.text(200,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8721) == 0x08 then
		gui.text(180,52,"6,3,2,4",0x00FF00FF)
		gui.text(208,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(254,44,S.vsavscriptv2.move_names.SPLECIO,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8709) == 0x00 then
		gui.text(242,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0104 and memory.readbyte(0xFF87C) > 0 then
		gui.text(242,52,"6,2,3 + "..S.vsavscriptv2.notation.PUNCH,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8709) == 0x02 then
		gui.text(242,52,"6",0x00FF00FF)
		gui.text(246,52,",2,3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x04 then
		gui.text(242,52,"6,2",0x00FF00FF)
		gui.text(254,52,",3 + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8709) == 0x06 then
		gui.text(242,52,"6,2,3",0x00FF00FF)
		gui.text(262,52," + "..S.vsavscriptv2.notation.PUNCH,fontcolor1,fontcolor2)
		end
		
	gui.text(306,44,S.vsavscriptv2.move_names.SAN_BASSALE,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(300,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0110 and memory.readbyte(0xFF8734) > 0 then
		gui.text(300,52,"6,3,2,4 + "..S.vsavscriptv2.notation.KICK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(300,52,"6",0x00FF00FF)
		gui.text(304,52,",3,2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(300,52,"6,3",0x00FF00FF)
		gui.text(312,52,",2,4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x06 then
		gui.text(300,52,"6,3,2",0x00FF00FF)
		gui.text(320,52,",4 + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x08 then
		gui.text(300,52,"6,3,2,4",0x00FF00FF)
		gui.text(328,52," + "..S.vsavscriptv2.notation.KICK,fontcolor1,fontcolor2)
		end
		
	gui.text(120,64,S.vsavscriptv2.move_names.PROVA_DI_SERVO,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8711) == 0x00 then
		gui.text(124,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0108 and memory.readbyte(0xFF8714) > 0 then
		gui.text(124,72,"4,1,2,3 + "..S.vsavscriptv2.notation.KK,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8711) == 0x02 then
		gui.text(124,72,"4",0x00FF00FF)
		gui.text(128,72,",1,2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8711) == 0x04 then
		gui.text(124,72,"4,1",0x00FF00FF)
		gui.text(136,72,",2,3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x06 then
		gui.text(124,72,"4,1,2",0x00FF00FF)
		gui.text(144,72,",3 + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8711) == 0x08 then
		gui.text(124,72,"4,1,2,3",0x00FF00FF)
		gui.text(152,72," + "..S.vsavscriptv2.notation.KK,fontcolor1,fontcolor2)
		end
	
	gui.text(240,64,S.vsavscriptv2.move_names.FINALE_ROSSO,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8719) == 0x00 then
		gui.text(248,72,"2,2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x0106 and memory.readbyte(0xFF871C) > 0 then
		gui.text(248,72,"2,2 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8719) == 0x02 then
		gui.text(248,72,"2",0x00FF00FF)
		gui.text(252,72,",2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
	
		elseif memory.readbyte(0xFF8719) == 0x04 then
		gui.text(248,72,"2,2",0x00FF00FF)
		gui.text(260,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		end
	
	p1_projectile = true
	return

end
end

------------------------------------------------------------------
--Special Properties
------------------------------------------------------------------
-- Anak's Food
function ate(special)
	local text
	if memory.readword(0xFF84A6) == 0xFFFF then
		text = "None"
	elseif memory.readword(0xff84a6) == 0x0000 then
		text = "Mine"
	elseif memory.readword(0xff84a6) == 0x0200 then
		text = "Missle"
	elseif memory.readword(0xff84a6) == 0x0401 then
		text = S.vsavscriptv2.move_names.CHAOS_FLARE
	elseif memory.readword(0xff84a6) == 0x0B05 then
		text = S.vsavscriptv2.move_names.SOUL_FIST
	elseif memory.readword(0xff84a6) == 0x0C05 then
		text = "Air Soul Fist"
	elseif memory.readword(0xff84a6) == 0x1206 then
		text = S.vsavscriptv2.move_names.ROYAL_JUDGEMENT	
	elseif memory.readword(0xff84a6) == 0x1E09 then
		text = S.vsavscriptv2.move_names.SONIC_WAVE	
	elseif memory.readword(0xff84a6) == 0x2D0D then
		text = "Anki Oh"	
	elseif memory.readword(0xff84a6) == 0x330E then
		text = S.vsavscriptv2.move_names.SOUL_FLASH	
	elseif memory.readword(0xff84a6) == 0x380F then
		text = S.vsavscriptv2.move_names.DIO_SEHGA		
	else
		text = "Unknown"
	end
return text
end

function charaspecfic()
--Anak swallowed projectile.
if memory.readbyte(0xff8782) == 0x06 then
gui.text(34,190,S.vsavscriptv2.ui.ATE_PROJECTILE_PREFIX .. ate())

--Aulbath's Direct Scissors display and check.
elseif memory.readbyte(0xFF8782) == 0x09 and memory.readbyte(0xff87ae) < 0x02 then
gui.text(306,64,S.vsavscriptv2.move_names.DIRECT_SCISSORS,fontcolor1,fontcolor2)
		if memory.readbyte(0xFF8731) == 0x00 then
		gui.text(320,72,"2,2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		if memory.readword(0xFF8505) == 0x010C and memory.readbyte(0xFF8734) > 0 then
		gui.text(320,72,"2,2 + "..S.vsavscriptv2.notation.PP,0x00FF00FF)
		end	
		
		elseif memory.readbyte(0xFF8731) == 0x02 then
		gui.text(320,72,"2",0x00FF00FF)
		gui.text(324,72,",2 + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		elseif memory.readbyte(0xFF8731) == 0x04 then
		gui.text(320,72,"2,2",0x00FF00FF)
		gui.text(332,72," + "..S.vsavscriptv2.notation.PP,fontcolor1,fontcolor2)
		
		end
	
--Lei Lei projectile, There is nothing at the moment.
--elseif memory.readbyte(0xff8782) == 0x0D then
--gui.text(34,190,S.vsavscriptv2.ui.PROJECTILE)


end
end

------------------------------------------------------------------
--Distance Difference
------------------------------------------------------------------

-- ------------------------------------------------------------------
-- --Scrolling Input Display Originally by Dammit9x
-- ------------------------------------------------------------------

iconfile     = "capcom-8.png"  --file containing the icons to be shown

buffersize   = 12     --how many lines to show
margin_p1x   = 0.1   --space from the top of the screen, in tiles, for player 1
margin_p2x   = 3	 --for player 2
margin_y     = 4.5    --space from the left side of the screen, in tiles
timeout      = 240    --how many idle frames until old lines are cleared on the next input
screenwidth = 356

gamekeys = {
	{ set =
		{ "capcom",              fba,       mame },
		{      "l",           "Left",     "Left" },
		{      "r",          "Right",    "Right" },
		{      "u",             "Up",       "Up" },
		{      "d",           "Down",     "Down" },
		{     "ul"},
		{     "ur"},
		{     "dl"},
		{     "dr"},
		{     "LP",     "Weak Punch", "Weak Punch" },
		{     "MP",   "Medium Punch", "Medium Punch" },
		{     "HP",   "Strong Punch", "Strong Punch" },
		{     "LK",      "Weak Kick", "Weak Kick" },
		{     "MK",    "Medium Kick", "Medium Kick" },
		{     "HK",    "Strong Kick", "Strong Kick" },
		{      "S",          "Start",    "Start" },
	}
}

local recordpath =  "scrolling-input" .. "/" .. "framedump" .. "/" --(relative to resourcepath)

require "gd"

local minimum_tile_size, maximum_tile_size = 8, 8
local icon_size, image_icon_size = minimum_tile_size
local thisframe, lastframe, module, keyset, changed = {}, {}
local margin, recording, display, start, effective_width = {}, true, true
local draw = { [1] = true, [2] = true }
local inp  = { [1] =   {}, [2] =   {} }
local idle = { [1] =    0, [2] =    0 }

for m, scheme in ipairs(gamekeys) do --Detect what set to use.
	if string.find(iconfile:lower(), scheme.set[1]:lower()) then
		module = scheme
		for k, emu in pairs(scheme.set) do --Detect what emulator this is.
			if k > 1 and emu then
				keyset = k
				break
			end
		end
		break
	end
end
if not module then error("There's no module available for " .. iconfile, 0) end
if not keyset then error("The '" .. module.set[1] .. "' module isn't prepared for this emulator.", 0) end

----------------------------------------------------------------------------------------------------
-- image-string conversion functions

local function hexdump_to_string(hexdump)
	local str = ""
	for n = 1, hexdump:len(), 2 do
		str = str .. string.char("0x" .. hexdump:sub(n,n+1))
	end
	return str
end

local function string_to_hexdump(str)
	local hexdump = ""
	for n = 1, str:len() do
		hexdump = hexdump .. string.format("%02X",str:sub(n,n):byte())
	end
	return hexdump
end
--example usage:
--local image = gd.createFromPng("image.png")
--local str = image:pngStr()
--local hexdump = string_to_hexdump(str)

local blank_img_hexdump = 
"89504E470D0A1A0A0000000D49484452000000400000002001030000009853ECC700000003504C5445000000A77A3DDA00" ..
"00000174524E530040E6D8660000000D49444154189563601805F8000001200001BFC1B1A80000000049454E44AE426082"
local blank_img_string = hexdump_to_string(blank_img_hexdump)

----------------------------------------------------------------------------------------------------
-- display functions

local function text(x, y, row)
	gui.text(x, y, module[row][1])
end

local function image(x, y, row)
	gui.gdoverlay(x, y, module[row].img)
end

display = image

if not io.open(resourcepath .. iconfile, "rb") then
	print("there Icon file " .. iconfile .. " not found.")
	print("Falling back on text mode.")
	display = text
end
file = io.open(resourcepath .. iconfile, "rb")

local function readimages()
	local scaled_width = icon_size
	if rescale_icons and emu.screenwidth and emu.screenheight then
		scaled_width = icon_size * emu.screenwidth()/emu.screenheight() / (4/3)
	end
	if display == image then
		local sourceimg = gd.createFromPng(resourcepath .. iconfile)
		image_icon_size = sourceimg:sizeX()/2
		for n, key in ipairs(module) do
			tmp = gd.createFromPngStr(blank_img_string)
			gd.copyResampled(tmp, sourceimg, 0, 0, 0,(n-1)*image_icon_size, scaled_width, icon_size, image_icon_size, image_icon_size)
			key.img=tmp:gdStr()
		end
	end
	effective_width = scaled_width
end
readimages()


----------------------------------------------------------------------------------------------------
-- update functions

local function filterinput(p, frame)
	for pressed, state in pairs(joypad.getdown(p)) do --Check current controller state >
		for row, name in pairs(module) do               --but ignore non-gameplay buttons.
			if pressed == name[keyset]
		--Arcade does not distinguish joypads, so inputs must be filtered by "P1" and "P2".
			or pressed == "P" .. p .. " " .. tostring(name[keyset])
		--MAME also has unusual names for the start buttons.
			or pressed == p .. (p == 1 and " Player " or " Players ") .. tostring(name[keyset]) then
				frame[row] = state
				break
			end
		end
	end
end

local function compositeinput(frame)          --Convert individual directions to diagonals.
	for _,dir in pairs({ {1,3,5}, {2,3,6}, {1,4,7}, {2,4,8} }) do --ul, ur, dl, dr
		if frame[dir[1]] and frame[dir[2]] then
			frame[dir[1]], frame[dir[2]], frame[dir[3]] = nil, nil, true
		end
	end
end

local function detectchanges(lastframe, thisframe)
	changed = false
	for key, state in pairs(thisframe) do       --If a key is pressed >
		if lastframe and not lastframe[key] then  --that wasn't pressed last frame >
			changed = true                          --then changes were made.
			break
		end
	end
end

local function updaterecords(player, frame, input)
	if changed then                         --If changes were made >
		if idle[player] < timeout then        --and the player hasn't been idle too long >
			for record = buffersize, 2, -1 do
				input[record] = input[record-1]   --then shift every old record by 1 >
			end
		else
			for record = buffersize, 2, -1 do
				input[record] = nil               --otherwise wipe out the old records.
			end
		end
		idle[player] = 0                      --Reset the idle count >
		input[1] = {}                         --and set current input as record 1 >
		local index = 1
		for row, name in ipairs(module) do    --but the order must not deviate from gamekeys.
			for key, state in pairs(frame) do
				if key == row then
					input[1][index] = row
					index = index+1
					break
				end
			end
		end
	else
		idle[player] = idle[player]+1         --Increment the idle count if nothing changed.
	end
end

--------------------
--Evil Dragon Check
--------------------
function checked()
-- if memory.readbyte(0xff8b82) == 0x12 then
-- 	error"Why are you using this character? He's exactly the same as regular Gallon"
-- elseif memory.readbyte(0xff8782) == 0x12 then
-- 	error"Why are you using this character? He's exactly the same as regular Gallon"
-- end
end

---------------------------------------------------
--Cheats
---------------------------------------------------
function timer()
	memory.writebyte(0xff8109, 0x63)
	memory.writebyte(0xFF8509, 0x63)
	memory.writebyte(0xFF8909, 0x63)
end

function p1life()
	if memory.readword(0xff8452) <= 28 then
	memory.writeword(0xff8450,0x0090)
	memory.writeword(0xff8452,0x0090)
	end
end

function p2life()
	if memory.readword(0xff8852) <= 28 then
	memory.writeword(0xff8850,0x0090)
	memory.writeword(0xff8852,0x0090)
	end
end

vsavScriptModule = {
    ["registerAfter"] = function()
		margin[1] = margin_p1x*effective_width
		margin[2] = (emu.screenwidth and emu.screenwidth() or screenwidth)  - margin_p2x*effective_width
		margin[3] = margin_y*icon_size
		for player = 1, 2 do
			thisframe = {}
			filterinput(player, thisframe)
			compositeinput(thisframe)
			detectchanges(lastframe[player], thisframe)
			updaterecords(player, thisframe, inp[player])
			lastframe[player] = thisframe
		end
	end,
	["registerSave"] = function(slot)
		return draw, inp, idle
	end,
	["registerLoad"] = function(slot)
		draw, inp, idle = savestate.loadscriptdata(slot)
		if type(draw) ~= "table" then draw = { [1] = true, [2] = true } end
		if type(inp)  ~= "table" then inp  = { [1] =   {}, [2] =   {} } end
		if type(idle) ~= "table" then idle = { [1] =    0, [2] =    0 } end
	end,
	["guiRegister"] = function()
		if globals.config.options.display_hud == true then
			hud()
		end
	
		projectile_onscreen(hud)
		if globals.config.options.display_movelist == true then
			movelist()
		end 
		if globals.config.options.display_hud == true then
			charaspecfic()
			if draw[2] then
				for line in pairs(inp[2]) do
					for index,row in pairs(inp[2][line]) do
						display(margin[2] + (index-1)*effective_width, margin[3] + (line-1)*icon_size, row)
					end
				end
			end
		end
	end,
	["runCheats"] = function()
		p1life()
		-- p2life()
		checked()
		timer()
	end
}
return vsavScriptModule