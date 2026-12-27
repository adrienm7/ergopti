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
