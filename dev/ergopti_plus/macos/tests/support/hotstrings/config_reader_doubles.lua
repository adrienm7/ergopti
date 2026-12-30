--- tests/support/hotstrings/config_reader_doubles.lua

--- ==============================================================================
--- MODULE: Config Reader Doubles
--- DESCRIPTION:
--- The TOML reader and message collector the category configuration and dynamic
--- rules cases share: a path the world names answers from memory, any other from
--- the real reader.
--- ==============================================================================

local M = {}

--- A logger method that keeps every formatted message.
--- @param list table Receives the messages.
--- @return function method
function M.collect(list)
	return function(_, message, ...) list[#list + 1] = string.format(message, ...) end
end

--- A TOML reader answering the world's files, counting each read of them.
--- @param world table { files = { [path] = data|"throw"|"uncommitted"|"nothing" }|nil, reads }
--- @return table reader
function M.toml_reader(world)
	local real = require("core.text.engine.toml.reader")
	return setmetatable({ parse = function(path, ...)
		local data = (world.files or {})[path]
		if data == nil then return real.parse(path, ...) end
		world.reads[path] = (world.reads[path] or 0) + 1
		if data == "throw" then error("broken") end
		if data == "uncommitted" then return { meta = {}, sections = {} }, false end
		if data == "nothing" then return nil, true end
		return data, true
	end }, { __index = real })
end

return M
