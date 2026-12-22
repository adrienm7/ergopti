--- tests/fakes/timer_scheduler.lua

--- ==============================================================================
--- MODULE: Timer Scheduler Double
--- DESCRIPTION:
--- The scheduler tests/fakes hands out as timer_scheduler(), in a file of its
--- own because the shared one is at its size limit.
--- ==============================================================================

local M = {}

--- A scheduler that fires nothing until `test.advance` moves its clock.
--- @return table
function M.new()
	local fake = { pending = {}, now = 0, next_id = 0, test = {}, HAS_ASYNC = true }

	function fake.activeCount()
		local count = 0
		for _ in pairs(fake.pending) do count = count + 1 end
		return count
	end

	function fake.after(delay_sec, fn)
		fake.next_id = fake.next_id + 1
		local handle = { id = fake.next_id, at = fake.now + (tonumber(delay_sec) or 0),
			fn = fn, repeating = false, armed = true, fired = false }
		fake.pending[handle.id] = handle
		return handle
	end
	function fake.every(interval_sec, fn)
		fake.next_id = fake.next_id + 1
		local handle = { id = fake.next_id, at = fake.now + (tonumber(interval_sec) or 0), fn = fn,
			repeating = true, interval = tonumber(interval_sec) or 0, armed = true, fired = false }
		fake.pending[handle.id] = handle
		return handle
	end
	function fake.cancel(handle)
		if type(handle) == "table" and handle.id then
			fake.pending[handle.id] = nil
			handle.armed = false
			handle.fired = true
		end
		return true
	end
	function fake.next_after_ms(longest)
		local soonest = longest
		for _, handle in pairs(fake.pending) do
			if not handle.repeating then soonest = math.min(soonest, math.max(0, handle.at - fake.now) * 1000) end
		end
		return soonest
	end
	function fake.cancelAll()
		for _, handle in pairs(fake.pending) do
			handle.armed = false
			handle.fired = true
		end
		fake.pending = {}
		return true
	end

	--- Moves the clock forward and runs whatever was due.
	--- @param seconds number
	--- @return integer How many callbacks fired.
	function fake.test.advance(seconds)
		fake.now = fake.now + seconds
		local fired = 0
		-- Collected first: a callback that schedules another timer must not be
		-- run inside the same pass, or a repeating timer loops for ever.
		local due = {}
		for id, handle in pairs(fake.pending) do
			if handle.at <= fake.now then due[#due + 1] = { id = id, handle = handle } end
		end
		table.sort(due, function(a, b) return a.handle.at < b.handle.at end)
		for _, entry in ipairs(due) do
			if entry.handle.repeating then
				entry.handle.at = fake.now + entry.handle.interval
			else
				fake.pending[entry.id] = nil
				entry.handle.armed = false
				entry.handle.fired = true
			end
			entry.handle.fn()
			fired = fired + 1
		end
		return fired
	end

	return fake
end

return M
