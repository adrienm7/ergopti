--- tests/unit/hotstrings/engine/expander/engine_life/test_watchdog_timer.lua

--- ==============================================================================
--- MODULE: The Watchdog Timer And The Tap States
--- DESCRIPTION:
--- A watchdog that cannot be created, started, read or stopped fails the start
--- or the stop and says so; its callback is inert once stopped; and the field
--- run reads each tap without changing any.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local Life = require("tests.support.hotstrings.worlds.tap_life_world")
local it = helpers.it

local function states(w)
	local answer = {}
	for index, tap in ipairs(w.keymap.tap_states().taps) do answer[index] = tap.state end
	return answer
end

--- Runs `body` with the one-second timer built by `build(native)`.
local function with_watchdog(build, body)
	World.with({ prepare = function(hs_stub, w)
		w.native_new = hs_stub.timer.new
		hs_stub.timer.new = function(delay, fn)
			if delay ~= 1 then return w.native_new(delay, fn) end
			return build(w.native_new, fn, w)
		end
	end }, function(w)
		local ok, err = pcall(body, w)
		hs.timer.new = w.native_new
		if not ok then error(err, 0) end
	end)
end

--- A timer whose members a case overrides.
local function timer(overrides)
	local t = { live = false }
	function t:start() self.live = true return self end
	function t:stop() self.live = false return self end
	function t:running() return self.live end
	for key, value in pairs(overrides) do t[key] = value or nil end
	return function() return t end
end

helpers.describe("watchdog creation and start", function()
	it("refuses to start without a usable timer, saying which step failed", function()
		local cases = {
			{ function() error("no timer", 0) end, "Keymap watchdog creation failed: " },
			{ function() return nil end, "Keymap watchdog creation failed: nil." },
			{ timer({ start = false }), "Keymap watchdog creation failed: " },
			{ timer({ start = function() error("closed", 0) end }), "Keymap watchdog start failed: closed." },
			{ timer({ start = function(self) return self end }), "Keymap watchdog start did not commit." },
		}
		for _, case in ipairs(cases) do
			with_watchdog(case[1], function(w)
				helpers.assert_eq(w.keymap.start(), false, case[2])
				helpers.assert_eq(w.logged("error", case[2]), 1, case[2])
				helpers.assert_eq(w.logged("error", "rolled back after watchdog failure"), 1)
				helpers.assert_eq(w.keymap.tap_states().watchdog, false)
			end)
		end
	end)

	it("stops a timer that did not commit its start", function()
		for _, start in ipairs({ function() error("closed") end, function(self) return self end }) do
			local stops = 0
			with_watchdog(timer({ start = start, stop = function() stops = stops + 1 end }), function(w)
				w.keymap.start()
				helpers.assert_eq(stops > 0, true)
			end)
		end
	end)
end)

helpers.describe("watchdog failed start", function()
	it("tries to stop a timer that did not commit its start before the rollback tries again", function()
		local stuck = function() error("stuck", 0) end
		for _, start in ipairs({ function() error("closed", 0) end, function(self) return self end }) do
			with_watchdog(timer({ start = start, stop = stuck }), function(w)
				helpers.assert_eq(w.keymap.start(), false)
				helpers.assert_eq(w.logged("error", "Keymap watchdog stop failed: stuck."), 2,
					"the failed start and the rollback each try the stop")
			end)
		end
	end)
end)

helpers.describe("watchdog stop", function()
	it("fails the stop and says why, and no later start reuses the timer", function()
		local cases = {
			{ { stop = false }, "Keymap watchdog has no stop capability: nil." },
			{ { stop = function() error("stuck", 0) end }, "Keymap watchdog stop failed: stuck." },
			{ { stop = function(self) return self end }, "Keymap watchdog stop did not commit." },
		}
		for _, case in ipairs(cases) do
			local t = timer(case[1])()
			with_watchdog(function() return t end, function(w)
				assert(w.keymap.start() == true)
				w.clear()
				helpers.assert_eq(w.keymap.stop(), false, case[2])
				helpers.assert_eq(w.logged("error", case[2]), 1, case[2])
				helpers.assert_eq(w.keymap.tap_states().watchdog, false)
				helpers.assert_eq(w.keymap.start(), false, "the old timer still holds the watch")
				helpers.assert_eq(w.logged("warn", "found partial native ownership"), 1, case[2])
			end)
		end
	end)

	it("cannot vouch for a timer whose state reader fails", function()
		local cases = {
			timer({ running = false }),
			timer({ running = function() error("gone") end }),
			timer({ running = function() return "yes" end }),
			function()
				return setmetatable({ start = function() end, stop = function() end },
					{ __index = function() error("released") end })
			end,
		}
		for index, build in ipairs(cases) do
			with_watchdog(build, function(w)
				helpers.assert_eq(w.keymap.start(), false, tostring(index))
				helpers.assert_eq(w.logged("error", "Keymap watchdog stop did not commit.") > 0, true, tostring(index))
			end)
		end
	end)

	it("leaves a stopped watchdog's late callback without effect", function()
		Life.started(function(w)
			local late = Life.watchdog().fn
			assert(w.keymap.stop() == true)
			assert(w.keymap.start() == true)
			w.taps.keyDown.enabled = false
			late()
			helpers.assert_eq(w.taps.keyDown.enabled, false)
			assert(w.keymap.stop() == true)
			late()
			helpers.assert_eq(w.taps.keyDown.enabled, false)
		end)
	end)
end)

helpers.describe("tap states", function()
	it("reads a keymap that has not started", function()
		World.with(function(w)
			local read = w.keymap.tap_states()
			helpers.assert_eq({ read.started, read.watchdog }, { false, false })
			helpers.assert_eq(states(w), { "disabled", "disabled", "disabled", "disabled" })
			helpers.assert_eq(w.keymap.taps_down(), nil)
		end)
	end)

	it("tells an unreadable tap from a disabled one", function()
		Life.started(function(w)
			w.taps.keyDown.isEnabled = nil
			w.taps.keyUp.isEnabled = function() error("gone") end
			w.taps.flags.enabled = false
			helpers.assert_eq(states(w), { "unreadable", "unreadable", "disabled", "enabled" })
		end)
	end)

	it("reads a tap macOS would not create as absent", function()
		World.with({ prepare = function(hs_stub)
			local new = hs_stub.eventtap.new
			hs_stub.eventtap.new = function(types, fn)
				if types[1] == hs_stub.eventtap.event.types.leftMouseDown then return nil end
				return new(types, fn)
			end
		end }, function(w)
			helpers.assert_eq(states(w)[4], "absent")
			helpers.assert_eq(w.keymap.start(), false)
			helpers.assert_eq(w.logged("error", "Keymap mouse eventtap cannot be started."), 1)
			helpers.assert_eq(w.logged("error", "rolled back after mouse eventtap failure"), 1)
			helpers.assert_eq(w.logged("error", "Keymap mouse eventtap cannot be stopped."), 1)
		end)
	end)

	it("answers the window's text automation mode", function()
		World.with(function(w)
			w.utils.text_automation_state = function() return "off", "terminal", 7 end
			helpers.assert_eq({ w.keymap.text_automation_state() }, { "off", "terminal", 7 })
		end)
	end)
end)
