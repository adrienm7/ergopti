--- tests/unit/platform/focus/atspi/answers/test_accessibility_switch.lua

--- ==============================================================================
--- MODULE: Accessibility Switch Tests
--- DESCRIPTION:
--- Runs the composed command for real with a stand-in program, which records
--- the exact words it receives: the session's switch is set to false on the
--- accessibility bus, without a word on the daemon's output.
--- ==============================================================================

local helpers = require("tests.helpers")
local Commands = require("core.process.engine.system_commands")
local Runner = require("core.process.adapters.shell_runner")
local Switch = require("platform.focus.atspi_switch")

--- Restores the switch with a stand-in program.
--- @param present boolean Whether the program is installed.
--- @param status number The status it ends with.
--- @return table outcome { restored, reason, words, noise, asked }
local function restore(present, status)
	local outcome = { asked = {} }
	local program, record = os.tmpname(), os.tmpname()
	local file = assert(io.open(program, "w"))
	file:write("#!/bin/sh\necho out; echo err >&2\nprintf '%s\\n' \"$@\" >'" .. record .. "'\nexit " .. status .. "\n")
	file:close()
	assert(os.execute("chmod +x '" .. program .. "'"))
	local has_command, run, path = Runner.has_command, Runner.run, Commands.path
	Runner.has_command = function(...) outcome.asked = { ... }; return present end
	Commands.path = function(name) assert(name == "gdbus", name); return "'" .. program .. "'" end
	Runner.run = function(command)
		local pipe = assert(io.popen("{ " .. command .. "; } 2>&1; echo \" $?\""))
		local output = pipe:read("*a")
		pipe:close()
		outcome.noise = output:match("^(.*) %d+\n$")
		return output:match(" (%d+)\n$") == "0"
	end
	local called, restored, reason = pcall(Switch.restore)
	Runner.has_command, Runner.run, Commands.path = has_command, run, path
	outcome.restored, outcome.reason = restored, reason
	local words = assert(io.open(record, "r"))
	outcome.words = words:read("*a")
	words:close()
	os.remove(program); os.remove(record)
	assert(called, restored)
	return outcome
end

helpers.describe("session accessibility switch", function()
	helpers.it("sets the session's switch to false, silently", function()
		local outcome = restore(true, 0)
		helpers.assert_eq({ outcome.restored, outcome.reason }, { true })
		helpers.assert_eq(outcome.words, "call\n--session\n--timeout\n2\n--dest\norg.a11y.Bus\n--object-path\n/org/a11y/bus\n--method\n"
			.. "org.freedesktop.DBus.Properties.Set\norg.a11y.Status\nIsEnabled\n<false>\n")
		helpers.assert_eq(outcome.noise, "")
		helpers.assert_eq(outcome.asked, { "gdbus", true }, "the program itself, not a shell word of that name")
	end)

	helpers.it("says why it could not, and runs nothing without the program", function()
		local refused, absent = restore(true, 1), restore(false, 0)
		helpers.assert_eq({ refused.restored, absent.restored }, { false, false })
		helpers.assert_eq(absent.words, "")
		helpers.assert_true(#refused.reason > 0 and #absent.reason > 0 and refused.reason ~= absent.reason)
	end)
end)
