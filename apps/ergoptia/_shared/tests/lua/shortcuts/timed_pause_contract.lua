--- _shared/tests/lua/shortcuts/timed_pause_contract.lua

--- ==============================================================================
--- MODULE: Timed Pause Contract
--- DESCRIPTION:
--- Holds the macOS and Linux drivers to one timed pause
--- (_shared/shortcuts/engine/timed_pause.lua): it pauses, resumes after the
--- minutes asked, never undoes a pause the user changed by hand, waits for a
--- pause that settles later, lets a new
--- request replace the running one and refuses minutes out of bounds.
--- Registered by both Lua drivers.
--- ==============================================================================

local M = {}

--- A fake driver: a pause that reports each change, settling at once or later.
--- @param deferred boolean|nil Whether a pause request settles only on settle().
--- @return table driver, table ports
local function driver(deferred)
	local d = { paused = false, timers = {}, resumed = {}, pending = nil }
	local controller
	local function set(paused)
		d.paused = paused
		if controller then controller.changed(paused) end
	end
	local ports = {
		is_paused = function() return d.paused end,
		pause = function() if deferred then d.pending = true else set(true) end end,
		resume = function() set(false) end,
		schedule = function(seconds, fn)
			local handle = { seconds = seconds, fn = fn }
			d.timers[#d.timers + 1] = handle
			return handle
		end,
		cancel = function(handle) handle.cancelled = true end,
		on_resumed = function(minutes) d.resumed[#d.resumed + 1] = minutes end,
	}
	--- The user's own pause key.
	function d.toggle() set(not d.paused) end
	--- Settles a deferred pause request.
	function d.settle() d.pending = nil; set(true) end
	--- Fires every timer not cancelled.
	function d.elapse()
		for _, handle in ipairs(d.timers) do
			if not handle.cancelled and not handle.fired then handle.fired = true; handle.fn() end
		end
	end
	--- Binds the controller the driver reports its changes to.
	function d.bind(timed) controller = timed; return timed end
	return d, ports
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local TimedPause = require("shortcuts.engine.timed_pause")

	helpers.describe("timed pause (shared contract)", function()
		helpers.it("pauses now and resumes after the minutes asked", function()
			local d, ports = driver()
			local pause = d.bind(TimedPause.new(ports))
			helpers.assert_true(pause.start(15), "the pause starts")
			helpers.assert_true(d.paused, "the driver is paused")
			helpers.assert_eq(d.timers[1].seconds, 900)
			d.elapse()
			helpers.assert_true(not d.paused, "the driver resumed")
			helpers.assert_eq(d.resumed, { 15 })
			helpers.assert_true(not pause.pending(), "nothing is left running")
		end)

		helpers.it("keeps a pause the user ended or restarted by hand", function()
			local d, ports = driver()
			local pause = d.bind(TimedPause.new(ports))
			pause.start(5)
			d.toggle()
			d.toggle()
			d.elapse()
			helpers.assert_true(d.paused, "the user's own pause stays")
			helpers.assert_eq(d.resumed, {})
		end)

		helpers.it("lets a new request replace the running one", function()
			local d, ports = driver()
			local pause = d.bind(TimedPause.new(ports))
			pause.start(1)
			pause.start(60)
			helpers.assert_true(d.timers[1].cancelled, "the first timer is cancelled")
			helpers.assert_true(d.paused, "a second request does not toggle the pause off")
			d.elapse()
			helpers.assert_eq(d.resumed, { 60 })
		end)

		helpers.it("ends a pause already in force after the minutes asked", function()
			local d, ports = driver()
			d.toggle()
			d.bind(TimedPause.new(ports)).start(1)
			helpers.assert_true(d.paused)
			d.elapse()
			helpers.assert_true(not d.paused)
		end)

		helpers.it("refuses minutes out of bounds and an incomplete driver", function()
			local d, ports = driver()
			local pause = TimedPause.new(ports)
			for _, minutes in ipairs({ 0, 0.5, TimedPause.MAX_MINUTES + 1, "5" }) do
				helpers.assert_true(not pause.start(minutes), tostring(minutes) .. " is refused")
			end
			helpers.assert_true(not d.paused, "nothing was paused")
			helpers.assert_true(not pcall(TimedPause.new, { pause = function() end }), "a driver without its ports is refused")
		end)

		helpers.it("resumes a pause that settled after the request, never one that did not", function()
			local d, ports = driver(true)
			local pause = d.bind(TimedPause.new(ports))
			pause.start(5)
			helpers.assert_true(not d.paused, "the pause has not settled yet")
			d.settle()
			d.elapse()
			helpers.assert_true(not d.paused, "the settled pause ends on time")
			local e, eports = driver(true)
			e.bind(TimedPause.new(eports)).start(5)
			e.paused = true
			e.elapse()
			helpers.assert_true(e.paused, "a pause the driver never reported is not ended by the timer")
		end)

		helpers.it("offers the tray's durations within the bounds", function()
			for _, minutes in ipairs(TimedPause.MENU_MINUTES) do
				helpers.assert_true(minutes >= TimedPause.MIN_MINUTES and minutes <= TimedPause.MAX_MINUTES)
			end
		end)
	end)
end

return M
