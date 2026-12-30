--- tests/support/diagnostics/module_doubles.lua

--- ==============================================================================
--- MODULE: Scoped Module Doubles (Linux diagnostics)
--- DESCRIPTION:
--- Installs package.loaded doubles for one test body and always puts the
--- previous entries back, whether the body passes or raises.
--- ==============================================================================

local M = {}

--- Runs a body with doubles installed.
--- @param doubles table Module name -> value.
--- @param fresh table|nil Module names to load fresh inside the body.
--- @param body function
function M.with(doubles, fresh, body)
	local saved = {}
	local names = {}
	for name in pairs(doubles) do names[#names + 1] = name end
	for _, name in ipairs(fresh or {}) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name] = { package.loaded[name] } end
	for _, name in ipairs(fresh or {}) do package.loaded[name] = nil end
	for name, value in pairs(doubles) do package.loaded[name] = value end
	local ok, err = xpcall(body, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name][1] end
	if not ok then error(err, 0) end
end

--- A logger double recording "level: formatted message" lines.
--- @return table logger, table lines
function M.logger()
	local lines = {}
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence" }) do
		logger[level] = function(_, format, ...)
			lines[#lines + 1] = level .. ": " .. string.format(format, ...)
		end
	end
	return logger, lines
end

return M
