--- tests/support/shortcuts/window_switch_worker_fixture.lua

--- ==============================================================================
--- MODULE: Window Switch Worker With a Controlled xdotool
--- DESCRIPTION:
--- Runs the production window switch worker, unchanged, with one program the
--- fixture chose. The worker resolves every program by its trusted path and
--- never consults PATH, so a wrapper that delays or refuses a real xdotool
--- request is what the resolver answers for that one name. Every other program
--- keeps its trusted copy, and the worker still owns the resolver's init.
--- ==============================================================================

local wrapper = assert(os.getenv("ERGOPTI_FIXTURE_XDOTOOL"), "the fixture names its xdotool wrapper")
local SystemCommands = require("core.process.engine.system_commands")
local trusted_resolve = SystemCommands.resolve
SystemCommands.resolve = function(name)
	if name == "xdotool" then return wrapper end
	return trusted_resolve(name)
end
dofile("shortcuts/adapters/window_switch_worker.lua")
