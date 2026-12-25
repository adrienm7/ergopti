--- tests/support/metrics/python_fixture.lua

--- ==============================================================================
--- MODULE: Python Fixture Runner
--- DESCRIPTION:
--- Runs a Python script that drives a real database for a test and asserts the
--- one line it prints.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote

local M = {}

--- @param script string Python source.
--- @param arguments table Command line arguments after the script.
--- @param expected string The whole output of a passing run.
function M.assert_script(script, arguments, expected)
	local command = "python3 -c " .. quote(script)
	for _, argument in ipairs(arguments) do command = command .. " " .. quote(argument) end
	local pipe = assert(io.popen(command .. " 2>&1", "r"))
	local output = pipe:read("*a")
	local ok = pipe:close()
	helpers.assert_eq(ok, true, output)
	helpers.assert_eq(output, expected)
end

return M
