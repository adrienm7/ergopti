--- tests/support/metrics/replaced.lua

--- ==============================================================================
--- MODULE: Replaced Member
--- DESCRIPTION:
--- Runs a body with one member of a module replaced, then puts it back, so a case
--- can make one port refuse, fail or answer late without another case seeing it.
--- ==============================================================================

--- @param module string|table A module name or the module itself.
--- @param name string The member to replace.
--- @param replacement any
--- @param body function
return function(module, name, replacement, body)
	local owner = type(module) == "table" and module or require(module)
	local previous = owner[name]
	owner[name] = replacement
	local ok, failure = pcall(body)
	owner[name] = previous
	if not ok then error(failure, 0) end
end
