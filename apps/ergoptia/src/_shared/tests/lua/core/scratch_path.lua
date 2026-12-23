--- _shared/tests/lua/core/scratch_path.lua

--- ==============================================================================
--- MODULE: Scratch Paths of the Lua Tests
--- DESCRIPTION:
--- One absolute path nothing else uses, for a fixture that several test files
--- share. The suites run those files in parallel processes, and a name made of
--- the clock's second and math.random is the same in two of them: neither
--- LuaJIT nor a runner seeds the generator, so one process then overwrote or
--- removed the configuration file another was reading. The system reserves the
--- unique part instead.
--- ==============================================================================

local M = {}
local NativePath = require("core.fs.engine.native_path")

-- Read once: a test that replaces the temporary-name port must not reach its
-- own fixture through it.
local reserve = os.tmpname

--- A fresh absolute path in the host's scratch directory; nothing exists there.
--- @param label string What the path is for, readable in a leftover's name.
--- @param suffix string|nil Appended to the name, such as ".toml".
--- @return string path
function M.new(label, suffix)
	local reserved = reserve()
	os.remove(reserved)
	local unique = reserved:match("([%w_]+)[^%w_]*$")
	assert(unique, "the system gave no temporary name: " .. tostring(reserved))
	local base = os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP") or "/tmp"
	return NativePath.without_trailing_separators(base) .. "/ergopti_" .. label .. "_" .. unique .. (suffix or "")
end

return M
