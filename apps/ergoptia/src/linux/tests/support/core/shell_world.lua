--- tests/support/core/shell_world.lua

--- ==============================================================================
--- MODULE: Shell Runner World
--- DESCRIPTION:
--- The shell runner over a scripted clock, C library and native owner: a case
--- decides what each command answers, and reads what was counted and logged.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local MODULE = "core.process.adapters.shell_runner"
local CLOCK, LOGGER, RUNTIME, PERF, PHASES = "core.logger.engine.monotonic", "core.logger.engine.shim", "diagnostics.engine.runtime_log",
	"core.logger.engine.perf_counters", "metrics.engine.perf.phase_stats"
local COMMANDS, OWNED = "core.process.engine.system_commands", "core.process.adapters.owned_process"

--- A pipe whose reading and closing are the case's.
--- @param world table
--- @param text any What the command wrote.
--- @param closing table|nil What closing it answers, true when absent.
--- @return table pipe
function M.pipe(world, text, closing)
	return {
		read = function(_, format)
			assert(format == "*a", "the whole output is read")
			if world.on_read then return world.on_read() end
			return text
		end,
		close = function()
			world.closed = world.closed + 1
			if world.on_close then return world.on_close() end
			return (table.unpack or unpack)(closing or { true })
		end,
	}
end

--- The recorders of a child's end, each as one line.
--- @param world table
local function install_recorders(world)
	package.loaded[PERF] = { count = function(name) world.records[#world.records + 1] = "count " .. name end }
	package.loaded[PHASES] = { add_ms = function(name, duration) world.records[#world.records + 1] = name .. " " .. duration end }
	local runtime = {}
	for name, value in pairs(require(RUNTIME)) do runtime[name] = value end
	function runtime.new_process_log(_, tag, clock)
		assert(tag == MODULE and clock() == world.now, "the log has the runner's name and clock")
		return function(name, status, duration) world.records[#world.records + 1] = table.concat({ "exit", tostring(name), tostring(status), duration }, " ") end
	end
	package.loaded[RUNTIME] = runtime
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(source, text, ...)
			assert(source == MODULE, "the log names its module")
			world.logs[#world.logs + 1] = level .. ": " .. string.format(text, ...)
		end
	end
	package.loaded[LOGGER] = logger
end

--- Runs a case over a fresh runner.
--- @param changes table|nil World fields: `execute` and `popen` replace the C
---   library's and receive the command and the world, `luv` the native binding (false for a system without it).
--- @param body function Receives (runner, world).
function M.run(changes, body)
	local world = { now = 1000, records = {}, logs = {}, commands = {}, closed = 0 }
	for name, value in pairs(changes or {}) do world[name] = value end
	local restore = helpers.keep_loaded({ CLOCK, LOGGER, RUNTIME, PERF, PHASES, COMMANDS, OWNED, "luv", MODULE })
	local execute, popen, preload = os.execute, io.popen, package.preload.luv
	install_recorders(world)
	package.loaded[CLOCK] = { now_ms = function() return world.now end }
	if world.commands_module then package.loaded[COMMANDS] = world.commands_module end
	package.loaded[OWNED] = world.owned
	if world.luv ~= nil then package.loaded.luv = world.luv or nil end
	if world.luv == false then package.preload.luv = function() error("no libuv here", 0) end end
	--- A call that takes the time a case gives it.
	local function scripted(answer)
		return function(command, mode)
			world.commands[#world.commands + 1] = command
			world.mode = mode
			world.now = world.now + (world.takes or 7)
			return answer(command, world)
		end
	end
	if world.execute then os.execute = scripted(world.execute) end
	if world.popen then io.popen = scripted(world.popen) end
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), world) end)
	os.execute, io.popen, package.preload.luv = execute, popen, preload
	restore()
	if not ok then error(err, 0) end
end

return M
