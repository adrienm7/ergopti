--- _shared/settings/engine/program_parameter.lua

--- Validates a private executable and literal argv without interpreting shell text.
local Json = require("core.text.engine.json")
local Unicode = require("core.lifecycle.engine.compat.utf8")
local TableUtil = require("core.text.engine.table_util")
local function clean(value)
	return type(value) == "string" and not value:find("%z") and Unicode.len(value) ~= nil
end
local M = {}

-- The caller names its executable path syntax; no driver identity is read here.
local EXECUTABLE_SYNTAXES = {
	windows = function(executable)
		return (executable:match("^%a:[/\\]") or executable:match("^\\\\[^\\/]+\\[^\\/]+\\.")) ~= nil
			and not executable:match("^\\\\[?.]\\")
	end,
	posix = function(executable) return executable:sub(1, 1) == "/" end,
}

--- Decodes one versioned binding value without borrowing native availability.
--- @param value any Persisted scalar JSON value.
--- @param syntax string Executable path syntax: windows or posix.
--- @return table|nil program Detached executable and argument vector.
function M.parse(value, syntax)
	local accepts = EXECUTABLE_SYNTAXES[syntax]
	if type(value) ~= "string" or not accepts then return nil end
	local ok, data = pcall(Json.decode_lossless, value)
	if not ok or type(data) ~= "table" then return nil end
	-- Three fields with these three checked below leave room for no other.
	if TableUtil.count(data) ~= 3 or data.version ~= 1 then return nil end
	local executable = data.executable
	if not clean(executable) or not accepts(executable) then return nil end
	if not Json.is_array(data.arguments) then return nil end
	local arguments = {}
	for index, argument in ipairs(data.arguments) do
		if not clean(argument) then return nil end
		arguments[index] = argument
	end
	return { executable = executable, arguments = arguments }
end

return M
