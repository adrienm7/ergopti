--- tests/support/ai/private_copy.lua

--- ==============================================================================
--- MODULE: Private Module Copy Test Support
--- DESCRIPTION:
--- Loads a private copy of one module over doubles, with a native binding or a
--- recording logger, and restores every replaced entry.
--- ==============================================================================

local helpers = require("tests.helpers")

local function pack(...) return { n = select("#", ...), ... } end

--- Loads a private copy with luv given, or absent.
--- @param module_name string Module to load.
--- @param luv table|nil Native binding double; nil makes the require raise.
--- @return table module
local function load_with_luv(module_name, luv)
	local restore = helpers.keep_loaded({ "luv" })
	local preload = package.preload.luv
	package.loaded.luv = nil
	package.preload.luv = function()
		if luv == nil then error("no native binding") end
		return luv
	end
	local ok, module = pcall(helpers.fresh_module, module_name)
	package.preload.luv = preload
	restore()
	if not ok then error(module, 0) end
	return module
end

--- Runs a body over a private copy whose dependencies and logger are replaced.
--- @param module_name string Module to load.
--- @param levels table Logger variants the module may call.
--- @param doubles table Module name to double.
--- @param body function Receives (module, lines).
local function with_recorded_log(module_name, levels, doubles, body)
	local lines, logger, names = {}, {}, { "core.logger.engine.shim" }
	for _, level in ipairs(levels) do
		logger[level] = function(tag, template, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(template, ...)
		end
	end
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	package.loaded["core.logger.engine.shim"] = logger
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, err = pcall(function() body(helpers.fresh_module(module_name), lines) end)
	restore()
	if not ok then error(err, 0) end
end

return {
	pack = pack,
	load_with_luv = load_with_luv,
	with_recorded_log = with_recorded_log,
}
