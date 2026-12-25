--- tests/support/core/process_world.lua

--- ==============================================================================
--- MODULE: Native Process World
--- DESCRIPTION:
--- The owned process adapter over a scripted libuv: every handle, signal, timer
--- and close receipt is the case's to give, refuse or delay, and each native call
--- is written down in the order it was made.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local MODULE = "core.process.adapters.owned_process"
local SHELL, LOGGER, COMMANDS = "core.process.adapters.shell_runner", "core.logger.engine.shim", "core.process.engine.system_commands"

M.PID = 8001

--- Writes a native call down and gives the case's answer to it, when it has one.
--- @param world table
--- @param name string Native function.
--- @param what any What it is called on.
--- @param default function The ordinary answer.
--- @return any
local function answered(world, name, what, default)
	local call = name .. " " .. tostring(what)
	world.calls[#world.calls + 1] = call
	local answer = world.answers[call] or world.answers[name]
	if answer then return answer(default) end
	return default()
end

--- The two makers of handles, which name each one by its turn.
--- @param world table
--- @param native table
local function add_makers(world, native)
	local turns = {}
	for _, name in ipairs({ "new_pipe", "new_timer" }) do
		native[name] = function(ipc)
			assert(ipc == false, "a handle is made for this process alone")
			-- The first pipe begins the next child's handles.
			if name == "new_pipe" and #(turns.new_pipe or {}) == 0 then turns = { new_pipe = { "stdout", "stderr" }, new_timer = { "cleanup", "timeout" } } end
			local kind = assert(table.remove(turns[name], 1), "one handle more than a process needs")
			return answered(world, name, kind, function()
				world.handles[kind] = { kind = kind, closing = false }
				return world.handles[kind]
			end)
		end
	end
end

--- The calls made on a handle.
--- @param world table
--- @param native table
local function add_calls(world, native)
	function native.read_start(handle, callback)
		world.readers[handle.kind] = callback
		return answered(world, "read_start", handle.kind, function() return 0 end)
	end
	for _, name in ipairs({ "read_stop", "timer_stop" }) do
		native[name] = function(handle) return answered(world, name, handle.kind, function() return 0 end) end
	end
	function native.timer_start(handle, timeout, again, callback)
		world.timers[handle.kind] = { timeout, again, callback }
		return answered(world, "timer_start", handle.kind, function() return 0 end)
	end
	function native.is_closing(handle)
		local answer = world.closing_answers[handle.kind]
		if answer then return answer(handle.closing) end
		return handle.closing
	end
	function native.close(handle, callback)
		return answered(world, "close", handle.kind, function()
			assert(not handle.closing, "a handle closes once")
			handle.closing = true
			world.receipts[#world.receipts + 1] = callback
			-- libuv's own close returns nothing.
			return nil
		end)
	end
end

--- A libuv whose every answer the case may replace.
--- @param world table
--- @return table native
local function native_of(world)
	local native = { update_time = function() world.refreshed = (world.refreshed or 0) + 1 end }
	add_makers(world, native)
	add_calls(world, native)
	function native.spawn(program, options, callback)
		world.program, world.spawn, world.exit = program, options, callback
		return answered(world, "spawn", program, function()
			world.handles.process = { kind = "process", closing = false }
			return world.handles.process, M.PID
		end)
	end
	function native.kill(pid, signal)
		assert(pid == -M.PID, "only this child's group is signalled")
		return answered(world, "kill", signal, function()
			if world.absent then return nil, "gone", "ESRCH" end
			return 0
		end)
	end
	return native
end

--- What a case does to the child.
--- @param world table
local function add_actions(world)
	--- Every close is over, those it leads to included.
	function world.acknowledge()
		while #world.receipts > 0 do table.remove(world.receipts, 1)() end
	end
	--- The child writes, or ends its stream without a chunk.
	function world.output(kind, chunk) world.readers[kind](nil, chunk) end
	--- The child and its group are over, its streams read to their end.
	function world.finish(code, signal)
		world.absent = true
		world.exit(code or 0, signal or 0)
		if not world.handles.stdout.closing then world.output("stdout") end
		if not world.handles.stderr.closing then world.output("stderr") end
		world.acknowledge()
	end
	--- The calls since the last look.
	function world.since()
		local calls = world.calls
		world.calls = {}
		return calls
	end
	--- Starts a child whose completions are world.done and settlements world.settled.
	--- @param options table|nil Added to the owner's name.
	--- @param program string|nil
	--- @param args table|nil
	--- @return table operation
	function world.start(options, program, args)
		local merged = { owner = "case" }
		for name, value in pairs(options or {}) do merged[name] = value end
		local operation = world.module.start(program or "/bin/sh", args or {}, merged, function(result) world.done[#world.done + 1] = result end)
		operation:on_settled(function() world.settled = world.settled + 1 end)
		world.operation = operation
		return operation
	end
end

--- Runs a case over a fresh adapter.
--- @param body function Receives (world).
--- @param without boolean|nil True on a system that has no libuv binding.
function M.run(body, without)
	local world = { calls = {}, answers = {}, closing_answers = {}, handles = {}, readers = {}, timers = {}, receipts = {}, done = {}, logs = {}, settled = 0 }
	local restore = helpers.keep_loaded({ "luv", SHELL, LOGGER, COMMANDS, MODULE })
	local preload = package.preload.luv
	world.native = native_of(world)
	package.loaded.luv = not without and world.native or nil
	if without then package.preload.luv = function() error("no libuv here", 0) end end
	package.loaded[SHELL] = { validate_spawn_args = require("core.process.engine.spawn_args").validate }
	package.loaded[COMMANDS] = { resolve = function(name)
		world.asked = name
		if world.resolve then return world.resolve(name) end
		return "/usr/bin/" .. name
	end }
	local logger = helpers.make_logger_stub()
	function logger.error(source, text)
		assert(source == MODULE, "the log names its module")
		world.logs[#world.logs + 1] = text
	end
	package.loaded[LOGGER] = logger
	add_actions(world)
	local ok, err = pcall(function()
		world.module = helpers.fresh_module(MODULE)
		body(world)
	end)
	package.preload.luv = preload
	restore()
	if not ok then error(err, 0) end
end

return M
