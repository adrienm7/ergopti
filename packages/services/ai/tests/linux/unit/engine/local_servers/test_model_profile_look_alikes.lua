--- tests/unit/ai/engine/local_servers/test_model_profile_look_alikes.lua

--- ==============================================================================
--- MODULE: Model Profile Unclosed Shared Files
--- DESCRIPTION:
--- A shared file whose close raised or was refused is not trusted, whatever
--- value the close carries.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.model_profile"
local Doubles = require("tests.support.ai.engine.module_doubles").new(MODULE)
local FILES = {
	["models.json"] = '[{"families":[{"models":[{"name":"shared","parameters":{"total":"2B"}}]}]}]',
	["inference.json"] = '{"profile_recommendation":{"advanced_min_parameters_b":1,"batch_min_parameters_b":8}}',
}

--- Recommends a profile while one shared file closes as told.
--- @param broken string|nil File whose close is replaced.
--- @param close function|nil
--- @return string profile
local function recommended(broken, close)
	local function quiet() end
	Doubles.replace("core.logger.engine.shim", { warn = quiet, error = quiet, info = quiet, debug = quiet })
	Doubles.replace("core.fs.engine.regular_file_reader", { open_source = function(path)
		local name = path:match("[^/]+$")
		return { read = function() return FILES[name] end,
			close = name == broken and close or function() return true end }
	end })
	package.loaded[MODULE] = nil
	local ok, profile = xpcall(function() return require(MODULE).recommend("shared") end, debug.traceback)
	Doubles.restore()
	if not ok then error(profile, 0) end
	return profile
end

helpers.describe("Model profile: a shared file that did not close", function()
	helpers.it("recommends from files that closed", function()
		helpers.assert_eq(recommended(), "advanced")
	end)

	for _, name in ipairs({ "models.json", "inference.json" }) do
		helpers.it("does not trust " .. name .. " when its close raised or was refused", function()
			helpers.assert_eq(recommended(name, function() error("close refused", 0) end), "basic")
			helpers.assert_eq(recommended(name, function() error(true, 0) end), "basic", "a raised true is no acknowledgment")
			helpers.assert_eq(recommended(name, function() return false end), "basic")
		end)
	end
end)
