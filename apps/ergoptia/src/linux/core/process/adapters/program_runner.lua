--- core/process/adapters/program_runner.lua

--- Owns one private detached group until leader exit and native group absence.
local ProcessGroup = require("core.lifecycle.engine.libuv_process_group")
local Exit = require("core.lifecycle.engine.shutdown.libuv_exit")
local SpawnArgs = require("core.process.engine.spawn_args")
-- Without luv, `Native` is the reason why: no table, so nothing is supported.
local _, Native = pcall(require, "luv")
local M = {}

-- The states of a program that owes nothing: not started, refused, or over.
local SETTLED = { prepared = true, refused = true, exited = true }

function M.supported()
	return type(Native) == "table" and type(Native.spawn) == "function"
		and type(Native.fs_stat) == "function" and type(Native.kill) == "function"
end

--- Checks current native execution capability and target availability.
--- @param executable string Absolute native target.
--- @param native table|nil Controlled native port; production uses luv.
--- @return boolean
function M.available(executable, native)
	local port = native or Native
	if type(port) ~= "table" or type(port.spawn) ~= "function" or type(port.fs_stat) ~= "function"
		or type(port.kill) ~= "function" then return false end
	if type(executable) ~= "string" or executable:sub(1, 1) ~= "/" or executable:find("%z") then return false end
	local ok, info = pcall(port.fs_stat, executable)
	if not ok or type(info) ~= "table" or info.type ~= "file" or type(info.mode) ~= "number" then return false end
	local mode = info.mode
	return math.floor(mode / 64) % 2 == 1 or math.floor(mode / 8) % 2 == 1 or mode % 2 == 1
end

--- Constructs a lazy native child whose output is never captured or logged.
--- @param executable string Absolute target.
--- @param arguments table Dense literal argv.
--- @param completed function Closed terminal receipt: decoded numeric status only.
--- @param admitted function Fresh binding/lifecycle admission predicate.
--- @param native table|nil Controlled native port.
--- @return table handle Exact start, terminate and settlement capability.
function M.spawn(executable, arguments, completed, admitted, native)
	local port = native or Native
	local process, pid, code = nil, nil, nil
	local state, cancelled, closing, group_absent = "prepared", false, false, false
	local observers = {}
	local handle = {}
	local function authorized()
		local ok, value = pcall(admitted)
		return ok and value == true
	end
	local function observe()
		for _, callback in ipairs(observers) do pcall(callback) end
	end
	local function finish()
		if state ~= "running" then return end
		process, pid, state = nil, nil, "exited"
		if not cancelled and authorized() then pcall(completed, code) end
		observe()
	end
	--- Closes the handle once the program exited and its group is gone.
	local function refresh()
		if state ~= "running" or code == nil or closing then return end
		if not group_absent then
			local _, absent = ProcessGroup.signal(port, pid, 0)
			group_absent = absent
		end
		if not group_absent then return end
		closing = true
		-- Only this call can admit its callback, even when native close reenters.
		local attempt = { admitted = false, seen = false }
		local ok, result, close_error = pcall(process.close, process, function()
			attempt.seen = true
			if attempt.admitted then finish() end
		end)
		if not ok or close_error ~= nil or not (result == nil or result == 0 or result == true) then
			closing = false
			return
		end
		attempt.admitted = true
		if attempt.seen then finish() end
	end
	function handle.isSettled()
		refresh()
		return SETTLED[state] == true
	end
	function handle.onSettled(callback)
		if type(callback) ~= "function" then return false end
		if handle.isSettled() then pcall(callback) else observers[#observers + 1] = callback end
		return true
	end
	function handle.terminate(force)
		cancelled = true
		if handle.isSettled() then return true, "settled" end
		if not pid then return false, "pending" end
		local accepted, absent = ProcessGroup.signal(port, pid, force == true and "sigkill" or "sigterm")
		if not accepted then return false, "refused" end
		group_absent = absent
		if handle.isSettled() then return true, "settled" end
		return false, "pending"
	end
	function handle.start()
		if state ~= "prepared" or cancelled or not authorized()
			or not M.available(executable, port) then return false end
		if arguments == nil or SpawnArgs.validate(executable, arguments) ~= "" or type(completed) ~= "function" then return false end
		-- Copied one by one: unpack raises past some 8,000 values, a list the system
		-- itself admits, and a start that raised is never known to be over.
		local args = {}
		for index, argument in ipairs(arguments) do args[index] = argument end
		-- A start that raised, or named no process, may have started one: its group
		-- cannot be named (and -1 would name every process), so it never settles.
		state = "unknown"
		local _, acquired, native_pid = pcall(port.spawn, executable, {
			args = args, stdio = { nil, nil, nil }, detached = true,
		}, function(exit_code, signal)
			code = code or Exit.status(exit_code, signal)
			refresh()
		end)
		if not acquired then state = "refused"; observe(); return false end
		if type(native_pid) ~= "number" or native_pid % 1 ~= 0 or native_pid <= 1 then return false end
		process, pid, state = acquired, native_pid, "running"
		refresh()
		if cancelled or not authorized() then handle.terminate(); return false end
		return true
	end
	return handle
end

return M
