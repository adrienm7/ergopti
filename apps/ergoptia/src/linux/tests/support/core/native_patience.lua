--- tests/support/core/native_patience.lua

--- ==============================================================================
--- MODULE: Native Patience
--- DESCRIPTION:
--- Gives the real child processes of the suite time to finish on a busy host.
---
--- FEATURES & RATIONALE:
--- 1. The product ends a SQLite script after one second. A test that runs the
---    real sqlite3 inherited that deadline, so a loaded host cancelled a healthy
---    child and the scenario went red without any defect.
--- 2. The change is made where the registry is read, so the writer, the fixtures
---    and the scripts that run a real store see one same value.
--- 3. LUA_INIT hands it to the Lua processes a test starts: about eighty scripts
---    open a real store, and none has to remember it.
--- 4. A test about the deadline itself moves the clock the deadline is read on,
---    it does not wait for it.
--- 5. Taking LUA_INIT drops the line hook of a coverage run, so a child loads it
---    again from here.
--- ==============================================================================

local M = {}

local MODULE = "core.timing.engine.timings"
local SECTION, KEY = "keystats", "sqlite_operation_timeout_ms"

-- Long enough that only a hung child reaches it.
local OPERATION_MS = 60000

--- Makes every load of the timings reader answer the patient deadline. The value
--- is changed in what the registry parsed, so the reader stays the product's own
--- and is not taken for a double left behind.
local function install()
	package.preload[MODULE] = function(name)
		local path = assert(package.searchpath(name, package.path))
		local core = require("core.timing.engine.timings_core")
		local new = core.new
		core.new = function(ports)
			local parse = ports.parse
			ports.parse = function(registry)
				local parsed = parse(registry)
				assert(type(parsed.sections[SECTION][KEY]) == "number", "the registry lost " .. KEY)
				parsed.sections[SECTION][KEY] = OPERATION_MS
				return parsed
			end
			return new(ports)
		end
		local ok, timings = pcall(assert(loadfile(path)), name, path)
		core.new = new
		if not ok then error(timings, 0) end
		return timings
	end
end

--- Hands the same deadline to every Lua process started from this one.
--- @param path string Absolute path of this file.
function M.export(path)
	require("luv").os_setenv("LUA_INIT", "@" .. path)
end

install()
-- LUA_INIT runs this file in a child before its own search path exists: the
-- module is published by name so a script asks the same instance.
package.loaded["tests.support.core.native_patience"] = M

local coverage_hook = os.getenv("ERGOPTI_LUA_COVERAGE_HOOK")
if coverage_hook and not debug.gethook() then dofile(coverage_hook) end

return M
