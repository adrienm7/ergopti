--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_command_answers.lua

--- ==============================================================================
--- MODULE: What The SQLite Command Builder Answers
--- DESCRIPTION:
--- The reason given for each refusal, the shortest waits it accepts, and what is
--- read from a receipt or a diagnostic: the writer decides on these answers
--- whether the user's statistics were saved.
--- ==============================================================================

local helpers = require("tests.helpers")

local Command = require("metrics.engine.journal.sqlite_command")
local Errors = require("diagnostics._generated.adapter_errors")

--- Every value a call returned, a trailing nil included.
local function answer(...)
	return { count = select("#", ...), ... }
end

helpers.describe("sqlite command: why it refuses", function()
	for _, case in ipairs({
		{ "no database", "", "SELECT 1;", nil, "db_path" },
		{ "a database that is not a path", 3, "SELECT 1;", nil, "db_path" },
		{ "an empty script", "/db", "", nil, "sql" },
		{ "no script", "/db", nil, nil, "sql" },
		{ "a wait that is no number", "/db", "SELECT 1;", { busy_timeout_ms = "5" }, "busy_timeout_ms" },
		{ "a negative wait", "/db", "SELECT 1;", { busy_timeout_ms = -1 }, "busy_timeout_ms" },
		{ "a fraction of a millisecond", "/db", "SELECT 1;", { busy_timeout_ms = 1.5 }, "busy_timeout_ms" },
	}) do
		helpers.it("names " .. case[1], function()
			local command, reason = Command.build(case[2], case[3], case[4])
			helpers.assert_nil(command)
			helpers.assert_eq(tostring(reason):match("^([%w_]+) must be "), case[5])
		end)
	end

	for _, wait in ipairs({ 0, 1, 5000 }) do
		helpers.it("accepts a wait of " .. wait .. " ms for the writer's lock", function()
			local command = assert(Command.build("/db", "SELECT 1;", { busy_timeout_ms = wait }))
			helpers.assert_contains(command, "\n.timeout " .. wait .. "\nSELECT 1;\n")
		end)
	end

	helpers.it("picks the same script end as the command it builds", function()
		local script = "ERGOPTI_SQL\nSELECT 1;"
		local token = Command.heredoc_token(script)
		helpers.assert_contains(assert(Command.build("/db", script)), "<<'" .. token .. "'\n")
	end)
end)

helpers.describe("sqlite command: reading a receipt", function()
	helpers.it("tells an absent answer from an unusable one, and passes no output on", function()
		helpers.assert_eq(answer(Command.read_exit_receipt(nil)),
			answer(false, "", Errors.SQLITE_EXIT_RECEIPT_MISSING))
		for _, output in ipairs({ "", "typed text", "typed text\nERGOPTI_SQL_EXIT_STATUS=256\n" }) do
			helpers.assert_eq(answer(Command.read_exit_receipt(output)),
				answer(false, "", Errors.SQLITE_EXIT_RECEIPT_INVALID))
		end
	end)

	helpers.it("reads the status of the very command it built, whatever sqlite3 answered", function()
		local options = { capture_stderr = true, capture_exit = true }
		for _, case in ipairs({ { "SELECT 'saved';", true, "saved\n" }, { ".exit 7", false, "" } }) do
			local pipe = assert(io.popen(assert(Command.build(":memory:", case[1], options)), "r"))
			local accepted, output = Command.read_exit_receipt(pipe:read("*a"))
			pipe:close()
			os.remove(":memory:")
			helpers.assert_eq({ accepted, output }, { case[2], case[3] })
		end
	end)

	helpers.it("says in words which status a refused run ended with", function()
		local _, _, reason = Command.read_exit_receipt("\nERGOPTI_SQL_EXIT_STATUS=19\n")
		helpers.assert_eq(reason, "SQLite CLI exited with status 19")
	end)
end)

helpers.describe("sqlite command: the category of a diagnostic", function()
	helpers.it("is recognized at the very start of the text, whatever its case", function()
		for name, category in pairs(Command.ERROR_CATEGORY) do
			helpers.assert_eq(Command.sanitise_error(category:upper() .. " (5)"), category, name)
		end
	end)
end)
