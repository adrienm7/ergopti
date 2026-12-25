--- tests/unit/ai/engine/bridge/test_bridge_deferred_work.lua

--- ==============================================================================
--- MODULE: Bridge Deferred Work
--- DESCRIPTION:
--- Preview renders and telemetry wait on zero-delay or throttled timers. A burst
--- draws once from the newest rows, the window between two draws is respected,
--- and a pause settles every timer or keeps owning the one that refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

local REQUESTS = "core.ui.ui.tooltip.preview_requests"

--- Runs one scenario whose provider previews the buffer it is asked about.
--- @param callback function Receives the world; world.clock_ms moves the clock.
local function with_provider(callback)
	Fixture.with_world(function(world)
		world.state.preview_providers = { function(buffer) return "text of " .. buffer end }
		--- The text of every drawn row, one draw after the other.
		function world.drawn()
			local texts = {}
			for _, arguments in ipairs(world.calls_of("tooltip.show_stacked")) do
				for _, row in ipairs(arguments[1]) do texts[#texts + 1] = row.text end
			end
			return texts
		end
		--- The delays of the armed native timers, in milliseconds.
		function world.delays()
			local delays = {}
			for _, timer in ipairs(world.armed()) do delays[#delays + 1] = math.floor(timer.delay * 1000 + 0.5) end
			return delays
		end
		callback(world)
	end)
end

helpers.describe("AI bridge: preview draws are throttled", function()
	helpers.it("draws a burst once, from the newest rows", function()
		with_provider(function(world)
			local requests = package.loaded[REQUESTS]
			local before = requests.serial()
			world.type("a")
			world.type("ab")
			world.type("abc")
			helpers.assert_eq(world.delays(), { 0 }, "the first draw waits one run-loop turn, on one timer")
			helpers.assert_eq(requests.serial() - before, 3, "each keystroke tells the tooltip a render is coming")
			world.turn()
			helpers.assert_eq(world.drawn(), { "text of abc" })
			helpers.assert_eq(world.delays(), {})
		end)
	end)

	helpers.it("waits for the end of the window the last draw opened", function()
		with_provider(function(world)
			world.type("a")
			world.turn()
			world.clock_ms = world.clock_ms + 10
			world.type("ab")
			helpers.assert_eq(world.delays(), { 20 })
			world.turn()
			helpers.assert_eq(world.drawn(), { "text of a", "text of ab" })
			world.clock_ms = world.clock_ms + 30
			world.type("abc")
			helpers.assert_eq(world.delays(), { 0 }, "a past window delays nothing")
		end)
	end)

	helpers.it("keeps the window open across a dismissal", function()
		with_provider(function(world)
			world.type("a")
			world.turn()
			world.bridge.reset_predictions()
			world.clock_ms = world.clock_ms + 10
			world.type("ab")
			helpers.assert_eq(world.delays(), { 20 }, "a hidden preview must not flicker back")
		end)
	end)

	helpers.it("arms again after a timer the system refused, without the lost render", function()
		with_provider(function(world)
			world.without_timers(function() world.type("a") end)
			world.assert_logged("error", "Hotstring preview render could not be scheduled")
			world.type("ab")
			helpers.assert_eq(world.delays(), { 0 })
			world.turn()
			helpers.assert_eq(world.drawn(), { "text of ab" })
		end)
	end)
end)

helpers.describe("AI bridge: a pause settles the deferred work", function()
	helpers.it("cancels a waiting draw and lets the next one arm", function()
		with_provider(function(world)
			world.type("a")
			helpers.assert_eq(world.bridge.reset_predictions_for_pause(), true)
			helpers.assert_eq(#world.armed(), 0)
			helpers.assert_eq(world.logged("error"), {})
			world.type("ab")
			helpers.assert_eq(#world.armed(), 1, "the settled timer no longer holds the throttle")
			world.turn()
			helpers.assert_eq(world.drawn(), { "text of ab" })
		end)
	end)

	helpers.it("keeps owning a timer that refuses to stop, until a later pause settles it", function()
		with_provider(function(world)
			world.type("a")
			world.with_stuck_timers(function()
				helpers.assert_eq(world.bridge.reset_predictions_for_pause(), false)
				world.assert_logged("error", "Deferred prediction timer 'hotstring preview render' remains owned: false")
				world.turn()
				helpers.assert_eq(world.drawn(), {}, "a paused render never draws")
			end)
			world.clear()
			helpers.assert_eq(world.bridge.reset_predictions_for_pause(), true)
			helpers.assert_eq({ #world.armed(), world.logged("error") }, { 0, {} })
		end)
	end)
end)

helpers.describe("AI bridge: a timer that outlives its pause", function()
	helpers.it("drops a callback the refused timer still delivers", function()
		with_provider(function(world)
			local callbacks = {}
			world.scheduler.after = function(_, callback)
				callbacks[#callbacks + 1] = callback
				return { timer = {}, committed = true }, true
			end
			world.scheduler.onSettled = function() return true end
			world.scheduler.cancel = function() return false end
			world.type("a")
			helpers.assert_eq(world.bridge.reset_predictions_for_pause(), false)
			callbacks[1]()
			helpers.assert_eq(world.drawn(), {})
		end)
	end)

	helpers.it("settles every timer even when one cancellation raises", function()
		with_provider(function(world)
			local cancelled = 0
			world.scheduler.after = function() return { timer = {}, committed = true }, true end
			world.scheduler.onSettled = function() return true end
			world.scheduler.cancel = function(handle)
				cancelled = cancelled + 1
				if cancelled == 1 then error("run loop gone") end
				handle.timer = nil
				return true
			end
			world.type("a")
			-- A quarantined reset owns a second deferred timer, the surface hide.
			world.quarantine()
			world.bridge.reset_predictions()
			helpers.assert_eq(world.bridge.reset_predictions_for_pause(), false)
			helpers.assert_eq(cancelled, 2)
			world.assert_logged("error", "run loop gone")
			world.clear()
			helpers.assert_eq(world.bridge.reset_predictions_for_pause(), true)
			helpers.assert_eq(cancelled, 3, "a settled timer is not cancelled again")
		end)
	end)

	helpers.it("drops late suggestion telemetry of a paused preview", function()
		Fixture.with_world(function(world)
			local callbacks = {}
			world.scheduler.after = function(_, callback)
				callbacks[#callbacks + 1] = callback
				return { timer = {}, committed = true }, true
			end
			world.scheduler.onSettled = function() return true end
			world.scheduler.cancel = function() return false end
			world.resolve_to("autocorrect")
			world.type("btw")
			callbacks[1]()
			helpers.assert_eq(#callbacks, 2, "the drawn row queued its telemetry")
			world.bridge.reset_predictions_for_pause()
			callbacks[2]()
			helpers.assert_eq(world.count("metrics.log_hotstring_suggested"), 0)
		end)
	end)
end)

helpers.describe("AI bridge: a deferred draw without its settlement notice", function()
	for _, observer in ipairs({
		{ name = "refuses", run = function() return false end, text = "was not accepted: false" },
		{ name = "raises", run = function() error("no observer") end, text = "no observer" },
	}) do
		helpers.it("reports a settlement observer that " .. observer.name, function()
			with_provider(function(world)
				world.scheduler.onSettled = observer.run
				world.type("a")
				world.assert_logged("error", "Deferred prediction settlement observer 'hotstring preview render'")
				helpers.assert_true(world.logged("error")[1]:find(observer.text, 1, true) ~= nil)
				world.turn()
				helpers.assert_eq(world.drawn(), { "text of a" }, "the draw itself was scheduled")
			end)
		end)
	end
end)
