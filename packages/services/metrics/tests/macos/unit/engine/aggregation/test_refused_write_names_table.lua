--- tests/unit/metrics/engine/aggregation/test_refused_write_names_table.lua

--- ==============================================================================
--- MODULE: A Refused Aggregate Write Names Its Table
--- DESCRIPTION:
--- The log line of a refused write names a table. An application whose name holds
--- a word of SQL must not get a word of its name into the log.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("a refused cleanup of the window titles", function()
	helpers.it("names the table, never a word of the application's name", function()
		helpers.with_fresh_modules({ "metrics.engine.aggregator.sql", "core.logger.engine.logger",
			"metrics.engine.reader.export", "metrics.engine.journal.sqlite_writer" }, function()
			local lines, logger = {}, helpers.make_logger_stub()
			logger.error = function(_, text, ...) lines[#lines + 1] = string.format(text, ...) end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["metrics.engine.reader.export"] = { get_native_app_category = function() return "x" end }
			package.loaded["metrics.engine.journal.sqlite_writer"] = { get_db = function() end }
			local Sql = helpers.load_with_stubs("metrics.engine.aggregator.sql")
			local State = require("metrics.engine.aggregator.state")
			local Core = require("metrics.engine.aggregator.core")
			local required, batch, device = Core.require_init, State.agg_batch, State.device_id
			Core.require_init = function() return true end
			State.device_id = "d"
			State.agg_batch = setmetatable({ titles = { k = { date = "2026-01-02", app = "UPDATE Manager", title = "t",
				c = 1, ms = 1 } }, ngram = {}, sc_ngram = {} }, { __index = function() return {} end })
			local db = { exec = function(_, sql) return sql:find("^DELETE") and 1 or 0 end, errmsg = function() return "busy" end }
			local ran, failure = pcall(Sql.flush, db)
			Core.require_init, State.agg_batch, State.device_id = required, batch, device
			helpers.assert_true(ran, tostring(failure))
			helpers.assert_eq(lines, { "exec failed on 'agg_app_day_titles': busy." })
		end)
	end)
end)
