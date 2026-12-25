--- tests/unit/ai/engine/prediction/settings/test_dismissal_telemetry_delivery.lua

--- ==============================================================================
--- MODULE: A Dismissed Prediction Is Counted Once, Or Not At All
--- DESCRIPTION:
--- Dismissing predictions writes to the keystats one run-loop turn later. A
--- scheduler that delivers early, twice, late, or refuses must never lose that
--- count silently, write it twice, or write it after a global pause; and a pause
--- must report as settled only when no timer of ours can still fire.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

--- Dismisses one visible answer.
--- @param world table
--- @return boolean committed What the engine's reset reports.
local function dismiss(world)
	world.show_answer("bonjour")
	return world.engine.reset()
end

--- Runs the global-pause form of the reset.
local function pause(world) return world.engine.reset({ suppress_telemetry = true }) end

helpers.describe("dismissal telemetry: delivery", function()
	helpers.it("writes the dismissed predictions on the next turn, once", function()
		Runtime.with_engine({}, function(world)
			helpers.assert_eq(dismiss(world), true)
			helpers.assert_eq(#world.dismissed, 0, "nothing is written inside the reset")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, 0)
			world.timers[1].callback()
			helpers.assert_eq(#world.dismissed, 1)
			helpers.assert_eq(world.dismissed[1].predictions[1].to_type, "bonjour")
			world.timers[1].callback()
			helpers.assert_eq(#world.dismissed, 1, "a duplicate native delivery counts nothing")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("ignores a second delivery from a scheduler that repeats itself", function()
		Runtime.with_engine({}, function(world)
			local deliver
			world.scheduler.after = function(_, callback)
				deliver = callback
				return { timer = nil }, true
			end
			helpers.assert_eq(dismiss(world), true)
			helpers.assert_eq(deliver(), true, "the first delivery reports its write")
			helpers.assert_eq(deliver(), false)
			helpers.assert_eq(#world.dismissed, 1)
		end)
	end)

	helpers.it("keeps a delivery that arrives before the timer is acknowledged", function()
		Runtime.with_engine({}, function(world)
			local early, again
			world.scheduler.after = function(_, callback)
				early = callback()
				helpers.assert_eq(#world.dismissed, 0, "an unacknowledged timer writes nothing yet")
				again = callback()
				return { timer = nil }, true
			end
			helpers.assert_eq(dismiss(world), true)
			helpers.assert_eq(early, true, "the early delivery is accepted for later")
			helpers.assert_eq(again, false, "its duplicate is not")
			helpers.assert_eq(#world.dismissed, 1)
			world.scheduler.after = nil
			helpers.assert_eq(pause(world), true, "nothing is left to settle")
		end)
	end)

	helpers.it("writes nothing from an early delivery the scheduler then disowns", function()
		Runtime.with_engine({}, function(world)
			world.scheduler.after = function(_, callback) callback(); return { timer = nil }, false end
			helpers.assert_eq(dismiss(world), false)
			helpers.assert_eq(#world.dismissed, 0)
		end)
	end)
end)

helpers.describe("dismissal telemetry: a settlement that comes late", function()
	helpers.it("waits for a settlement the scheduler reports after the delivery", function()
		Runtime.with_engine({}, function(world)
			local deliver, settle
			world.scheduler.after = function(_, callback) deliver = callback; return { timer = {} }, true end
			world.scheduler.onSettled = function(_, observer) settle = observer; return true end
			helpers.assert_eq(dismiss(world), true)
			helpers.assert_eq(deliver(), false, "the delivery reports that nothing was written yet")
			helpers.assert_eq(#world.dismissed, 0)
			settle()
			helpers.assert_eq(#world.dismissed, 1)
		end)
	end)

	for _, early in ipairs({ true, false }) do
		helpers.it("writes nothing when a pause slips into the settlement of "
			.. (early and "an early" or "a pending") .. " delivery", function()
			Runtime.with_engine({}, function(world)
				local deliver, paused
				world.scheduler.after = function(_, callback)
					deliver = callback
					if early then callback() end
					return { timer = nil }, true
				end
				world.scheduler.onSettled = function(_, observer)
					observer()
					paused = pause(world)
					return true
				end
				dismiss(world)
				helpers.assert_eq(paused, true)
				if not early then helpers.assert_eq(deliver(), false) end
				helpers.assert_eq(#world.dismissed, 0, "the pause outranks a dismissal it did not see")
			end)
		end)
	end
end)

helpers.describe("dismissal telemetry: a native stop that is not proven", function()
	helpers.it("waits for the native timer to be proven stopped before writing", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			world.refuse_stop = true
			world.timers[1].callback()
			helpers.assert_eq(#world.dismissed, 0, "a timer still alive could deliver again")
			world.refuse_stop = false
			helpers.assert_eq(world.real_scheduler.retryCleanup(), true)
			helpers.assert_eq(#world.dismissed, 1, "the late proof releases the waiting write")
			helpers.assert_eq(pause(world), true)
		end)
	end)

	helpers.it("drops a waiting write when a pause comes before the proof", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			world.refuse_stop = true
			world.timers[1].callback()
			helpers.assert_eq(pause(world), false)
			world.refuse_stop = false
			helpers.assert_eq(world.real_scheduler.retryCleanup(), true)
			helpers.assert_eq(#world.dismissed, 0)
			helpers.assert_eq(pause(world), true)
		end)
	end)

	helpers.it("reports a write that raises and leaves nothing owned", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			world.on_log = function(_, text)
				if text:find("Predictions cleared", 1, true) then error("disk full") end
			end
			world.timers[1].callback()
			world.on_log = nil
			helpers.assert_eq(world.logged("error", "Prediction telemetry callback raised: "), 1)
			helpers.assert_eq(world.logged("error", "disk full"), 1)
			helpers.assert_eq(pause(world), true, "a failed write must not block every later pause")
		end)
	end)
end)

helpers.describe("dismissal telemetry: a scheduler that refuses", function()
	for _, case in ipairs({
		{ name = "raises", after = function() error("no run loop") end, text = "no run loop" },
		{ name = "returns no handle", after = function() return nil, true end, text = "(result: nil)" },
	}) do
		helpers.it("fails the reset when it " .. case.name .. ", and owes nothing to the next pause", function()
			Runtime.with_engine({}, function(world)
				local cancels = 0
				world.scheduler.after = case.after
				world.scheduler.cancel = function() cancels = cancels + 1; return true end
				helpers.assert_eq(dismiss(world), false)
				helpers.assert_eq(cancels, 0, "there is no timer to cancel")
				helpers.assert_eq(world.logged("error", "Prediction dismissal telemetry could not be scheduled"), 1)
				helpers.assert_eq(world.logged("error", case.text), 1)
				helpers.assert_eq(world.logged("error", "observer was not accepted"), 0)
				world.scheduler.cancel = nil
				world.scheduler.after = nil
				helpers.assert_eq(pause(world), true)
				helpers.assert_eq(#world.dismissed, 0)
			end)
		end)
	end

	helpers.it("cancels a timer that did not commit, and never writes from it", function()
		Runtime.with_engine({}, function(world)
			world.start_result = false
			helpers.assert_eq(dismiss(world), false)
			world.start_result = nil
			helpers.assert_eq(world.timers[1].live, false)
			world.timers[1].callback()
			helpers.assert_eq(#world.dismissed, 0)
			helpers.assert_eq(pause(world), true)
		end)
	end)
end)

helpers.describe("dismissal telemetry: rolling a refused timer back", function()
	for _, refusal in ipairs({ "answered false", "raised" }) do
		helpers.it("retries at the next pause a rollback that " .. refusal, function()
			Runtime.with_engine({}, function(world)
				local handle = { timer = {} }
				local cancels, settled = {}, false
				world.scheduler.after = function() return handle, false end
				world.scheduler.onSettled = function() return true end
				world.scheduler.cancel = function(owned)
					cancels[#cancels + 1] = owned
					if not settled and refusal == "raised" then error("stop refused") end
					return settled
				end
				helpers.assert_eq(dismiss(world), false)
				helpers.assert_eq(#cancels, 1)
				helpers.assert_eq(pause(world), false)
				helpers.assert_eq(#cancels, 2)
				helpers.assert_eq(world.logged("error", "Prediction telemetry timer remains owned: "), 1)
				settled = true
				helpers.assert_eq(pause(world), true)
				helpers.assert_eq(#cancels, 3)
				helpers.assert_eq(cancels[3], handle, "the exact timer is the one retried")
				helpers.assert_eq(pause(world), true)
				helpers.assert_eq(#cancels, 3, "a settled timer is not cancelled again")
			end)
		end)
	end

	helpers.it("owes nothing once the rollback of an uncommitted timer succeeded", function()
		Runtime.with_engine({}, function(world)
			local cancels = 0
			world.scheduler.after = function() return { timer = {} }, false end
			world.scheduler.onSettled = function() return true end
			world.scheduler.cancel = function() cancels = cancels + 1; return true end
			helpers.assert_eq(dismiss(world), false)
			helpers.assert_eq(pause(world), true)
			helpers.assert_eq(cancels, 1)
		end)
	end)
end)

helpers.describe("dismissal telemetry: a settlement nobody can observe", function()
	for _, case in ipairs({
		{ name = "refuses", observe = function() return false end, text = "was not accepted: false" },
		{ name = "raises", observe = function() error("observer table full") end, text = "observer table full" },
	}) do
		helpers.it("cancels the timer when its settlement observer " .. case.name, function()
			Runtime.with_engine({}, function(world)
				local deliver, cancels = nil, 0
				world.scheduler.after = function(_, callback)
					deliver = callback
					return { timer = {} }, true
				end
				world.scheduler.onSettled = case.observe
				world.scheduler.cancel = function() cancels = cancels + 1; return true end
				helpers.assert_eq(dismiss(world), false, "an unobservable timer cannot be reported scheduled")
				helpers.assert_eq(cancels, 1)
				helpers.assert_eq(world.logged("error",
					"Prediction telemetry settlement observer was not accepted: "), 1)
				helpers.assert_eq(world.logged("error", case.text), 1)
				helpers.assert_eq(world.logged("error", "(result: table: "), 1, "the refused timer is identified")
				helpers.assert_eq(deliver(), false)
				helpers.assert_eq(#world.dismissed, 0)
				helpers.assert_eq(pause(world), true)
				helpers.assert_eq(cancels, 1, "the rolled-back timer is no longer owned")
			end)
		end)

		helpers.it("keeps owning the timer when the observer " .. case.name .. " and the cancel fails", function()
			Runtime.with_engine({}, function(world)
				local cancels, settled = 0, false
				world.scheduler.after = function() return { timer = {} }, true end
				world.scheduler.onSettled = case.observe
				world.scheduler.cancel = function() cancels = cancels + 1; return settled end
				helpers.assert_eq(dismiss(world), false)
				helpers.assert_eq(pause(world), false)
				helpers.assert_eq(cancels, 2)
				settled = true
				helpers.assert_eq(pause(world), true)
				helpers.assert_eq(cancels, 3)
			end)
		end)
	end
end)

helpers.describe("dismissal telemetry: a global pause", function()
	helpers.it("settles every dismissal still waiting, not only the first", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			dismiss(world)
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(pause(world), true)
			helpers.assert_eq(world.timers[1].live, false)
			helpers.assert_eq(world.timers[2].live, false)
			world.timers[1].callback()
			world.timers[2].callback()
			helpers.assert_eq(#world.dismissed, 0)
		end)
	end)

	helpers.it("is refused while one of several timers will not stop, and names the failure", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			world.scheduler.cancel = function() error("timer wedged") end
			helpers.assert_eq(pause(world), false)
			helpers.assert_eq(world.logged("error", "timer wedged"), 1)
			world.scheduler.cancel = nil
			helpers.assert_eq(pause(world), true)
		end)
	end)

	helpers.it("is refused when a cancel settles the timer yet reports a failure", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			world.scheduler.cancel = function(handle) world.real_scheduler.cancel(handle); return false end
			helpers.assert_eq(pause(world), false, "a doubtful stop is never reported as settled")
		end)
	end)

	helpers.it("settles a timer something else already cancelled, and writes nothing from it", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			helpers.assert_eq(world.real_scheduler.cancelAll(), true)
			local cancels = 0
			world.scheduler.cancel = function() cancels = cancels + 1; return false end
			helpers.assert_eq(pause(world), true, "a stopped timer cannot hold the pause back")
			helpers.assert_eq(cancels, 0)
			world.timers[1].callback()
			helpers.assert_eq(#world.dismissed, 0)
		end)
	end)

	helpers.it("leaves the dismissals that come after it countable", function()
		Runtime.with_engine({}, function(world)
			dismiss(world)
			pause(world)
			dismiss(world)
			world.timers[2].callback()
			helpers.assert_eq(#world.dismissed, 1)
		end)
	end)
end)

--- Asserts that repeating one dismissal scenario retains nothing.
--- @param world table
--- @param cycle function One complete scenario.
local function assert_retains_nothing(world, cycle)
	local function run(times)
		for _ = 1, times do
			cycle()
			world.timers, world.dismissed = {}, {}
			world.clear()
		end
		collectgarbage()
		collectgarbage()
		return collectgarbage("count")
	end
	local before = run(20)
	local grown_kb = run(400) - before
	-- One forgotten owner is several hundred bytes: 400 of them exceed this by far.
	helpers.assert_true(grown_kb < 32, "400 dismissals retained " .. grown_kb .. " KB")
end

helpers.describe("dismissal telemetry: memory", function()
	helpers.it("keeps nothing of a dismissal once it was written", function()
		Runtime.with_engine({}, function(world)
			assert_retains_nothing(world, function()
				dismiss(world)
				world.timers[1].callback()
				helpers.assert_eq(#world.dismissed, 1)
			end)
		end)
	end)

	helpers.it("keeps nothing of a dismissal written after a late stop", function()
		Runtime.with_engine({}, function(world)
			assert_retains_nothing(world, function()
				dismiss(world)
				world.refuse_stop = true
				world.timers[1].callback()
				world.refuse_stop = false
				helpers.assert_eq(world.real_scheduler.retryCleanup(), true)
				helpers.assert_eq(#world.dismissed, 1)
			end)
		end)
	end)

	helpers.it("keeps nothing of a dismissal whose scheduling raised", function()
		Runtime.with_engine({}, function(world)
			world.scheduler.after = function() error("no run loop") end
			assert_retains_nothing(world, function() helpers.assert_eq(dismiss(world), false) end)
		end)
	end)

	helpers.it("keeps nothing of a timer that was rolled back", function()
		Runtime.with_engine({}, function(world)
			world.scheduler.after = function() return { timer = {} }, false end
			world.scheduler.cancel = function() return true end
			assert_retains_nothing(world, function() helpers.assert_eq(dismiss(world), false) end)
		end)
	end)

	helpers.it("keeps nothing of a timer rolled back for want of an observer", function()
		Runtime.with_engine({}, function(world)
			world.scheduler.after = function() return { timer = {} }, true end
			world.scheduler.onSettled = function() return false end
			world.scheduler.cancel = function() return true end
			assert_retains_nothing(world, function() helpers.assert_eq(dismiss(world), false) end)
		end)
	end)

	helpers.it("keeps nothing of a refused timer once it stops at last", function()
		Runtime.with_engine({}, function(world)
			assert_retains_nothing(world, function()
				world.start_result, world.refuse_stop = false, true
				helpers.assert_eq(dismiss(world), false)
				world.start_result, world.refuse_stop = nil, false
				helpers.assert_eq(world.real_scheduler.retryCleanup(), true)
			end)
		end)
	end)
end)
