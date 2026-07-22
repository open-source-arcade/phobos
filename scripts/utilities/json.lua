-- Generic JSON file I/O (built on the vendored dkjson).

local json = require './scripts/vendor/dkjson'
local S = require './scripts/i18n/strings'

local function read_object_from_json_file(_file_path)
	local _f = io.open(_file_path, "r")
	if _f == nil then
	  return nil
	end

	local _object
	local _pos, _err
	_object, _pos, _err = json.decode(_f:read("*all"))
	_f:close()

	if (err) then
	  print(string.format(S.utilities.DEBUG_JSON_NOT_FOUND, _file_path, _err))
	end

	return _object
  end

  local function write_object_to_json_file(_object, _file_path)
	local _f = io.open(_file_path, "w")
	if _f == nil then
	  return false
	end

	local _str = json.encode(_object, { indent = true })
	_f:write(_str)
	_f:close()

	return true
end

return {
    read_object_from_json_file = read_object_from_json_file,
    write_object_to_json_file = write_object_to_json_file,
}
