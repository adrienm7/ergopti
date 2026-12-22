--- tests/support/ai/engine/module_doubles.lua

--- ==============================================================================
--- MODULE: Module Doubles For One Subject
--- DESCRIPTION:
--- Replaces the modules a freshly loaded subject resolves at require time, then
--- puts back what was loaded before and unloads the subject.
--- ==============================================================================

local M = {}

--- The doubles of one subject module.
--- @param subject string Module name, unloaded by restore().
--- @return table doubles { replace(name, value), restore() }
function M.new(subject)
	local held, doubles = {}, {}
	function doubles.replace(name, value)
		held[name] = package.loaded[name] or false
		package.loaded[name] = value
	end
	function doubles.restore()
		for name, value in pairs(held) do package.loaded[name] = value ~= false and value or nil end
		held = {}
		package.loaded[subject] = nil
	end
	return doubles
end

return M
