--- tests/unit/diagnostics/engine/test_native_delayed_timer_partial_setup.lua

--- A delayed-timer proof that fails halfway through its setup must still stop
--- every timer it created, and refuse its cleanup when one will not stop.
local helpers = require("tests.helpers")

local NONCE = "0123456789abcdef0123456789abcdef"
local KEY = "__ergopti_native_delayed_timer_probe"
local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/hammerspoon/hs_delayed_timer_native.lua")

--- A delayed timer whose reading of its next trigger or whose stop can fail.
local function delayed_timer(state)
	local timer = { live = false, stops = 0 }
	function timer:running() return self.live end
	function timer:nextTrigger()
		if self.live and state.trigger_raises then error("independent trigger failure") end
		return nil
	end
	function timer:setDelay() return self end
	function timer:start() self.live = true; return self end
	function timer:stop()
		self.stops = self.stops + 1
		if state.stop_refused then return false end
		self.live = false
		return self
	end
	return timer
end

--- Runs the real probe over native timers that fail as the options ask.
local function scope(options, callback)
	local previous_hs, previous_owner = rawget(_G, "hs"), rawget(_G, KEY)
	local state = { delayed = {} }
	for key, value in pairs(options) do state[key] = value end
	_G.hs = { processInfo = {}, timer = { delayed = { new = function()
		if #state.delayed + 1 == state.creation_raises then error("independent creation failure") end
		local timer = delayed_timer(state)
		state.delayed[#state.delayed + 1] = timer
		return timer
	end } } }
	_G[KEY] = nil
	local ok, failure = xpcall(function()
		callback(assert(loadfile(FIXTURE))(), state)
	end, debug.traceback)
	_G.hs, _G[KEY] = previous_hs, previous_owner
	assert(ok, failure)
end

--- The setup raises, so no receipt is asked for.
local function broken_run(probe)
	helpers.assert_eq(pcall(probe.run, os.tmpname(), NONCE), false)
end

helpers.describe("native delayed-timer proof interrupted setup", function()
	helpers.it("stops the running method probe when its readings raise", function()
		scope({ trigger_raises = false }, function(probe, state)
			-- The idle reading passes; the first reading of the started timer raises.
			state.trigger_raises = true
			broken_run(probe)
			helpers.assert_eq(state.delayed[1].live, true)
			helpers.assert_eq(probe.cleanup(NONCE), NONCE)
			helpers.assert_eq(state.delayed[1].live, false, "No timer may be left running")
		end)
	end)

	helpers.it("stops the timer already built when the next one is refused", function()
		scope({ creation_raises = 3 }, function(probe, state)
			broken_run(probe)
			local rearm = state.delayed[2]
			local stops = rearm.stops
			helpers.assert_eq(probe.cleanup(NONCE), NONCE)
			helpers.assert_eq(rearm.stops, stops + 1)
		end)
		scope({ creation_raises = 3 }, function(probe, state)
			broken_run(probe)
			local rearm = state.delayed[2]
			function rearm:stop() return false end
			local ok, detail = pcall(probe.cleanup, NONCE)
			helpers.assert_eq(ok, false, "A timer that will not stop must refuse the cleanup")
			helpers.assert_true(tostring(detail):find("did not acknowledge every stop", 1, true) ~= nil)
		end)
	end)
end)
