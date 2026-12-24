--- tests/support/core/system_commands_shim.lua

--- ==============================================================================
--- MODULE: Stand-in Programs for the Trusted Resolver
--- DESCRIPTION:
--- The driver runs every program by its trusted path and never consults PATH,
--- so a fixture cannot put a wrapper first on PATH any more. It puts it in the
--- folder ERGOPTI_FIXTURE_COMMANDS names instead: the resolver then answers
--- with that file for its name, and every other program keeps its trusted copy.
---
--- FEATURES & RATIONALE:
--- 1. Works in a process the fixture does not write: the module is prepared,
---    not loaded, so `luajit -e 'require("…system_commands_shim")' entry.lua`
---    leaves the entry's own load order and its init() call untouched.
--- 2. Inherited: a child started by the same environment reads the same folder
---    when it loads this module, as PATH used to reach it.
--- ==============================================================================

local RESOLVER = "core.process.engine.system_commands"

local folder = assert(os.getenv("ERGOPTI_FIXTURE_COMMANDS"), "ERGOPTI_FIXTURE_COMMANDS names no folder")
assert(package.loaded[RESOLVER] == nil, "the stand-ins must be named before the resolver loads")

package.preload[RESOLVER] = function(name)
	local resolver = assert(loadfile(assert(package.searchpath(name, package.path))))(name)
	local trusted_resolve = resolver.resolve
	resolver.resolve = function(program)
		local stand_in = folder .. "/" .. tostring(program)
		local file = io.open(stand_in, "rb")
		if not file then return trusted_resolve(program) end
		file:close()
		return stand_in
	end
	return resolver
end

return true
