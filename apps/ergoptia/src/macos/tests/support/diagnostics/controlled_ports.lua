--- tests/support/diagnostics/controlled_ports.lua

--- ==============================================================================
--- MODULE: Controlled Native Ports
--- DESCRIPTION:
--- The doubles every native probe world needs: a function the runtime reports as
--- native code, a userdata standing for a native object, and a virtual clock
--- that runs queued callbacks. Nothing here is native evidence.
--- ==============================================================================

local M = {}

--- Makes a function that the runtime reports as native code.
--- @param body function Behavior of the port; it must not raise.
--- @return function port
function M.native(body)
	return coroutine.wrap(function(...)
		local arguments = table.pack(...)
		while true do
			arguments = table.pack(coroutine.yield(body(table.unpack(arguments, 1, arguments.n))))
		end
	end)
end

--- Creates a closed-file userdata carrying the given methods.
--- @param methods table|nil Index of the double.
--- @return userdata value
function M.userdata(methods)
	local value = assert(io.tmpfile()); assert(value:close())
	debug.setmetatable(value, { __index = methods })
	return value
end

--- Queues one timer on the virtual clock. The `swallow` hook drops it, `stop`
--- replaces the stop acknowledgment and `running` the running answer.
--- @param world table Holds `queue`, `clock` and `fault`.
--- @param delay number Seconds from now.
--- @param callback function
--- @return table handle Native timer double.
function M.timer(world, delay, callback)
	local entry = { at = world.clock + delay, callback = callback, delay = delay }
	local handle = {}
	function handle.stop(self)
		entry.stopped = true
		local answer = world.fault("stop", entry)
		if answer ~= nil then return answer end
		return self
	end
	function handle.running() return world.fault("running", entry) or false end
	entry.handle = handle
	if world.fault("swallow", delay) then entry.stopped = true end
	world.queue[#world.queue + 1] = entry
	return handle
end

--- Builds the in-memory `io` a probe reads its redaction policy through. The
--- `policy_open`, `policy_read` and `policy_close` hooks refuse one operation.
--- @param world table Holds `fault`; receives `policy_path`.
--- @return table io
function M.policy_io(world)
	return setmetatable({ open = function(path, mode)
		assert(mode == "rb", "invalid native file mode")
		if world.fault("policy_open") then return nil, "refused" end
		world.policy_path = path
		return { read = function(_, format)
			assert(format == "*a" or format == "a", "invalid native read format")
			if world.fault("policy_read") then return nil end
			return "redaction policy"
		end, close = function() return world.fault("policy_close") == nil or nil end }
	end }, { __index = io })
end

--- Runs queued `{ at, callback, stopped }` entries in time order.
--- @param world table Holds `queue` and `clock`.
--- @param steps number|nil Most entries to run, against a loop that never ends.
function M.drain(world, steps)
	for _ = 1, steps or 4000 do
		local best
		for index, entry in ipairs(world.queue) do
			if not best or entry.at < world.queue[best].at then best = index end
		end
		if not best then return end
		local entry = table.remove(world.queue, best)
		world.clock = entry.at
		if not entry.stopped then entry.callback() end
	end
end

return M
