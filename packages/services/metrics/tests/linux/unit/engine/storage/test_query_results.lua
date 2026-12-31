--- tests/unit/metrics/engine/storage/test_query_results.lua

--- ==============================================================================
--- MODULE: Keystats Query Results (Linux)
--- DESCRIPTION:
--- Runs the shared query-results contract on the sqlite3 program, through the
--- command the Linux reader builds and in the dialect it asks for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local SqliteCommand = require("metrics.engine.journal.sqlite_command")

--- Runs one script on a store and returns what sqlite3 printed.
local function run(path, sql, flags)
	local command = assert(SqliteCommand.build(path, sql, { flags = flags, capture_exit = true, capture_stderr = true }))
	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")
	pipe:close()
	local accepted, body, reason = SqliteCommand.read_exit_receipt(output)
	if not accepted then error("sqlite3 refused: " .. tostring(reason) .. " " .. body, 0) end
	return body
end

require("tests.lua.metrics.query_results_contract").register(helpers, {
	shared = require("core.fs.engine.paths").shared,
	dialect = "cli_json",
	with_store = function(script, body)
		local path = os.tmpname()
		local ok, failure = pcall(function()
			run(path, script)
			body(function(sql)
				local output = run(path, sql, { "-readonly", "-json" })
				if output == "" then return {} end
				local rows = assert(Json.decode_lossless(output))
				for _, row in ipairs(rows) do
					for column, value in pairs(row) do if Json.is_null(value) then row[column] = nil end end
				end
				return rows
			end)
		end)
		os.remove(path)
		if not ok then error(failure, 0) end
	end,
})
