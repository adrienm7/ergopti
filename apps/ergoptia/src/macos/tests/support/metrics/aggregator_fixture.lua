--- tests/support/metrics/aggregator_fixture.lua

--- ==============================================================================
--- MODULE: Aggregator Fixture
--- DESCRIPTION:
--- Loads a fresh aggregator over a logger that records every line, with no
--- database of its own: a test hands flush() the handle it wants to answer.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = {
	"metrics.engine.aggregator.aggregator", "metrics.engine.aggregator.events",
	"metrics.engine.aggregator.core", "metrics.engine.aggregator.state",
	"metrics.engine.aggregator.physical", "metrics.engine.aggregator.sql",
	"core.logger.engine.logger", "metrics.engine.reader.export", "metrics.engine.journal.sqlite_writer",
}

--- @param options table { uninitialised = boolean|nil }
--- @param body function Receives the aggregator and the world { state, logs, core }.
return function(options, body)
	helpers.with_fresh_modules(SLOTS, function()
		local world = { logs = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(_, message, ...)
				world.logs[#world.logs + 1] = { level = level, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["metrics.engine.reader.export"] = { init = function() end,
			get_native_app_category = function() return "Development" end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = { get_db = function() return nil end }
		local aggregator = helpers.load_with_stubs("metrics.engine.aggregator.aggregator")
		if not options.uninitialised then aggregator.init({ device_id = "probe" }) end
		world.state = require("metrics.engine.aggregator.state")
		world.core = require("metrics.engine.aggregator.core")
		body(aggregator, world)
	end)
end
