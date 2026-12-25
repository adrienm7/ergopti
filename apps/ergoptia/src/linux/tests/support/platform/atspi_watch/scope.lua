--- tests/support/platform/atspi_watch/scope.lua

--- ==============================================================================
--- MODULE: Scoped Module And Global Substitution
--- DESCRIPTION:
--- Runs one body with some loaded modules and some fields of the standard
--- library replaced, then puts every one of them back, even after an error.
--- ==============================================================================

local M = {}

--- Runs a body with replaced modules and library fields.
--- @param doubles table { modules? = { [name] = value or false to unload it }, fields? = { { owner, key, value }, … } }
--- @param body function fn(), whose first two results are returned.
--- @return any first
--- @return any second
function M.run(doubles, body)
	local restores = {}
	for name, value in pairs(doubles.modules or {}) do
		local before = package.loaded[name]
		restores[#restores + 1] = function() package.loaded[name] = before end
		package.loaded[name] = value or nil
	end
	for _, field in ipairs(doubles.fields or {}) do
		local owner, key, value = field[1], field[2], field[3]
		local before = rawget(owner, key)
		restores[#restores + 1] = function() rawset(owner, key, before) end
		rawset(owner, key, value)
	end
	local ok, first, second = xpcall(body, function(reason)
		return type(reason) == "string" and { text = reason, trace = debug.traceback(reason, 2) } or { raw = reason }
	end)
	for index = #restores, 1, -1 do restores[index]() end
	if not ok then error(first.trace or first.raw, 0) end
	return first, second
end

return M
