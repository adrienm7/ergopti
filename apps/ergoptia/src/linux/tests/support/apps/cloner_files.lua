--- tests/support/apps/cloner_files.lua

--- ==============================================================================
--- MODULE: App Cloner Test Files
--- DESCRIPTION:
--- Real files under a scratch folder for the App Cloner core tests, removed
--- after each scenario.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote

local M = {}

--- Runs a shell command and answers whether it succeeded.
function M.shell(command)
	local status = os.execute(command)
	return status == true or status == 0
end

local function work_dir()
	local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
	local dir = pipe:read("*l")
	pipe:close()
	return dir
end

--- Writes exact bytes.
function M.write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

--- Reads exact bytes, or nil without a file.
function M.read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Runs the body in a scratch folder that is removed afterwards.
function M.with_dir(body)
	local dir = work_dir()
	local ok, err = pcall(body, dir)
	os.execute("rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end

return M
