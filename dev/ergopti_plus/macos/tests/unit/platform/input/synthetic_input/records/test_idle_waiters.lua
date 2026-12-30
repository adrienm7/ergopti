--- tests/unit/platform/input/synthetic_input/records/test_idle_waiters.lua

--- ==============================================================================
--- MODULE: Synthetic Input Idle Waiter Tests
--- DESCRIPTION:
--- Pause and reload wait for the adapter to be idle: every kind of accepted work
--- holds them back, each waiter runs once when the last one ends, and a served
--- waiter leaves neither a timer nor memory behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.synthetic_input_fixture")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- Fires the pending idle waiter timers once each.
local function tick(synthetic, fixture)
	local due = {}
	for _, entry in ipairs(fixture.timers) do
		if entry.recurring and entry.delay == synthetic.IDLE_WAITER_TICK_SEC then due[#due + 1] = entry end
	end
	for _, entry in ipairs(due) do
		if not entry.stopped then entry.callback() end
	end
	return #due
end

--- Counts the idle waiter timers still running.
local function running(fixture)
	local count = 0
	for _, entry in ipairs(fixture.timers) do
		if entry.recurring and entry.running then count = count + 1 end
	end
	return count
end

--- Each kind of accepted work: how it starts, returning how it ends.
local WORK = {
	["an open transaction"] = function(synthetic)
		local tx = synthetic.begin("unit.work", "action")
		return function() synthetic.seal(tx) end
	end,
	["an action deferred behind the callback"] = function(synthetic, fixture)
		synthetic.defer_after_callback("unit", function() end)
		return function() fixture.fire_timer_matching(0) end
	end,
	["a prepared mouse event"] = function(synthetic)
		local owner = assert(synthetic.prepare_mouse_event("unit.work", Fixture.LEFT_MOUSE_DOWN,
			{ x = 1, y = 2 }, { phase = "down" }))
		return function() synthetic.post_mouse_event(owner) end
	end,
	["a timer that would not stop"] = function(synthetic, fixture)
		fixture.options.timer_stop_failures_by_call = { [1] = 2 }
		synthetic.when_idle(function() end)
		fixture.fire_timer_matching(0)
		assert_eq(synthetic.stats().pending_periodic_cleanup, 1, "the refused stop is a debt")
		local stubborn = fixture.timers[1]
		return function() stubborn.callback() end
	end,
}

helpers.describe("synthetic input: idle waiters wait for every kind of work", function()
	helpers.it("holds the waiter and the pause fence back until the work ends", function()
		for label, start in pairs(WORK) do
			World.run({ prepare = World.install_mouse }, function(synthetic, fixture)
				local finish = start(synthetic, fixture)
				local calls = 0
				assert_eq(synthetic.when_idle(function() calls = calls + 1 end), true, label .. ": accepted")
				local waiter = fixture.timers[#fixture.timers]
				waiter.callback()
				assert_eq(calls, 0, label .. " holds the waiter back")
				assert_eq(synthetic.acquire_admission_fence("pause"), nil, label .. " holds the fence back")
				finish()
				if not waiter.stopped then waiter.callback() end
				World.settle(fixture)
				assert_eq(calls, 1, label .. ": the waiter runs when it ends")
				assert_eq(running(fixture), 0, label .. ": no timer is left running")
				helpers.assert_not_nil(synthetic.acquire_admission_fence("pause"), label .. ": idle at last")
			end)
		end
	end)

	helpers.it("runs every waiter once, in order, even when one fails", function()
		World.run(nil, function(synthetic, fixture)
			local tx = synthetic.begin("unit.work", "action")
			local order = {}
			for index = 1, 4 do
				synthetic.when_idle(function()
					order[#order + 1] = index
					if index == 2 then error("waiter exploded") end
				end)
			end
			synthetic.seal(tx)
			assert_eq(#order, 0, "never inside the call that ended the work")
			World.settle(fixture)
			assert_eq(order, { 1, 2, 3, 4 }, "each once, in order")
			assert_eq(World.logged(fixture, "error"), 1, "the failure is visible")
			assert_eq(running(fixture), 0, "every timer is stopped")
			assert_eq(tick(synthetic, fixture), 4, "the four spent timers are still listed")
			assert_eq(#order, 4, "a spent timer calls nobody")
		end)
	end)

	helpers.it("wakes a waiter without its timer when it registers on an idle adapter", function()
		World.run(nil, function(synthetic, fixture)
			local calls = 0
			synthetic.when_idle(function() calls = calls + 1 end)
			assert_eq(calls, 0, "never inside the caller")
			helpers.assert_not_nil(fixture.fire_timer_matching(0), "an immediate wake is pending")
			assert_eq(calls, 1, "served at once")
		end)
	end)
end)

helpers.describe("synthetic input: a waiter whose timer refuses to stop", function()
	helpers.it("is reported once, and served once the timer has stopped", function()
		World.run({ timer_stop_failures_by_call = { [1] = 3 } }, function(synthetic, fixture)
			local calls = 0
			synthetic.when_idle(function() calls = calls + 1 end)
			World.settle(fixture)
			for attempt = 1, 2 do
				tick(synthetic, fixture)
				World.settle(fixture)
				assert_eq(calls, 0, "attempt " .. attempt .. " still refused")
				assert_eq(synthetic.stats().pending_periodic_cleanup, 1, "one debt, however often it is retried")
			end
			assert_eq(World.logged(fixture, "error"), 1, "one line for the whole episode")
			tick(synthetic, fixture)
			World.settle(fixture)
			assert_eq(calls, 1, "served when the timer finally stops")
			assert_eq(synthetic.stats().pending_periodic_cleanup, 0, "no debt left")
		end)
	end)

	helpers.it("reports a scheduler that refused the timer", function()
		World.run({ fail_on_timer_new_call = 1 }, function(synthetic, fixture)
			local calls = 0
			assert_eq(synthetic.when_idle(function() calls = calls + 1 end), false, "not accepted")
			assert_eq(#fixture.timers > 0 and World.logged(fixture, "error") or 0, 0, "nothing logged inline")
			World.settle(fixture)
			assert_eq(World.logged(fixture, "error"), 1, "the refusal is logged")
			assert_eq(calls, 0, "a refused waiter is never served")
			helpers.assert_not_nil(synthetic.acquire_admission_fence("pause"), "and holds nothing back")
		end)
	end)
end)

helpers.describe("synthetic input: a served waiter is released", function()
	helpers.it("keeps no reference to its callback", function()
		for label, options in pairs({
			["served by its own timer"] = {},
			["served after a refused stop"] = { timer_stop_failures_by_call = { [1] = 1 } },
		}) do
			World.run(options, function(synthetic, fixture)
				local alive = setmetatable({}, { __mode = "k" })
				-- Deferred work ends without waking the waiters: their timer serves them.
				synthetic.defer_after_callback("unit", function() end)
				do
					local calls = 0
					local function served() calls = calls + 1 end
					alive[served] = true
					synthetic.when_idle(served)
					World.settle(fixture)
					tick(synthetic, fixture)
					tick(synthetic, fixture)
					assert_eq(calls, 1, label)
				end
				fixture.timers = {}
				collectgarbage()
				collectgarbage()
				assert_eq(next(alive), nil, label .. ": the callback can be collected")
			end)
		end
	end)
end)
