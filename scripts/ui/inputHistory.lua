local S = require 'scripts.i18n.strings'
local Reactive = require 'scripts.core.reactive'

require "gd"
local img_1_dir = gd.createFromPng("images/1_dir.png"):gdStr()
local img_2_dir = gd.createFromPng("images/2_dir.png"):gdStr()
local img_3_dir = gd.createFromPng("images/3_dir.png"):gdStr()
local img_4_dir = gd.createFromPng("images/4_dir.png"):gdStr()
local img_5_dir = gd.createFromPng("images/5_dir.png"):gdStr()
local img_6_dir = gd.createFromPng("images/6_dir.png"):gdStr()
local img_7_dir = gd.createFromPng("images/7_dir.png"):gdStr()
local img_8_dir = gd.createFromPng("images/8_dir.png"):gdStr()
local img_9_dir = gd.createFromPng("images/9_dir.png"):gdStr()
local img_L_button = gd.createFromPng("images/L_button.png"):gdStr()
local img_M_button = gd.createFromPng("images/M_button.png"):gdStr()
local img_H_button = gd.createFromPng("images/H_button.png"):gdStr()
local img_no_button = gd.createFromPng("images/no_button.png"):gdStr()
local img_dir = {
img_1_dir,
img_2_dir,
img_3_dir,
img_4_dir,
img_5_dir,
img_6_dir,
img_7_dir,
img_8_dir,
img_9_dir
}
local input_history_size_max = 80

-- Pushed once per recorded (deduped) P1/P2 input change -- rawStateService.lua
-- subscribes to the P1 stream for its console input log. Frameskip doesn't
-- lose precision here: VSAV's own frameskip (training_settings.game_speed,
-- see scripts/trainers/vsav-test-menu.lua) runs the game's logic twice per
-- displayed frame but freezes controller input across the skipped tick, so
-- a once-per-displayed-frame read (this file's cadence) already sees the
-- true value. See project memory / fbneo docs/windowing-gui-layers-notes.md
-- for the one place this genuinely does cost precision: game-internal
-- timers (e.g. the GC timer below), which decrement once per internal tick
-- and so can jump by 2 between reads during a skip cycle -- not fixable
-- Lua-side, tracked there as a native-hook TODO instead.
local p1_input_history_producer = Reactive.Stream.new(100)
local p2_input_history_producer = Reactive.Stream.new(100)

local frame_number = 0

-- Scratch entry reused for the once-per-frame "did the input actually
-- change?" test. Almost every frame records nothing (the stick is idle or
-- a button is simply still held), so allocating a throwaway entry table +
-- nested buttons table per player per frame was pure garbage: measured at
-- 205 KB per 600 completely idle frames, i.e. ~20 KB/s of GC churn with
-- nobody touching the controls. Only a genuine change allocates a keeper.
local scratch_entry = { buttons = {} }

local function fill_input_history_entry(_out, _prefix, _input)
  local _up = _input[_prefix.." Up"]
  local _down = _input[_prefix.." Down"]
  local _left = _input[_prefix.." Left"]
  local _right = _input[_prefix.." Right"]
  local _direction = 5
  if _down then
    if _left then _direction = 1
    elseif _right then _direction = 3
    else _direction = 2 end
  elseif _up then
    if _left then _direction = 7
    elseif _right then _direction = 9
    else _direction = 8 end
  else
    if _left then _direction = 4
    elseif _right then _direction = 6
    else _direction = 5 end
  end


  _out.frame = frame_number
  _out.direction = _direction
  local _b = _out.buttons
  _b[1] = _input[_prefix.." Weak Punch"]
  _b[2] = _input[_prefix.." Medium Punch"]
  _b[3] = _input[_prefix.." Strong Punch"]
  _b[4] = _input[_prefix.." Weak Kick"]
  _b[5] = _input[_prefix.." Medium Kick"]
  _b[6] = _input[_prefix.." Strong Kick"]
  _out.gc_event = globals.ui.gc_event
  return _out
end

-- The scratch is overwritten next frame, so anything that outlives this
-- frame -- the on-screen ring, and whatever subscribers do with the
-- stream push -- must get its own table.
local function copy_input_history_entry(_e)
  local _b = _e.buttons
  return {
    frame = _e.frame,
    direction = _e.direction,
    buttons = { _b[1], _b[2], _b[3], _b[4], _b[5], _b[6] },
    gc_event = _e.gc_event,
  }
end


local function is_input_history_entry_equal(_a, _b)
  if (_a.direction ~= _b.direction) then return false end
  if (_a.buttons[1] ~= _b.buttons[1]) then return false end
  if (_a.buttons[2] ~= _b.buttons[2]) then return false end
  if (_a.buttons[3] ~= _b.buttons[3]) then return false end
  if (_a.buttons[4] ~= _b.buttons[4]) then return false end
  if (_a.buttons[5] ~= _b.buttons[5]) then return false end
  if (_a.buttons[6] ~= _b.buttons[6]) then return false end
  if globals.config.options and globals.config.options.show_gc_trainer == true then
    if (_a.gc_event ~= _b.gc_event) then return false end
  end
  return true
