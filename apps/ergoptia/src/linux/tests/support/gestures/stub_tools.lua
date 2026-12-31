--- tests/support/gestures/stub_tools.lua

--- ==============================================================================
--- MODULE: Stub Command-Line Tools
--- DESCRIPTION:
--- Runs the shell text of a gesture action in a real shell whose programs are
--- small recording scripts, so a quoting slip or a wrong branch fails a test
--- without touching the desktop.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local ProgramBox = require("tests.support.core.program_box")

--- Runs `script` with `sh`, its programs moved to the folder of the stub tools.
--- Every stub appends its name and arguments to the log the result returns.
--- @param script string Shell text, as the driver would background it.
--- @param stubs table name -> shell body run after the call is logged.
--- @return string log One "name arg arg" line per stub call.
--- @return string dir The stub folder (for files a stub wrote).
function M.run(script, stubs)
	local dir = os.tmpname()
	os.remove(dir)
	-- LuaJIT's os.execute returns the status number, Lua 5.4's a boolean.
	local made = os.execute("mkdir '" .. dir .. "'")
	helpers.assert_true(made == true or made == 0, "the stub folder must be created")
	for name, body in pairs(stubs) do
		local fh = assert(io.open(dir .. "/" .. name, "w"))
		fh:write("#!/bin/sh\necho \"" .. name .. " $*\" >> \"" .. dir .. "/calls.log\"\n" .. body .. "\n")
		fh:close()
		os.execute("chmod +x '" .. dir .. "/" .. name .. "'")
	end
	local script_file = dir .. "/script.sh"
	local fh = assert(io.open(script_file, "w"))
	fh:write(ProgramBox.move(script, dir) .. "\n")
	fh:close()
	-- install/launch.sh creates the session lock folder the serialized toggles
	-- flock in; the test provides it rather than depending on the host's home.
	local session = os.execute("mkdir '" .. dir .. "/" .. require("core.fs._generated.app_dirs").linux.folder_name .. "'")
	helpers.assert_true(session == true or session == 0, "the session lock folder must be created")
	os.execute("PATH='" .. dir .. ":/usr/bin:/bin' STUBS='" .. dir .. "' XDG_RUNTIME_DIR='" .. dir
		.. "' sh '" .. script_file .. "' </dev/null >/dev/null 2>&1")
	local log_fh = io.open(dir .. "/calls.log", "r")
	local log = log_fh and log_fh:read("*a") or ""
	if log_fh then log_fh:close() end
	return log, dir
end

return M
