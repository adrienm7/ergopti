--- tests/unit/core/timing/engine/test_timings_binding.lua

--- ==============================================================================
--- MODULE: Shared Timings Binding Tests
--- DESCRIPTION:
--- The Linux reader hands the shared registry this driver's own parts: the
--- resolver that knows the installed layout, the timed TOML parser and the
--- logger, at the level the field log keeps.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE, READER, PATHS = "core.timing.engine.timings", "core.text.engine.toml.reader", "core.fs.engine.paths"

helpers.describe("shared timings binding", function()
	helpers.it("reads the registry through the driver's resolver and its TOML parser, and reports the load", function()
		local restore = helpers.keep_loaded({ MODULE, READER, PATHS })
		local Logger = require("core.logger.engine.shim")
		local native_info, reported, asked = Logger.info, {}, {}
		Logger.info = function(tag) reported[#reported + 1] = tag end
		package.loaded[PATHS] = { shared = function(rel) asked.rel = rel; return "/shared/" .. rel end }
		package.loaded[READER] = { parse = function(path) asked.path = path; return { sections = {
			box = { wait_ms = 1500 },
			-- tests/support/core/native_patience.lua raises this entry in every load.
			keystats = { sqlite_operation_timeout_ms = 1000 },
		} } end }
		local ok, failure = pcall(function()
			package.loaded[MODULE] = nil
			local timings = require(MODULE)
			helpers.assert_eq(asked, {
				rel = "core/timing/data/constants.toml", path = "/shared/core/timing/data/constants.toml",
			})
			helpers.assert_eq({ timings.ms("box", "wait_ms"), timings.sec("box", "wait_ms") }, { 1500, 1.5 })
			helpers.assert_eq(reported, { "timings" })
		end)
		Logger.info = native_info
		restore()
		if not ok then error(failure, 0) end
	end)

	helpers.it("names the missing parser of a broken install", function()
		local restore = helpers.keep_loaded({ MODULE })
		local ok, failure = pcall(helpers.load_module_with_dependency, MODULE, READER, false)
		restore()
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "[timings] " .. READER .. " not available")
	end)
end)
