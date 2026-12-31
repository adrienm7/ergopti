--- tests/unit/platform/input/synthetic_input/batches/test_fifo_watchdog.lua

--- ==============================================================================
--- MODULE: Synthetic FIFO Broker and Watchdog
--- DESCRIPTION:
--- Orders deferred batches through one broker timer and watches each posted trigger.
--- A lost trigger is posted again a bounded number of times, a broken watchdog or
--- broker fails its batch visibly, and the next batch is always served.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local API = "adapters.synthetic_input.dispatch: "


--- Fires the armed watchdog once.
--- @param world table Batches world.
local function expire_watchdog(world)
	helpers.assert_not_nil(world.fixture.fire_timer_matching(world.input.PUMP_DELIVERY_TIMEOUT_SEC),
		"a posted trigger must be watched")
end


--- Runs a world whose delayed timers are shaped before the adapter sees them.
--- @param shape function function(handle, index, delay, callback).
--- @param callback function function(world).
--- @param options table|nil Native fixture options.
local function with_delayed(shape, callback, options)
	Batches.run(callback, options, function(fixture)
		Batches.shape_constructor(fixture.timer.delayed, "new", shape)
	end)
end


helpers.describe("synthetic input batches: queueing a deferred batch", function()
	helpers.it("explains every misuse", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			Batches.assert_refused(API .. "callback batch cannot use the pump", "a callback batch",
				input.dispatch, input.begin_callback(record.tx))
			local batch = input.begin_batch(record.tx)
			input.keyStroke(batch, {}, "a")
			input.dispatch(batch)
			Batches.assert_refused(API .. "batch already dispatched", "a queued batch", input.dispatch, batch)
			helpers.assert_eq(input.stats().pending, 1, "a refused batch is not queued twice")
		end)
	end)

	helpers.it("completes an empty batch without a trigger", function()
		Batches.run(function(world)
			local record = world.open()
			helpers.assert_eq(world.input.dispatch(world.input.begin_batch(record.tx)), true, "an empty batch is accepted")
			helpers.assert_eq(#record.dispatches, 0, "its end is not reported on the caller's stack")
			world.input.seal(record.tx)
			world.settle()
			helpers.assert_eq(record.dispatches[1] .. record.completions[1], "dispatchedcomplete", "it is reported later")
			helpers.assert_eq(world.fixture.trigger_posts, 0, "nothing needs the pump")
			helpers.assert_eq(#world.fixture.taps, 0, "the pump must stay closed")
		end)
	end)

	helpers.it("fails the batch a refused broker timer strands, then serves the next one", function()
		Batches.run(function(world)
			world.fixture.fail_next_do_after = true
			local record = world.queue("a")
			helpers.assert_eq(record.scheduled, false, "the caller must read the refusal")
			helpers.assert_eq(world.input.stats().pending, 0, "the refused batch does not wait")
			world.assert_one_line("error", "FIFO broker timer could not be scheduled", "the refusal is reported")
			local successor = world.queue("b")
			helpers.assert_eq(successor.scheduled, true, "the next batch must be accepted")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the stranded transaction must end failed")
			helpers.assert_eq(successor.completions[1], "complete", "the next batch must be delivered")
			helpers.assert_eq(#world.fixture.taps, 1, "the refusal must not cost the pump")
		end)
	end)

	helpers.it("ignores the turn of a broker timer whose queue was already taken", function()
		Batches.run(function(world)
			world.queue("a")
			local stale = world.fixture.timers[1].callback
			local fence = world.input.claim_physical_fence(world.fixture.external_event())
			helpers.assert_eq(#fence.events, 2, "the physical key takes the waiting output with it")
			local record = world.queue("b")
			stale()
			helpers.assert_eq(world.fixture.trigger_posts, 0, "a turn of the emptied queue must start nothing")
			world.settle()
			helpers.assert_eq(world.fixture.trigger_posts, 1, "the new batch keeps its own turn")
			helpers.assert_eq(record.completions[1], "complete", "the new batch must be delivered")
		end)
	end)

	helpers.it("types many batches in the order they were queued", function()
		Batches.run(function(world)
			for _, key in ipairs({ "a", "b", "c", "d" }) do world.queue(key) end
			world.settle()
			local typed = {}
			for _, delivery in ipairs(world.fixture.pump_deliveries) do typed[#typed + 1] = delivery.events[1].key end
			helpers.assert_eq(table.concat(typed), "abcd", "the queue must keep its order")
			world.assert_idle("a delivered queue leaves nothing behind")
		end)
	end)
end)


helpers.describe("synthetic input batches: output behind a reservation", function()
	helpers.it("lets only the predecessor's own batches pass an unopened reservation", function()
		Batches.run(function(world)
			local input = world.input
			local predecessor = world.open("replacement")
			local reserved = input.prepare_reserved_successor(predecessor.tx, function()
				return input.emit_key_stroke({}, "return", 0)
			end)
			input.authorize_reserved_successor(reserved)
			input.commit_reserved_successor(reserved)
			local foreign = world.queue("f")
			local own = input.begin_batch(predecessor.tx)
			input.keyStroke(own, {}, "o")
			input.dispatch(own)
			for _ = 1, 12 do world.fixture.fire_next_timer() end
			helpers.assert_eq(#world.fixture.pump_deliveries, 1, "one batch may pass")
			helpers.assert_eq(world.fixture.pump_deliveries[1].events[1].key, "o", "it must be the predecessor's own")
			helpers.assert_eq(world.fixture.key_posts, 0, "the reservation must stay closed")
			input.seal(predecessor.tx)
			input.activate_reserved_successor(reserved)
			world.settle()
			helpers.assert_eq(world.fixture.key_attempts[1].key, "return", "the opened reservation must be typed")
			helpers.assert_eq(world.fixture.pump_deliveries[2].events[1].key, "f", "the other batch must follow it")
			helpers.assert_eq(foreign.completions[1], "complete", "the other transaction must complete")
			world.assert_idle("an opened reservation leaves nothing behind")
		end)
	end)
end)


helpers.describe("synthetic input batches: watching a posted trigger", function()
	helpers.it("posts a lost trigger again, and gives up after the budget", function()
		Batches.run(function(world)
			local record = world.queue("a")
			local successor = world.queue("b")
			world.fixture.fire_next_timer()
			local budget = world.input.PUMP_WATCHDOG_MAX_FAILURES
			for attempt = 1, budget - 1 do
				expire_watchdog(world)
				helpers.assert_eq(world.fixture.trigger_posts, attempt + 1, "a lost trigger must be posted again")
				helpers.assert_eq(#world.logged("warn", "0.250 s"), attempt, "each retry is reported with the timeout")
				helpers.assert_eq(world.input.stats().pending, 2, "nothing may be dropped yet")
			end
			expire_watchdog(world)
			helpers.assert_eq(world.input.stats().pending, 1, "the lost batch must be given up")
			world.assert_one_line("error", "repeatedly timed out", "giving up is reported once")
			helpers.assert_eq(world.input.stats().pump_started, true, "a fresh pump must swallow late triggers")
			helpers.assert_eq(#world.fixture.taps, 2, "the suspect pump must be replaced once")
			for _, trigger in ipairs(world.fixture.triggers) do
				local consume, events = world.fixture.deliver_posted_trigger(trigger)
				helpers.assert_eq(consume, true, "a late trigger must not reach the application")
				helpers.assert_nil(events, "a late trigger must type nothing")
			end
			world.fixture.deliver_trigger = true
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the lost transaction must end failed")
			helpers.assert_eq(successor.completions[1], "complete", "the next batch must be delivered")
		end, { deliver_trigger = false })
	end)

	helpers.it("counts the lost triggers of each batch apart", function()
		Batches.run(function(world)
			for _ = 1, 3 do
				local record = world.queue("a")
				world.fixture.deliver_trigger = false
				world.fixture.fire_next_timer()
				for _ = 1, 3 do expire_watchdog(world) end
				world.fixture.deliver_posted_trigger()
				world.settle()
				helpers.assert_eq(record.completions[1], "complete", "a batch delivered within its budget must pass")
			end
			helpers.assert_eq(#world.fixture.taps, 1, "retries alone must not replace a healthy pump")
		end)
	end)

	helpers.it("fails the batch when the pump cannot come back for the retry", function()
		Batches.run(function(world)
			local record = world.queue("a")
			world.fixture.fire_next_timer()
			world.fixture.taps[1].enabled = false
			world.fixture.tap_should_enable = false
			expire_watchdog(world)
			world.assert_one_line("error", "synthetic pump could not restart", "the refusal is reported")
			helpers.assert_eq(world.input.stats().pending, 0, "the batch must not wait for ever")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
			helpers.assert_eq(world.fixture.trigger_posts, 1, "no trigger may be posted without a pump")
		end, { deliver_trigger = false })
	end)

	helpers.it("does nothing when a retired watchdog fires late", function()
		local fires = {}
		with_delayed(function(_, _, delay, callback)
			if delay > 0 then fires[#fires + 1] = callback end
		end, function(world)
			local record = world.queue("a")
			world.settle()
			helpers.assert_eq(#fires, 1, "one watchdog serves every batch")
			fires[1]()
			helpers.assert_eq(world.fixture.trigger_posts, 1, "a delivered batch must not be posted again")
			helpers.assert_eq(#world.logged("error") + #world.logged("warn"), 0, "a late wake is no failure")
			world.queue("b")
			world.settle()
			helpers.assert_eq(#fires, 1, "the watchdog must be reused")
			helpers.assert_eq(record.completions[1], "complete", "the first batch stays complete")
		end)
	end)
end)


helpers.describe("synthetic input batches: a suspect pump that cannot be closed", function()
	helpers.it("still gives the batch up when closing the suspect pump raises an error nothing can describe", function()
		Batches.run(function(world)
			local record = world.queue("a")
			world.fixture.fire_next_timer()
			for _ = 1, world.input.PUMP_WATCHDOG_MAX_FAILURES - 1 do expire_watchdog(world) end
			local pump = world.fixture.taps[1]
			local stop, attempts = pump.stop, 0
			pump.stop = function(self)
				attempts = attempts + 1
				if attempts == 1 then error(Batches.poison(1)) end
				return stop(self)
			end
			expire_watchdog(world)
			world.assert_one_line("error", "pump watchdog failed", "the first failure is reported")
			world.assert_one_line("error", "synthetic pump watchdog repeatedly failed", "the batch is given up once")
			helpers.assert_eq({ world.input.stats().pending, attempts }, { 0, 2 }, "the pump is closed at the second try")
			local successor = world.queue("b")
			world.fixture.deliver_trigger = true
			world.settle()
			helpers.assert_eq({ record.completions[1], successor.completions[1] }, { "failed", "complete" })
		end, { deliver_trigger = false })
	end)
end)


helpers.describe("synthetic input batches: a watchdog that cannot serve", function()
	helpers.it("fails the batch before any trigger, names the answer and recovers", function()
		for _, case in ipairs(Batches.UNUSABLE_TIMERS) do
			local broken = true
			Batches.run(function(world)
				local record = world.queue("a")
				world.settle()
				helpers.assert_eq(record.completions[1], "failed", case.name .. " must fail the batch")
				helpers.assert_eq(world.fixture.trigger_posts, 0, case.name .. ": an unwatched trigger must not be posted")
				world.assert_one_line("error", "pump watchdog - " .. case.cause, case.name .. " is named")
				world.assert_one_line("error", "could not be armed before trigger post", case.name .. " is the batch's cause")
				helpers.assert_eq(world.fixture.taps[1].stop_count, 1, "a pump that carried nothing is closed")
				helpers.assert_eq(world.input.stats().records, 0, "no mark may stay")
				broken = false
				local successor = world.queue("b")
				world.settle()
				helpers.assert_eq(successor.completions[1], "complete", "the next batch must recover")
			end, nil, function(fixture)
				local native = fixture.timer.delayed.new
				fixture.timer.delayed.new = function(delay, ...)
					if delay > 0 and broken then return case.make() end
					return native(delay, ...)
				end
			end)
		end
	end)

	helpers.it("stops one that refused to start, which could fire on the next batch", function()
		local stops = 0
		Batches.run(function(world)
			local record = world.queue("x")
			world.settle()
			helpers.assert_eq({ record.completions[1], stops }, { "failed", 1 })
		end, { watchdog_start_returns_nil = true }, function(fixture)
			Batches.shape_constructor(fixture.timer.delayed, "new", function(handle, _, delay)
				if delay == 0 then return nil end
				local stop = handle.stop
				function handle:stop() stops = stops + 1; return stop(self) end
			end)
		end)
	end)

	helpers.it("makes a new watchdog after one refused to start", function()
		for _, answer in ipairs({ "nothing", "false", "error" }) do
			local created = 0
			with_delayed(function(handle, _, delay)
				if delay == 0 then return end
				created = created + 1
				if created > 1 then return end
				handle.start = function()
					if answer == "error" then error("start refused", 0) end
					if answer == "false" then return false end
				end
			end, function(world)
				local record = world.queue("a")
				world.settle()
				helpers.assert_eq(record.completions[1], "failed", "a watchdog that answers " .. answer .. " must fail the batch")
				helpers.assert_eq(world.fixture.trigger_posts, 0, "an unwatched trigger must not be posted")
				world.assert_one_line("error", "Cannot arm", "the refusal is reported")
				local successor = world.queue("b")
				world.settle()
				helpers.assert_eq(successor.completions[1], "complete", "the next batch must recover")
				helpers.assert_eq(created, 2, "the refused watchdog must be replaced once")
			end)
		end
	end)
end)
