--- tests/support/metrics/aggregator_world.lua

--- ==============================================================================
--- MODULE: A Fresh Aggregator
--- DESCRIPTION:
--- Runs a test against the real aggregator, initialized and holding nothing, with
--- the modules it asks the rest of the driver for replaced.
--- ==============================================================================

local helpers = require("tests.helpers")

local RELOADED = {
	"metrics.engine.aggregator.aggregator", "metrics.engine.aggregator.events",
	"metrics.engine.aggregator.core", "metrics.engine.aggregator.state",
	"metrics.engine.aggregator.physical", "metrics.engine.aggregator.sql",
	"metrics.adapters.saved_context", "core.logger.engine.logger", "core.timing.engine.timings",
	"metrics.engine.reader.export", "metrics.engine.journal.sqlite_writer",
}

--- @param body function Receives the aggregator and its state.
return function(body)
	helpers.with_fresh_modules(RELOADED, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["metrics.engine.reader.export"] = { init = function() end,
			get_native_app_category = function() return "Development" end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = { get_db = function() return nil end }
		local aggregator = helpers.load_with_stubs("metrics.engine.aggregator.aggregator")
		aggregator.init({ device_id = "probe" })
		body(aggregator, require("metrics.engine.aggregator.state"))
	end)
end
