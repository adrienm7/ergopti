--- tests/support/metrics/python_fixture.lua

--- ==============================================================================
--- MODULE: Python Fixture Runner
--- DESCRIPTION:
--- Runs a Python script that drives a real database for a test and asserts the
--- one line it prints.
--- ==============================================================================


local M = {}

--- @param script string Python source.
--- @param arguments table Command line arguments after the script; the calling
---        file is added last, for the script to run as the Lua side.
--- @param expected string The whole output of a passing run.
function M.assert_script(script, arguments, expected)
	local helpers = require("tests.helpers")
	local quote = require("core.text.engine.utils_core").shell_quote
	local caller = assert(debug.getinfo(2, "S").source):gsub("^@", "")
	local command = "python3 -c " .. quote(script)
	for _, argument in ipairs(arguments) do command = command .. " " .. quote(argument) end
	command = command .. " " .. quote(caller)
	local pipe = assert(io.popen(command .. " 2>&1", "r"))
	local output = pipe:read("*a")
	local ok = pipe:close()
	helpers.assert_eq(ok, true, output)
	helpers.assert_eq(output, expected)
end

--- The sqlite3 module of a child process whose statements the Python parent
--- runs, one JSON line each way.
--- @return table sqlite3
function M.sqlite_over_stdio()
	local json = require("core.text.engine.json")
	return require("tests.support.keystats.rebuild_sqlite_bridge").new(function(message)
		message.kind = "request"
		assert(io.stdout:write(json.encode(message) .. "\n"))
		assert(io.stdout:flush())
		return assert(json.decode(assert(io.stdin:read("*l"))))
	end)
end

return M
