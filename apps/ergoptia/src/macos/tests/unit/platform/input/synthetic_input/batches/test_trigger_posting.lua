--- tests/unit/platform/input/synthetic_input/batches/test_trigger_posting.lua

--- ==============================================================================
--- MODULE: Synthetic Pump Trigger Posting
--- DESCRIPTION:
--- Posts the broker trigger that brings a deferred batch to the pump. A trigger
--- Quartz cannot build fails its batch with the cause, authority is checked at the
--- last moment, and a watchdog whose own work breaks still ends the batch.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

--- Queues one batch, starts it and returns its record.
--- @param world table Batches world.
--- @param publication table|nil Publication guards.
--- @return table record
local function start_one(world, publication)
	local record = world.queue("a", "action", publication)
	world.fixture.fire_next_timer()
	return record
end


helpers.describe("synthetic input batches: building the trigger", function()
	helpers.it("marks the trigger as the control event of its batch", function()
		for _, effect in ipairs({ "action", "replacement" }) do
			Batches.run(function(world)
				local record = world.open(effect, nil, "unit.trigger")
				world.input.discard_batch(world.input.begin_batch(record.tx))
				local batch = world.input.begin_batch(record.tx)
				world.input.keyStroke(batch, {}, "a")
				world.input.dispatch(batch)
				-- The end of the discarded batch is told first, then the broker turns.
				for _ = 1, 2 do world.fixture.fire_next_timer() end
				local mark = world.provenance_of(world.fixture.last_trigger)
				helpers.assert_eq(mark.phase, "trigger", "the trigger is told from a key")
				helpers.assert_eq(mark.control, true, "the trigger is no payload")
				helpers.assert_eq(mark.loopback, false, "the trigger is no loopback")
				helpers.assert_eq(mark.ordinal, 0, "the trigger is no key of the batch")
				helpers.assert_eq(mark.batch, 2, "the trigger names its batch")
				helpers.assert_eq(mark.generation, 1, "the trigger names its transaction")
				helpers.assert_eq(mark.owner, "unit.trigger", "the trigger names its producer")
				helpers.assert_eq(mark.effect, effect, "the trigger keeps the effect of its transaction")
				helpers.assert_eq(#world.fixture.last_trigger.modifiers, 0, "the trigger holds no modifier")
			end, { deliver_trigger = false })
		end
	end)

	helpers.it("fails the batch and closes the pump when no trigger can be built", function()
		local faults = {
			{ cause = "hs.mouse.absolutePosition returned nil", break_it = function(fixture)
				fixture.hs_overrides.mouse.absolutePosition = function() return nil end
			end },
			{ cause = "newMouseEvent returned nil for pump trigger", break_it = function(fixture)
				fixture.eventtap.event.newMouseEvent = function() return nil end
			end },
			{ cause = "pump trigger event contract is incomplete", break_it = function(fixture)
				fixture.eventtap.event.newMouseEvent = function() return { post = function() end } end
			end },
			{ cause = "pump trigger event contract is incomplete", break_it = function(fixture)
				fixture.eventtap.event.newMouseEvent = function() return { setProperty = function() end } end
			end },
		}
		for _, fault in ipairs(faults) do
			Batches.run(function(world)
				local record = start_one(world)
				world.assert_one_line("error", fault.cause, "the missing piece is named")
				helpers.assert_eq(world.fixture.taps[1].stop_count, 1, "a pump that will receive nothing is closed")
				helpers.assert_eq(world.input.stats().records, 0, "no mark may stay")
				world.settle()
				helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
				world.assert_idle("a batch without a trigger leaves nothing behind")
			end, nil, fault.break_it)
		end
	end)
end)


helpers.describe("synthetic input batches: a failure the log cannot take", function()
	helpers.it("ends the batch all the same, and posts the next one", function()
		local broken = true
		Batches.run(function(world)
			local log_error = world.fixture.logger.error
			world.fixture.logger.error = function(log, format, ...)
				if format:find("dispatch failed", 1, true) then error("log unavailable", 0) end
				return log_error(log, format, ...)
			end
			local record = world.queue("a", "action")
			pcall(world.fixture.fire_next_timer)
			broken = false
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
			local following = world.queue("b", "action")
			world.settle()
			helpers.assert_eq(following.completions[1], "complete", "the next output must arrive")
			world.assert_idle("a failure the log refused leaves nothing behind")
		end, nil, function(fixture)
			local new_event = fixture.eventtap.event.newMouseEvent
			fixture.eventtap.event.newMouseEvent = function(...) return not broken and new_event(...) or nil end
		end)
	end)
end)


helpers.describe("synthetic input batches: a trigger post that raises", function()
	helpers.it("keeps the pump open when the post itself raised, since the trigger may still come", function()
		Batches.run(function(world)
			local record = start_one(world)
			world.assert_one_line("error", "post refused", "the cause is named")
			helpers.assert_eq(world.fixture.taps[1].stop_count, 0, "the pump must stay to swallow a late trigger")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
		end, nil, function(fixture)
			Batches.shape_constructor(fixture.eventtap.event, "newMouseEvent", function(event)
				event.post = function() error("post refused", 0) end
			end)
		end)
	end)

	helpers.it("does not fail a payload that was delivered before the post raised", function()
		Batches.run(function(world)
			local record = start_one(world)
			world.settle()
			helpers.assert_eq(#world.fixture.pump_deliveries[1].events, 2, "the payload must be delivered")
			helpers.assert_eq(record.completions[1], "complete", "delivered output is a success")
			helpers.assert_eq(#world.logged("error"), 0, "delivered output is no failure")
		end, nil, function(fixture)
			Batches.shape_constructor(fixture.eventtap.event, "newMouseEvent", function(event)
				local native = event.post
				event.post = function(self) native(self); error("post refused", 0) end
			end)
		end)
	end)
end)


helpers.describe("synthetic input batches: authority before the trigger", function()
	helpers.it("posts no trigger for output whose authority ended", function()
		Batches.run(function(world)
			local record = start_one(world, {
				current = function() return false end, cached = function() return true end })
			helpers.assert_eq(world.fixture.trigger_posts, 0, "unauthorized output must not be posted")
			world.assert_one_line("error", "publication is no longer current", "the refusal is reported at once")
			helpers.assert_eq(world.fixture.taps[1].stop_count, 0, "a healthy pump must survive the refusal")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
		end)
	end)

	helpers.it("posts no trigger when the authority check cancels the output", function()
		Batches.run(function(world)
			local record
			record = world.queue("a", "action", {
				current = function() world.input.cancel(record.tx); return true end,
				cached = function() return true end,
			})
			world.settle()
			helpers.assert_eq(world.fixture.trigger_posts, 0, "cancelled output must not be posted")
			helpers.assert_eq(record.completions[1], "cancelled", "the cancellation must win")
			helpers.assert_eq(#world.logged("error"), 0, "a cancellation is no failure")
		end)
	end)
end)


--- Loses one trigger while the pump is disabled and its warning cannot be written:
--- the watchdog's own work raises.
--- @param callback function function(world, record).
--- @param faults integer How many warnings raise.
--- @param prepare function|nil function(world) run before the watchdog expires.
local function with_broken_watchdog(callback, faults, prepare)
	Batches.run(function(world)
		local record = start_one(world)
		local warn = world.fixture.logger.warn
		if prepare then prepare(world) end
		local left = faults
		world.fixture.taps[#world.fixture.taps].enabled = false
		world.fixture.logger.warn = function(log, format, ...)
			if left > 0 and format:find("disabled", 1, true) then
				left = left - 1
				error("log unavailable", 0)
			end
			return warn(log, format, ...)
		end
		world.fixture.fire_timer_matching(world.input.PUMP_DELIVERY_TIMEOUT_SEC)
		callback(world, record)
	end, { deliver_trigger = false })
end


helpers.describe("synthetic input batches: a watchdog whose own work breaks", function()
	helpers.it("posts the trigger again once the pump is back", function()
		with_broken_watchdog(function(world, record)
			world.assert_one_line("error", "watchdog failed - log unavailable", "the cause is reported")
			helpers.assert_eq(world.fixture.trigger_posts, 2, "the lost trigger must still be posted again")
			helpers.assert_eq(#world.fixture.taps, 2, "the disabled pump must be replaced")
			world.fixture.deliver_posted_trigger()
			world.settle()
			helpers.assert_eq(record.completions[1], "complete", "the output must arrive")
		end, 1)
	end)

	helpers.it("fails the batch when the pump does not come back", function()
		with_broken_watchdog(function(world, record)
			world.assert_one_line("error", "synthetic pump could not recover", "the batch names its cause")
			helpers.assert_eq(world.fixture.trigger_posts, 1, "no trigger may be posted without a pump")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
		end, 1, function(world) world.fixture.tap_should_enable = false end)
	end)

	helpers.it("fails the batch when the recovery breaks too", function()
		with_broken_watchdog(function(world, record)
			world.assert_one_line("error", "recovery failed - log unavailable", "the second cause is reported")
			world.assert_one_line("error", "dispatch failed - synthetic pump watchdog recovery failed", "the batch names it")
			helpers.assert_eq(world.input.stats().pending, 0, "the batch must not wait for ever")
			helpers.assert_eq(world.fixture.taps[1].stop_count, 1, "the suspect pump must be closed")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
		end, 2)
	end)

	helpers.it("gives up after the budget when it keeps breaking", function()
		Batches.run(function(world)
			local record = start_one(world)
			local warn, broken = world.fixture.logger.warn, 0
			world.fixture.logger.warn = function(log, format, ...)
				if format:find("disabled", 1, true) then
					broken = broken + 1
					if broken % 2 == 1 then error("log unavailable", 0) end
				end
				return warn(log, format, ...)
			end
			local expiries = 0
			while world.input.stats().pending > 0 and expiries < 20 do
				world.fixture.taps[#world.fixture.taps].enabled = false
				helpers.assert_not_nil(world.fixture.fire_timer_matching(world.input.PUMP_DELIVERY_TIMEOUT_SEC),
					"a waiting batch must be watched")
				expiries = expiries + 1
			end
			helpers.assert_eq(expiries, world.input.PUMP_WATCHDOG_MAX_FAILURES, "each expiry is one failure of the budget")
			world.assert_one_line("error", "repeatedly timed out", "giving up is reported once")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
		end, { deliver_trigger = false })
	end)
end)
