--- tests/unit/apps/clone_plan.lua

--- ==============================================================================
--- MODULE: Scratch Clone Plan
--- DESCRIPTION:
--- A clone plan of real paths under a scratch folder, for the cloner failure
--- suites.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote

local M = {}

--- Runs a case in a scratch folder, over a plan of real paths beneath it.
--- @param body function Receives the plan and the clone's own folder.
function M.with_plan(body)
	local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
	local dir = pipe:read("*l")
	pipe:close()
	local root = dir .. "/clone"
	local ok, err = pcall(body, {
		launcher_path = root .. "/launch.sh", desktop_path = dir .. "/applications/c.desktop",
		launcher_text = "#!/bin/sh\nexit 0\n", desktop_text = "[Desktop Entry]\n",
		folders = { root .. "/profile" }, links = {},
	}, root)
	os.execute("rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end

--- @return boolean Whether anything, a dangling link included, is at the path.
function M.exists(path)
	local status = os.execute("test -e " .. quote(path) .. " -o -L " .. quote(path))
	return status == true or status == 0
end

return M
