--- tests/unit/metrics/engine/aggregation/test_aggregator_start_report.lua

--- What the log says about the start of the aggregator, under its own name: a
--- start and its success, a start without device identity, and a second start.
local helpers = require("tests.helpers")

local OWNERS = {
	"metrics.engine.aggregator.aggregator", "metrics.engine.aggregator.events",
	"metrics.engine.aggregator.core", "metrics.engine.aggregator.state",
	"metrics.engine.aggregator.physical", "metrics.engine.aggregator.sql",
	"core.logger.engine.logger", "metrics.engine.reader.export", "metrics.engine.journal.sqlite_writer",
}
local LEVELS = { "start", "success", "warn", "error" }

--- Starts a fresh aggregator with each receipt in turn.
--- @return table lines { level, tag } of every line, in order.
--- @return table state The aggregator's state afterwards.
local function start_with(receipts)
	return helpers.with_fresh_modules(OWNERS, function()
		local lines = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs(LEVELS) do
			logger[level] = function(tag) lines[#lines + 1] = { level, tag } end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["metrics.engine.reader.export"] = { init = function() end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = { get_db = function() return nil end }
		local aggregator = helpers.load_with_stubs("metrics.engine.aggregator.aggregator")
		lines = {}
		for _, receipt in ipairs(receipts) do aggregator.init(receipt) end
		return lines, require("metrics.engine.aggregator.state")
	end)
end

helpers.describe("aggregator: what its start reports", function()
	helpers.it("pairs a start with its success", function()
		local lines, state = start_with({ { device_id = "probe" } })
		helpers.assert_eq(lines, { { "start", "keystats.aggregator" }, { "success", "keystats.aggregator" } })
		helpers.assert_eq(state.device_id, "probe")
	end)

	helpers.it("reports an error without a device identity and stays off", function()
		local lines, state = start_with({ {} })
		helpers.assert_eq(lines, { { "start", "keystats.aggregator" }, { "error", "keystats.aggregator" } })
		helpers.assert_true(not state.initialized)
	end)

	helpers.it("warns about a second start and keeps the first identity", function()
		local lines, state = start_with({ { device_id = "first" }, { device_id = "second" } })
		helpers.assert_eq(lines[4], { "warn", "keystats.aggregator" })
		helpers.assert_eq(#lines, 4)
		helpers.assert_eq(state.device_id, "first")
	end)
end)