end
-- Builds this frame's entry, and if it genuinely differs from the last
-- recorded one (or the history is empty), records it: appends to _history
-- (the on-screen scrolling buffer) and pushes it onto _producer (the
-- cross-module Reactive.Stream, e.g. rawStateService.lua's console log).
local function push_input_entry(_history, _prefix, _producer, _input)
  local _entry = fill_input_history_entry(scratch_entry, _prefix, _input)

  if #_history == 0 or
      (_history[#_history].frame ~= frame_number and
       not is_input_history_entry_equal(_entry, _history[#_history])) then
    local _keep = copy_input_history_entry(_entry)
    _producer(_keep)
    table.insert(_history, _keep)
  end

  while #_history > input_history_size_max do
    table.remove(_history, 1)
  end
end

local function draw_input_history_entry(_entry, _x, _y, color, step)
	local no_buttons =  _entry.buttons[1] == false and
						_entry.buttons[2] == false and
						_entry.buttons[3] == false and
						_entry.buttons[4] == false and
						_entry.buttons[5] == false and
						_entry.buttons[6] == false 

	if globals.config.options.show_gc_trainer == true then 
		if _entry.gc_event == "gc_begin" then
			gui.text(_x + 1 , _y - 9, S.input_history.GC, "#00FF00")
			gui.box(_x + 10, _y - 9, _x + step - 1, _y - 4, "#99EE9977", "#99EE9977")
		elseif _entry.gc_event == "gc_in_progress" then
			gui.box(_x , _y - 9, _x + step - 2, _y - 4, "#99EE9977","#99EE9977")
		elseif _entry.gc_event == "gc_ended" then
			gui.text(_x + 1 , _y - 9, S.input_history.GC, "#FF0000")
    end
  end
	if no_buttons and _entry.direction == 5 then
		gui.text(_x + 1 , _y + 2, S.input_history.IDLE, "#99EE99")
		return;
	elseif no_buttons and _entry.direction ~= 5 then
		gui.image(_x + 2 , _y, img_dir[_entry.direction])
		return;	
	end
  gui.box(_x -1 , _y - 1, _x + 30, _y + 20, color)


  gui.image(_x, _y, img_dir[_entry.direction])

  local _img_LP = img_no_button
  local _img_MP = img_no_button
  local _img_HP = img_no_button
  local _img_LK = img_no_button
  local _img_MK = img_no_button
  local _img_HK = img_no_button
  if _entry.buttons[1] then _img_LP = img_L_button end
  if _entry.buttons[2] then _img_MP = img_M_button end
  if _entry.buttons[3] then _img_HP = img_H_button end
  if _entry.buttons[4] then _img_LK = img_L_button end
  if _entry.buttons[5] then _img_MK = img_M_button end
  if _entry.buttons[6] then _img_HK = img_H_button end

  gui.image(_x + 13, _y, _img_LP)
  gui.image(_x + 18, _y, _img_MP)
  gui.image(_x + 23, _y, _img_HP)
  gui.image(_x + 13, _y + 5, _img_LK)
  gui.image(_x + 18, _y + 5, _img_MK)
  gui.image(_x + 23, _y + 5, _img_HK)
end

local function remove_nedge_events(_history)
	if #_history < 2 then return _history end
	local cleaned_history = {}
	local last_direction = nil
	local last_buttons = {nil, nil, nil, nil, nil, nil}
	for _i = 1, #_history, 1 do
		local current_entry = _history[_i]
		if (current_entry.gc_event ~= "gc_none") then
			table.insert(cleaned_history, current_entry)
			-- if gc/pb occurs, display even if no new button presses
			last_direction = current_entry.direction
			for i = 1,6 do last_buttons[i] = current_entry.buttons[i] end
		else
			-- input event, update last and remove if only neg edge
			local nedge_event = current_entry.direction == last_direction
		        for i = 1,6 do
				if current_entry.buttons[i] and not last_buttons[i] and last_buttons[i] ~= nil then
					nedge_event=false
	                	end
				last_buttons[i] = current_entry.buttons[i]
			end
			last_direction = current_entry.direction
			if nedge_event == false then
				table.insert(cleaned_history, current_entry)
			end
	        end
	end
	return cleaned_history
end

local function draw_input_history(_history, _x, _y, _is_left)
  local _step_x_idle = 22
  local _step_x_both = 38
  local _step_x_dirs_only = 18
  local _step_x_buttons_only = 38

  local num_idle = 0
  local num_buttons_only = 0
  local num_dirs_only = 0
  local num_both = 0

  local _j = 0

  local color = "black"
  local scroll_offset = 0
  if globals.config.options.inp_history_scroll > #_history then
	scroll_offset = #_history
  else
	scroll_offset = globals.config.options.inp_history_scroll
  end
  for _i = #_history - scroll_offset, 1, -1 do
    local _entry = _history[_i]
    local state = nil
    local no_buttons = _entry.buttons[1] == false and
		_entry.buttons[2] == false and
		_entry.buttons[3] == false and
		_entry.buttons[4] == false and
		_entry.buttons[5] == false and
		_entry.buttons[6] == false
	local step = 0
	if no_buttons == false and _entry.direction ~= 5 then
		state = "both"
		step = _step_x_both
		num_both = num_both + 1
  	elseif no_buttons and _entry.direction ~= 5 then 
		state = "directions_only"
		step = _step_x_dirs_only
		num_dirs_only = num_dirs_only + 1
	elseif no_buttons and _entry.direction == 5 then
		state = "idle"
		step = _step_x_idle 
		num_idle = num_idle + 1
	elseif no_buttons == false and _entry.direction == 5 then
		state = "buttons_only"
		step = _step_x_buttons_only
		num_buttons_only = num_buttons_only + 1
	end


	local _current_x =
		_x
		- (num_both  * _step_x_both)
		- (num_idle * _step_x_idle)
		- (num_dirs_only * _step_x_dirs_only)
		- (num_buttons_only * _step_x_buttons_only)


	-- Entries march leftward and _current_x decreases monotonically, so
	-- once one has passed the left edge every older one has too. Without
	-- this, a full 80-entry ring issued 294 gui.image calls per frame and
	-- 246 of them (84%) were entirely off-screen -- and every one of those
	-- costs a texture create + upload in the emulator's overlay layer.
	-- 60px of slack covers the widest entry (box to +43) and its
	-- frame-count label, so nothing visible is ever culled.
	if _current_x < -60 then break end

    local _entry_offset = 0
    if _is_left then _entry_offset = 13 end
    draw_input_history_entry(_entry, _current_x + _entry_offset, _y, color, step)

    local _next_frame = frame_number
    if _i < #_history then
      _next_frame = _history[_i + 1].frame
    end
    local _frame_diff = _next_frame - _entry.frame
    local _text = "-"
    if (_frame_diff < 999) then
      _text = string.format("%d", _frame_diff)
    end

    local _offset = 0
    if _is_left then
      _offset = 8
      if (_frame_diff < 999) then
        if (_frame_diff >= 100) then _offset = 0
        elseif (_frame_diff >= 10) then _offset = 4 end
      end
    else
      _offset = 33
    end
    _j = _j + 1
	local held_length_x = 18
	if state == "idle" then
		held_length_x = 16
	elseif state == "directions_only" then
		held_length_x = 14
	elseif state == "buttons_only" then
		held_length_x = 10
	elseif state == "both" then
		held_length_x = 18
	end
	gui.text(_current_x + held_length_x + _offset, _y + 11, _text, "#62b8d5", 0x101000ff)
  end
end

-- !History

-- !History
local function reset_inp_history_scroll()
    globals.config.options.inp_history_scroll = 0
end
-- globals.ui.gc_event's state machine now lives in
-- scripts/trackers/gc-event-tracker.lua (reacts to whichever player is
-- currently the dummy's block_stun_timer delta instead of polling
-- memory.readbyte directly here) -- the timer decrements once per
-- internal engine tick, not once per displayed frame, so under VSAV's
-- own frameskip (game_speed > 0, see
-- push_input_entry's comment above) it can drop by 2 between reads and a
-- "timer hits exactly 0" transition can be observed a frame late. Not
-- fixable here (no hook below once-per-displayed-frame granularity);
-- tracked as a native-hook TODO in fbneo's docs/windowing-gui-layers-notes.md.

local inpHistoryModule = {
    ["registerStart"] = function()
        return {
            reset_inp_history_scroll = reset_inp_history_scroll,
            draw_input_history_entry = draw_input_history_entry
        }
    end,
    ["registerBefore"] = function(_input)
        frame_number = emu.framecount()

        if globals.ui.show_menu ~= true then
            push_input_entry(globals.ui.input_history[1], "P1", p1_input_history_producer, _input)
            push_input_entry(globals.ui.input_history[2], "P2", p2_input_history_producer, _input)
            return
        end
    end,
    ["guiRegister"] = function(_i)
		local input_underlay_x = 0
		local input_underlay_y = emu.screenheight() - 21
		gui.box(input_underlay_x, input_underlay_y, emu.screenwidth(), input_underlay_y + 25 ,"#00000099", "#00000055")

	local history_draw_candidate = globals.ui.input_history[1]
	if globals.config.options.skip_nedge_displays then
		history_draw_candidate = remove_nedge_events(globals.ui.input_history[1])
	end
        draw_input_history(history_draw_candidate, emu.screenwidth() - 15 + globals.config.options.inp_history_scroll, input_underlay_y + 2, true)
        -- history_draw()
    end,
    ["get_history_p1"] = function()
      return p1_input_history_producer
    end,
    ["get_history_p2"] = function()
      return p2_input_history_producer
    end,
}
return inpHistoryModule
