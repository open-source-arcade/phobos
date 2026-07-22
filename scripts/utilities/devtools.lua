-- Dev/debug tools -- not named debug.lua deliberately: dkjson.lua has a
-- genuine bare require("debug") for the stdlib, kept distinct to avoid
-- any doubt about which "debug" a require resolves to.

local format = require './scripts/utilities/format'

-- Migrated from vsav_training_master_script.lua. No callers anywhere in
-- the codebase (kept for compatibility since it's exported).
local function script_path()
	local str = debug.getinfo(2, "S").source:sub(2)
	return str:match("(.*[/\\])")
end

local last_frame_data = nil
local function printRamAddresses(start_addr, end_addr)
	local current_frame_data = {}
	for i = start_addr, end_addr, 1 do
		current_frame_data[format.to_hex(i)] = memory.readbyte(i)
	end
	local diffs = {}
	if last_frame_data ~= nil then
		for k,v in pairs(current_frame_data) do
			if last_frame_data[k] ~= current_frame_data[k] then
				diffs[k] = v
			end
		end
		print("\t",last_frame_data["frame"], "\t", emu.framecount())

	end
	for k,v in pairs(diffs) do
		print(k,"\t", v,"\t", last_frame_data[k], "\n")
	end

	last_frame_data = current_frame_data
	last_frame_data["frame"] = emu.framecount()
end

return {
    script_path = script_path,
    printRamAddresses = printRamAddresses,
}
