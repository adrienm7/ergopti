--- tests/support/ai/engine/runtime/port_scan_world.lua

--- ==============================================================================
--- MODULE: Local Server Port Scan World
--- DESCRIPTION:
--- Loads the Linux port scan over a recording logger, a set clock and the shared
--- policy whose scan only hands over the readers it was given.
--- ==============================================================================

local Recording = require("tests.support.ai.engine.runtime.recording_logger")
local SUBJECT = "ai.engine.local_servers.ports"

local M = {}

--- The pids one walk reads before it yields to the loop.
M.SLICE = 128
--- The lookup pattern of one server whose process is named "jan".
M.JAN_PATTERN = require("ai.engine.local_servers.ports_core").process_pattern({
	{ descriptor = { process_names = { "jan" }, command_lines = {} } } })

--- Loads the module over its doubles and runs one scenario.
--- @param scenario function Receives (Ports, world).
--- @param doubles table|nil Extra module name -> double.
function M.run(scenario, doubles)
	local world = { now = 1000 }
	local Doubles = require("tests.support.ai.engine.module_doubles").new(SUBJECT)
	local policy = setmetatable({ scan = function(entries, ports, on_done)
		world.entries, world.ports, world.done = entries, ports, on_done
		if world.on_scan then world.on_scan(ports, on_done) end
	end }, { __index = require("ai.engine.local_servers.ports_core") })
	Doubles.replace("core.logger.engine.shim", Recording.attach(world))
	Doubles.replace("ai.engine.local_servers.ports_core", policy)
	Doubles.replace("core.logger.engine.monotonic", { now_ms = function() return world.now end })
	for name, double in pairs(doubles or {}) do Doubles.replace(name, double) end
	package.loaded[SUBJECT] = nil
	local ok, err = xpcall(function() scenario(require(SUBJECT), world) end, debug.traceback)
	Doubles.restore()
	if not ok then error(err, 0) end
end

--- Builds n numeric folder names as the process listing shows them.
function M.pid_names(count)
	local names = {}
	for index = 1, count do names[index] = tostring(index) end
	return names
end

--- Builds one scripted native child; the field value "absent" removes a field.
--- @param fields table|nil Fields merged into the child.
function M.child(fields)
	local built = { started = true, closed = false, cancels = 0 }
	function built:cancel() self.cancels = self.cancels + 1; return true end
	function built:is_settled() return self.closed end
	function built:on_settled(fn) self.observer = fn; return true end
	for key, value in pairs(fields or {}) do
		if value == "absent" then built[key] = nil else built[key] = value end
	end
	return built
end

--- Collects the calls of one reader callback.
--- @return table calls
--- @return function callback
function M.sink()
	local calls = {}
	return calls, function(...) calls[#calls + 1] = { n = select("#", ...), ... } end
end

--- Starts an owned scan and asks for its listeners or a second slice.
--- @param kind string "process" or "timer".
--- @param Ports table
--- @param world table
--- @param build function Builds the native child, receives the constructor's arguments.
--- @param admission function|nil
--- @return table scope, table starts, table calls
function M.begin(kind, Ports, world, build, admission)
	local calls, reader = M.sink()
	local starts = {}
	local function construct(...)
		starts[#starts + 1] = { ... }
		return build(...)
	end
	Ports._list_proc = function() return M.pid_names(M.SLICE + 1) end
	Ports._read_cmdline = function() return nil end
	if kind == "process" then Ports._owned_process = construct else Ports._owned_timer = construct end
	local scope = Ports.scan_owned({}, function() end, admission)
	world.scope = scope
	if kind == "process" then world.ports.list_all_listeners(reader)
	else world.ports.list_processes(M.JAN_PATTERN, reader) end
	return scope, starts, calls
end

return M
