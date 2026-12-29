--- tests/support/metrics/engine/storage/reader_store.lua

--- ==============================================================================
--- MODULE: Dashboard Reader Store Fixture
--- DESCRIPTION:
--- Fills a real statistics store with rows a test writes out, then hands the
--- dashboard reader and the store's path to the test.
---
--- FEATURES & RATIONALE:
--- 1. The rows go in through a separate sqlite3, so the reader is judged on what
---    a store holds, whichever driver or older version wrote it.
--- 2. A store may leave its counters empty: the constraints of the current
---    schema say nothing about a store another version created.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.ledger_store")

local M = {}

M.READER = "metrics.engine.reader.sqlite_reader"

local NO_ROWS = "[]\nERGOPTI_SQL_EXIT_STATUS=0\n"

local function shared_sql(name)
	local handle = assert(io.open(helpers.driver_root() .. "/../_shared/metrics/data/db/" .. name, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Renders one INSERT that fills a table's columns in their declared order.
--- @param name string Table name.
--- @param values table Numbers and strings; the word NULL stays bare.
--- @return string sql
function M.row(name, values)
	local rendered = {}
	for index, value in ipairs(values) do
		local bare = type(value) == "number" or value == "NULL" or value:match("^x'%x+'$")
		rendered[index] = bare and tostring(value) or "'" .. value:gsub("'", "''") .. "'"
	end
	return "INSERT INTO " .. name .. " VALUES(" .. table.concat(rendered, ",") .. ");"
end

--- Opens the reader on a store holding exactly the given rows.
--- @param options table { rows = SQL statements, nullable = whether counters may be empty }.
--- @param body function (reader, db)
function M.with(options, body)
	local dir = Store.temp_dir()
	local db = dir .. "/metrics.sqlite"
	-- Nothing survives the test: waiting for the disk would only slow it down.
	local schema = shared_sql("schema.sql"):gsub("PRAGMA[^;]*;", "")
	if options.nullable then schema = schema:gsub("NOT NULL DEFAULT", "DEFAULT") end
	local ok, reason = xpcall(function()
		local output, failure = Store.sqlite(db, ".output /dev/null\nPRAGMA synchronous=OFF;\nBEGIN;\n" .. schema .. "\n" .. shared_sql("media_schema.sql")
			.. "\n" .. table.concat(options.rows, "\n") .. "\nCOMMIT;\n")
		assert(output, "fixture rows refused: " .. tostring(failure))
		body(helpers.fresh_module(M.READER), db)
	end, debug.traceback)
	assert(dir:find("%-ledger%-"), "refusing to remove a folder this fixture did not make: " .. dir)
	os.execute("rm -rf '" .. dir .. "'")
	if not ok then error(reason, 0) end
end

--- Runs the body while every sqlite3 process is replaced by an answer.
--- @param answer function Given the command, returns the output of sqlite3 or a
---        pipe of its own; nil answers no row, false starts no process.
--- @param body function Receives the list of the commands started so far.
function M.with_answers(answer, body)
	local original, commands = io.popen, {}
	io.popen = function(command)
		commands[#commands + 1] = command
		local output = answer(command)
		if output == false then return nil end
		if type(output) == "table" then return output end
		return { read = function() return output or NO_ROWS end, close = function() return true end }
	end
	local ok, reason = xpcall(function() body(commands) end, debug.traceback)
	io.popen = original
	if not ok then error(reason, 0) end
end

--- What sqlite3 prints for rows it accepted.
--- @param json string The JSON rows.
--- @return string output
function M.accepted(json) return json .. "\nERGOPTI_SQL_EXIT_STATUS=0\n" end

return M
