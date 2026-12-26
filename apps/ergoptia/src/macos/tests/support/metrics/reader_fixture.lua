--- tests/support/metrics/reader_fixture.lua

--- ==============================================================================
--- MODULE: SQLite Reader Fixture
--- DESCRIPTION:
--- Loads the metrics reader over a scripted database that records every
--- statement and every close, and can refuse to open or to answer.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "metrics.engine.reader.sqlite_reader", "metrics.engine.queries", "core.logger.engine.logger" }

--- The database whose statements answer what `rows_for` chooses.
local function database(world, rows_for)
	return {
		exec = function() return 0 end,
		close = function() world.closed = world.closed + 1 end,
		nrows = function(_, sql)
			table.insert(world.sql, sql)
			if world.refuse and sql:find(world.refuse, 1, true) then error("refused " .. world.refuse) end
			local rows = rows_for(world, sql)
			local index = 0
			return function() index = index + 1 return rows[index] end
		end,
	}
end

--- @param world table { rows, refuse = fragment|nil, no_db = boolean|nil }
--- @param rows_for function Receives the world and a statement, returns its rows.
--- @param body function Receives the reader.
return function(world, rows_for, body)
	world.sql, world.closed = {}, 0
	helpers.with_fresh_modules(MODULES, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["metrics.engine.queries"] = { render = function(name, _, params)
			params = params or {}
			return "<" .. name .. ":" .. (params.table or "") .. ">" .. (params.where or "")
		end }
		body(helpers.load_with_stubs("metrics.engine.reader.sqlite_reader", { sqlite3 = {
			OPEN_READONLY = 1,
			open = function()
				if world.no_db then return nil, "locked" end
				return database(world, rows_for)
			end,
		} }))
	end)
end
