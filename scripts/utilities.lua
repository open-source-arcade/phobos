--[[
  Barrel module: utilities.lua's contents were split by type into
  scripts/utilities/ (table.lua, format.lua, json.lua, training_data.lua,
  devtools.lua, game_memory.lua). This file just re-assembles the exact
  same export table so every existing `require './scripts/utilities'`
  caller keeps working unchanged -- no other file needed to move.
]]

local tableUtil   = require './scripts/utilities/table'
local format      = require './scripts/utilities/format'
local jsonFile     = require './scripts/utilities/json'
local trainingData = require './scripts/utilities/training_data'
local devtools     = require './scripts/utilities/devtools'
local gameMemory   = require './scripts/utilities/game_memory'

local utilitiesModule = {
    ["script_path"]                = devtools.script_path,
    ["deepcopy"]                   = tableUtil.deepcopy,
    ["copytable"]                  = tableUtil.deepcopy,
    ["save_training_data"]         = trainingData.save_training_data,
    ["load_training_data"]         = trainingData.load_training_data,
    ["do_tables_match"]            = tableUtil.do_tables_match,
    ["to_hex"]                     = format.to_hex,
	["round"]                      = format.round,
    ["read_object_from_json_file"] = jsonFile.read_object_from_json_file,
	["write_object_to_json_file"]  = jsonFile.write_object_to_json_file,
	["get_text_width"]             = format.get_text_width,
	["string_hash"]                = format.string_hash,
	["string_to_color"]			   =  format.string_to_color,
	["tablelength"]                = tableUtil.tablelength,
	["get_character"]			   = gameMemory.get_character,
	["registerStart"]              = function()
		return {
			printRamAddresses = devtools.printRamAddresses,
			disable_taunts = gameMemory.disable_taunts,
		}
	end
}
return utilitiesModule
