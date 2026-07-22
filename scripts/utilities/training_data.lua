-- training_settings.json persistence, built on utilities/json.lua.

local jsonFile = require './scripts/utilities/json'
local S = require './scripts/i18n/strings'

local function save_training_data()
	if not jsonFile.write_object_to_json_file(training_settings, training_settings_file) then
		print(string.format(S.utilities.DEBUG_SAVE_FAILED, training_settings_file))
	end

	globals.state.dummy = globals.state.dummy.refresh_dummy()
end

local function load_training_data()
	local _training_settings = jsonFile.read_object_from_json_file(training_settings_file)
	if _training_settings == nil then
		_training_settings = {}
	end
	for _key, _value in pairs(_training_settings) do
		training_settings[_key] = _value
	end
end

return {
    save_training_data = save_training_data,
    load_training_data = load_training_data,
}
