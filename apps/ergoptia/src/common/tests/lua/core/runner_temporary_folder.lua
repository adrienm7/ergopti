--- common/tests/lua/core/runner_temporary_folder.lua

--- ==============================================================================
--- MODULE: Lua Runner Temporary Folder
--- DESCRIPTION:
--- Gives each test process a temporary folder of its own. Hundreds of fixtures
--- build a file name from a fixed word or the clock's second directly in TMPDIR:
--- two test processes running side by side then overwrote or removed each other's
--- files, and a test failed for a reason that was not in the code it judges.
---
--- FEATURES & RATIONALE:
--- 1. The system creates the folder and its unique name in one step, inside the
---    temporary folder the process was given, so a limit or a cleanup its caller
---    set there still holds.
--- 2. The process environment itself changes, through luv, so a program a test
---    starts writes there too. Windows keeps a second copy of the environment that
---    os.getenv reads, so os.getenv is wrapped as well.
--- 3. The folder is removed when the runner exits.
--- ==============================================================================

local M = {}
local Home = require("tests.lua.core.runner_home")
local NativePath = require("core.fs.engine.native_path")

-- Every spelling a source, a test or a program it starts may read, in the order they are read.
local VARIABLES = { "TMPDIR", "TEMP", "TMP" }
local DEFAULT_FOLDER = "/tmp"
-- Short: a socket below it must fit the 104 bytes macOS gives its path.
local TEMPLATE = "/lua_XXXXXX"

local _folder = nil

--- The temporary folder the process was given.
--- @param getenv function Environment reader.
--- @return string
local function given_folder(getenv)
	for _, name in ipairs(VARIABLES) do
		local value = getenv(name)
		if value ~= nil and value ~= "" then return NativePath.without_trailing_separators(value) end
	end
	return DEFAULT_FOLDER
end

--- Moves the process to a temporary folder of its own. Call after the home isolation and before
--- any other module loads; a second call answers the same folder.
--- @return string folder Absolute, no trailing separator.
function M.isolate()
	if _folder then return _folder end
	local uv = require("luv")
	local getenv, exit = os.getenv, os.exit
	local given = given_folder(getenv)
	local folder = assert(uv.fs_mkdtemp(given .. TEMPLATE))
	-- A scratch home beside the new folder is still one when the helpers ask again.
	Home.admit_temporary_root(given)
	local owned = {}
	for _, name in ipairs(VARIABLES) do
		assert(uv.os_setenv(name, folder))
		owned[name] = folder
	end
	if package.config:sub(1, 1) == "\\" then
		os.getenv = function(name) return owned[name] or getenv(name) end
	end
	os.exit = function(...)
		Home.remove_tree(folder)
		return exit(...)
	end
	_folder = folder
	return folder
end

return M
