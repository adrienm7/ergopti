--- tests/unit/platform/input/synthetic_input/batches/test_siblings_after_a_fault.lua

--- ==============================================================================
--- MODULE: Synthetic Batch Siblings After a Fault
--- DESCRIPTION:
--- One batch that fails or is cancelled gives the pump, its watchdog and its turn
--- back at once: the batch behind it is still typed, and never too early.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

--- Fires only the turns that are due at once: no watchdog has the time to expire.
local function settle_now(world)
	for _ = 1, 40 do
		if world.fixture.fire_timer_matching(0) == nil then return end
	end
	error("the immediate turns never end", 0)
end

helpers.describe("synthetic input batches: the batch behind a faulty one", function()
	helpers.it("is typed at once after one that was delivered, or returned to a key", function()
		Batches.run(function(world)
			local first, second = world.queue("a"), world.queue("b")
			settle_now(world)
			helpers.assert_eq({ first.completions[1], second.completions[1] }, { "complete", "complete" })
			world.fixture.deliver_trigger = false
			local adopted = world.queue("c")
			world.fixture.fire_timer_matching(0)
			helpers.assert_eq(#world.input.claim_physical_fence(world.fixture.external_event(nil, 42)).events, 2)
			world.fixture.deliver_trigger = true
			local last = world.queue("d")
			settle_now(world)
			helpers.assert_eq({ adopted.completions[1], last.completions[1] }, { "complete", "complete" })
			helpers.assert_eq(#world.logged("error"), 0)
		end)
	end)

	helpers.it("is typed after a trigger whose post raised", function()
		Batches.run(function(world)
			local first, second = world.queue("a"), world.queue("b")
			settle_now(world)
			helpers.assert_eq(first.completions[1], "failed", "the raised post fails its own batch")
			helpers.assert_eq(second.completions[1], "complete", "its watchdog is free for the next one")
			helpers.assert_eq(#world.logged("error"), 1, "one fault is one line")
			world.settle()
			world.assert_idle("both batches are over")
		end, nil, function(fixture)
			Batches.shape_constructor(fixture.eventtap.event, "newMouseEvent", function(event, count)
				if count == 1 then event.post = function() error("post refused", 0) end end
			end)
		end)
	end)

	helpers.it("is typed after the one in flight was cancelled", function()
		Batches.run(function(world)
			local first, second = world.queue("a"), world.queue("b")
			world.fixture.fire_next_timer()
			helpers.assert_eq(world.fixture.trigger_posts, 1, "the first batch is in flight")
			helpers.assert_eq(world.input.cancel(first.tx), true)
			world.fixture.deliver_trigger = true
			settle_now(world)
			helpers.assert_eq(first.completions[1], "cancelled")
			helpers.assert_eq(second.completions[1], "complete", "the watchdog of the cancelled batch is free")
			helpers.assert_eq(#world.logged("error"), 0, "a cancellation is no failure")
		end, { deliver_trigger = false })
	end)

	helpers.it("still waits for the one in flight when a third one is cancelled", function()
		Batches.run(function(world)
			world.queue("a")
			local second, third = world.queue("b"), world.queue("c")
			world.fixture.fire_next_timer()
			helpers.assert_eq(world.input.cancel(third.tx), true)
			for _ = 1, 6 do world.fixture.fire_timer_matching(0) end
			helpers.assert_eq(world.fixture.trigger_posts, 1, "the second trigger waits for the first batch")
			world.fixture.deliver_posted_trigger()
			world.fixture.deliver_trigger = true
			world.settle()
			helpers.assert_eq(second.completions[1], "complete")
		end, { deliver_trigger = false })
	end)

	helpers.it("arms nothing once the queue is empty", function()
		Batches.run(function(world)
			world.queue("a")
			world.settle()
			helpers.assert_eq(world.fixture.do_after_calls, 2, "one turn to start, one to confirm")
		end)
	end)
end)

helpers.describe("synthetic input batches: a refused broker turn", function()
	helpers.it("leaves a healthy pump open", function()
		Batches.run(function(world)
			world.queue("a")
			world.settle()
			world.fixture.fail_next_do_after = true
			local refused = world.queue("b")
			world.settle()
			helpers.assert_eq(refused.completions[1], "failed")
			helpers.assert_eq(world.fixture.taps[1].stop_count, 0, "the pump had no part in it")
		end)
	end)

	helpers.it("takes an empty batch once", function()
		Batches.run(function(world)
			local record = world.open("action")
			local batch = world.input.begin_batch(record.tx)
			helpers.assert_eq(world.input.dispatch(batch), true)
			Batches.assert_refused("batch already dispatched", "a second dispatch", world.input.dispatch, batch)
		end)
	end)
end)

helpers.describe("synthetic input batches: giving a lost batch up", function()
	helpers.it("types the next one although the line that tells the fault cannot be written", function()
		Batches.run(function(world)
			require("core.logger.engine.logger").error = function() error("disk full", 0) end
			local broken = world.queue("a", "action", { current = function() return false end, cached = function() return false end })
			world.settle()
			helpers.assert_eq(broken.completions[1], "failed", "the batch ends")
			local next_one = world.queue("b")
			world.settle()
			helpers.assert_eq(next_one.completions[1], "complete")
			world.assert_idle("nothing is left waiting")
		end)
	end)

	helpers.it("ends it even when its last report cannot be written", function()
		Batches.run(function(world)
			local record = world.queue("a")
			world.fixture.fire_next_timer()
			local write, refused = world.fixture.logger.error, 0
			world.fixture.logger.error = function(channel, format, ...)
				if string.format(format, ...):find("repeatedly timed out", 1, true) and refused == 0 then
					refused = 1
					error("disk full", 0)
				end
				return write(channel, format, ...)
			end
			for _ = 1, world.input.PUMP_WATCHDOG_MAX_FAILURES do
				world.fixture.fire_timer_matching(world.input.PUMP_DELIVERY_TIMEOUT_SEC)
			end
			helpers.assert_eq(refused, 1)
			helpers.assert_eq(world.input.stats().pending, 0, "the batch is over")
			helpers.assert_eq(world.fixture.trigger_posts, world.input.PUMP_WATCHDOG_MAX_FAILURES, "no trigger past its budget")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed")
		end, { deliver_trigger = false })
	end)
end)

helpers.describe("synthetic input batches: transactions that are over", function()
	helpers.it("can be neither cancelled nor failed any more", function()
		Batches.run(function(world)
			local record = world.queue("a")
			world.settle()
			helpers.assert_eq(world.input.cancel(record.tx), false, "complete output is not cancelled")
			helpers.assert_eq(world.input.fail(record.tx, "late"), false, "nor failed")
			helpers.assert_eq({ record.tx.cancelled, record.tx.failed }, { false, false })
		end)
	end)

	helpers.it("are not failed once cancelled, even before their last output settled", function()
		Batches.run(function(world)
			local record = world.open("action")
			local batch = world.input.begin_callback(record.tx)
			world.input.keyStroke(batch, {}, "a")
			world.input.finish_callback(batch, true)
			helpers.assert_eq(world.input.cancel(record.tx), true)
			helpers.assert_eq(world.input.fail(record.tx, "late"), false)
			world.settle()
			helpers.assert_eq(record.completions[1], "cancelled")
		end)
	end)

	helpers.it("cancel a producer whose loopback was already typed", function()
		Batches.run(function(world)
			local record = world.open("action")
			local token = world.input.retain(record.tx)
			helpers.assert_eq(world.input.emit_loopback_key_stroke({}, "f16", 0, record.tx), true)
			for _ = 1, 6 do world.fixture.fire_timer_matching(world.input.PERIODIC_OWNER_TICK_SEC) end
			helpers.assert_eq(world.fixture.key_posts, 2, "the pair is out")
			helpers.assert_eq(world.input.cancel(record.tx), true, "no loopback is left to wait for")
			helpers.assert_eq(token.active, false)
			world.settle()
			world.assert_idle("the cancelled producer")
		end)
	end)

	helpers.it("lend a collector only a token that is still held", function()
		Batches.run(function(world)
			local record, tokens = world.open("action"), {}
			for index = 1, 12 do tokens[index] = world.input.retain(record.tx) end
			world.input.seal(record.tx)
			for index = 1, 11 do world.input.release(record.tx, tokens[index]) end
			world.input.enter_callback()
			world.input.with_transaction(record.tx, function() world.input.emit_key_stroke({}, "a", 0) end)
			local _, events = world.input.leave_callback(true)
			helpers.assert_eq(#events, 2)
			world.input.release(record.tx, tokens[12])
			world.settle()
			helpers.assert_eq(record.completions[1], "complete")
		end)
	end)
end)
