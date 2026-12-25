--- tests/support/apps/module_overrides.lua

--- ==============================================================================
--- MODULE: Named Module Overrides
--- DESCRIPTION:
--- Runs a body with chosen package.loaded entries replaced or refused, then puts
--- exactly those entries back, even when the body raises.
--- ==============================================================================

local M = {}

--- Replaces one module, or refuses its require when the value is false.
local function install(name, value)
	if value ~= false then
		package.loaded[name] = value
		return
	end
	package.loaded[name] = nil
	package.preload[name] = function() error("unavailable: " .. name) end
end

--- Runs the body over the overrides.
--- @param modules table name -> value; false refuses the require.
--- @param body function Scenario.
function M.with(modules, body)
	local previous = {}
	for name, value in pairs(modules) do
		previous[name] = { loaded = package.loaded[name], preload = package.preload[name] }
		install(name, value)
	end
	local ok, err = pcall(body)
	for name, entry in pairs(previous) do package.loaded[name], package.preload[name] = entry.loaded, entry.preload end
	if not ok then error(err, 0) end
end

return M
