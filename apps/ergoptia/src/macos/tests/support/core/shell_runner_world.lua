--- tests/support/core/shell_runner_world.lua

--- ==============================================================================
--- MODULE: Shell Runner World
--- DESCRIPTION:
--- The real shell runner over a scripted native task: a case says what each native
--- call answers and what the program writes, and reads back the calls, the clock
--- phases, the deferred work and the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local TaskLog = require("tests.support.core.task_log")

local M = { MODULE = "core.process.adapters.shell_runner" }
local PHASES, DEFERRED = "metrics.engine.perf.phase_stats", "core.timing.engine.deferred_work"
local ENVIRONMENT, CURL = "core.process.adapters.task_environment", "core.network.adapters.system_curl"
local LIMITS, OWNED = "_generated.registry_limits", "core.process.adapters.owned_program_runner"

--- The largest output a non-streaming program may give here.
M.OUTPUT_LIMIT = 40
--- The largest frame a protocol may write before its start is decided here.
M.FRAME_LIMIT = 4

--- Raises a plain text, as a native call does.
function M.boom() error("boom", 0) end

--- A native task double. f.on[name] answers one of its calls.
local function native_task(f, on_done, on_chunk)
	local task = {}
	for _, name in ipairs({ "start", "terminate", "setInput", "closeInput", "isRunning" }) do
		task[name] = function(_, value)
			f.calls[#f.calls + 1] = value and name .. " " .. value or name
			if f.on[name] then return f.on[name](value) end
			return name == "isRunning" or task
		end
	end
	f.task, f.exit = task, on_done
	function f.write(...) return on_chunk(task, ...) end
	function f.write_as(other, ...) return on_chunk(other, ...) end
	return task
end

--- Installs the native half of the world.
local function install_native(f)
	_G.hs = {
		execute = function(command)
			f.command = command
			return f.execute()
		end,
		timer = { absoluteTime = function() return f.now end },
		task = { new = function(executable, on_done, ...)
			local given = table.pack(...)
			f.made = { executable = executable, arguments = given[given.n], streaming = given.n == 2 }
			if f.on.new then return f.on.new() end
			return native_task(f, on_done, given.n == 2 and given[1])
		end },
	}
end

--- Runs a body over the real shell runner.
--- @param body function Receives the module and the world.
function M.with(body)
	helpers.with_stub_scope({ M.MODULE, PHASES, DEFERRED, ENVIRONMENT, CURL, LIMITS, OWNED, TaskLog.MODULE }, function()
		local f = { calls = {}, on = {}, now = 1e6, phases = {}, deferred = {}, asked = {}, done = {}, chunks = {} }
		local take = TaskLog.install()
		package.loaded[PHASES] = { add_ms = function(phase, ms) f.phases[#f.phases + 1] = { phase, ms } end }
		package.loaded[DEFERRED] = { after = function(delay, work, label) f.deferred[#f.deferred + 1] = { delay, label, work = work } end }
		package.loaded[ENVIRONMENT] = { sanitize = function(task, environment)
			f.sanitized = { task, environment }
			return f.refusal == nil, f.refusal
		end }
		package.loaded[CURL] = { PATH = "/usr/bin/curl", check = function(purpose) f.asked[#f.asked + 1] = purpose; return f.curl end }
		package.loaded[LIMITS] = { count = function(section, name)
			return section .. "." .. name == "limits.shell_captured_output_bytes" and M.OUTPUT_LIMIT or nil
		end }
		package.loaded[OWNED] = { MAX_PROTOCOL_BYTES = M.FRAME_LIMIT }
		install_native(f)
		--- Takes the log so far, without the name of the module.
		function f.log()
			local lines = take()
			for index, line in ipairs(lines) do lines[index] = line:gsub(" " .. M.MODULE:gsub("%p", "%%%0") .. ":", "", 1) end
			return lines
		end
		--- Takes the native calls made so far.
		function f.took()
			local calls = f.calls
			f.calls = {}
			return calls
		end
		function f.on_done(...) f.done[#f.done + 1] = table.pack(...) end
		function f.on_chunk(_, ...)
			f.chunks[#f.chunks + 1] = table.pack(...)
			if f.answer then return f.answer(...) end
			return true
		end
		body(require(M.MODULE), f)
	end)
end

return M
