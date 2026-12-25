--- tests/unit/platform/input/synthetic_input/batches/test_pump_callback.lua

--- ==============================================================================
--- MODULE: Synthetic Pump Trigger Handling
--- DESCRIPTION:
--- Hands native events to the running pump tap and checks what the frontmost
--- application receives: foreign events pass, reserved triggers never do, and a
--- payload is returned once, only while its publication is still authorized.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local FOREIGN_TAG = 12345


--- Builds a native event double that reads one user-data value.
--- @param value any Value the event returns.
--- @return table event
local function tagged(value)
	return { getProperty = function() return value end }
end


--- Runs a world holding one posted trigger that Quartz has not delivered yet.
--- @param callback function function(world, record).
--- @param publication table|nil Publication guards of the batch.
--- @param prepare function|nil function(fixture).
local function with_posted_trigger(callback, publication, prepare)
	Batches.run(function(world)
		local record = world.queue("x", "action", publication and publication(world))
		world.fixture.fire_next_timer()
		helpers.assert_eq(world.fixture.trigger_posts, 1, "the broker must have posted one trigger")
		callback(world, record)
	end, { deliver_trigger = false }, prepare)
end


helpers.describe("synthetic input batches: events the pump tap receives", function()
	helpers.it("lets every event it does not own through, silently", function()
		with_posted_trigger(function(world)
			local receive = world.fixture.active_tap.callback
			local foreign = {
				{ name = "no event", event = nil },
				{ name = "an event without properties", event = {} },
				{ name = "an unreadable event", event = { getProperty = function() error("unreadable", 0) end } },
				{ name = "a textual mark", event = tagged("mark") },
				{ name = "no mark", event = tagged(nil) },
				{ name = "a foreign mark", event = tagged(FOREIGN_TAG) },
			}
			for _, case in ipairs(foreign) do
				local consume, events = receive(case.event)
				helpers.assert_eq(consume, false, case.name .. " must reach the application")
				helpers.assert_nil(events, case.name .. " must bring no output")
			end
			helpers.assert_eq(world.input.stats().pending, 1, "the queued output must keep waiting")
			world.fixture.deliver_posted_trigger()
			world.settle()
			helpers.assert_eq(#world.logged("error"), 0, "foreign events are no failure")
		end)
	end)

	helpers.it("returns the payload once and swallows every later copy of its trigger", function()
		with_posted_trigger(function(world, record)
			local payload = record.batch.events
			local consume, events = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "the trigger must not reach the application")
			helpers.assert_true(events == payload and #events == 2, "the whole payload must be returned")
			helpers.assert_eq(world.input.stats().pending, 0, "the delivered batch is no longer pending")
			helpers.assert_eq(world.input.stats().action_handoffs, 1, "one delivery is one action")
			local again, more = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(again, true, "a late copy must not reach the application")
			helpers.assert_nil(more, "a late copy must not type the payload twice")
			world.settle()
			helpers.assert_eq(record.completions[1], "complete", "the delivery must complete its transaction")
			helpers.assert_eq(world.fixture.trigger_posts, 1, "a delivered batch must not be retried")
			helpers.assert_eq(world.input.stats().records, 2, "only the two payload marks stay known")
		end)
	end)
end)


helpers.describe("synthetic input batches: authority lost while the trigger travels", function()
	helpers.it("swallows the trigger and fails a payload whose publication ended", function()
		local live = true
		with_posted_trigger(function(world, record)
			live = false
			local consume, events = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "the trigger must not reach the application")
			helpers.assert_nil(events, "revoked output must not be typed")
			helpers.assert_eq(#world.logged("error"), 0, "no log may be written on the event-tap stack")
			helpers.assert_eq(world.input.stats().pending, 0, "the refused batch is no longer pending")
			helpers.assert_eq(world.input.stats().records, 0, "its marks must be forgotten")
			helpers.assert_eq(world.fixture.active_tap.stop_count, 0, "a healthy pump must survive the refusal")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
			helpers.assert_eq(world.input.stats().action_handoffs, 0, "nothing was handed to the application")
			world.assert_one_line("error", "publication is no longer current", "the refusal is reported later")
		end, function()
			return { current = function() return true end, cached = function() return live end }
		end)
	end)

	helpers.it("returns nothing when the authority check itself cancels the output", function()
		local record_seen
		with_posted_trigger(function(world, record)
			record_seen = record
			local consume, events = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "the trigger must not reach the application")
			helpers.assert_nil(events, "output cancelled during the check must not be typed")
			world.settle()
			helpers.assert_eq(record.completions[1], "cancelled", "the cancellation must win")
			helpers.assert_eq(world.input.stats().action_handoffs, 0, "nothing was handed to the application")
			helpers.assert_eq(#world.logged("error"), 0, "a cancellation is no failure")
			world.assert_idle("a cancelled batch leaves nothing behind")
		end, function(world)
			return { current = function() return true end, cached = function()
				if record_seen then world.input.cancel(record_seen.tx) end
				return true
			end }
		end)
	end)

	helpers.it("returns nothing when stopping the native watchdog cancels the output", function()
		local cancel
		with_posted_trigger(function(world, record)
			cancel = function() world.input.cancel(record.tx) end
			local consume, events = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "the trigger must not reach the application")
			helpers.assert_nil(events, "output cancelled during the delivery must not be typed")
			world.settle()
			helpers.assert_eq(record.completions[1], "cancelled", "the cancellation must win")
			helpers.assert_eq(#world.logged("error"), 0, "a cancellation is no failure")
			world.assert_idle("a cancelled batch leaves nothing behind")
		end, nil, function(fixture)
			Batches.shape_constructor(fixture.timer.delayed, "new", function(handle, _, delay)
				if delay == 0 then return end
				local native_stop = handle.stop
				handle.stop = function(self)
					local once = cancel
					cancel = nil
					if once then once() end
					return native_stop(self)
				end
			end)
		end)
	end)
end)


helpers.describe("synthetic input batches: a delivery that fails", function()
	helpers.it("recovers the trigger of a delivery that broke before its ownership was known", function()
		with_posted_trigger(function(world, record)
			local decode = world.input.decode_tag
			world.input.decode_tag = function() world.input.decode_tag = decode; error("ledger unavailable", 0) end
			local consume, events = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "a reserved trigger must never leak to the application")
			helpers.assert_nil(events, "a failed delivery must type nothing")
			helpers.assert_eq(#world.logged("error"), 0, "no log may be written on the event-tap stack")
			helpers.assert_eq(world.fixture.taps[1].stop_count, 1, "the broken pump must be retired")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
			helpers.assert_true(#world.logged("error", "ledger unavailable") >= 2,
				"both the pump and the batch must name the cause")
			world.assert_one_line("error", "dispatch failed - pump callback failed - ledger unavailable",
				"the batch says the pump failed it")
			world.assert_idle("a failed delivery leaves nothing behind")
		end)
	end)

	helpers.it("lets a foreign event through when its own reading broke once", function()
		with_posted_trigger(function(world)
			local decode = world.input.decode_tag
			local function break_once()
				world.input.decode_tag = function() world.input.decode_tag = decode; error("ledger unavailable", 0) end
			end
			break_once()
			local consume, events = world.fixture.active_tap.callback(tagged(FOREIGN_TAG))
			helpers.assert_eq(consume, false, "a foreign event must still reach the application")
			helpers.assert_nil(events, "a foreign event must bring no output")
			break_once()
			local reads = 0
			consume = world.fixture.active_tap.callback({ getProperty = function()
				reads = reads + 1
				if reads > 1 then error("unreadable", 0) end
				return FOREIGN_TAG
			end })
			helpers.assert_eq(consume, false, "an event that became unreadable must pass")
			helpers.assert_eq(world.input.stats().pending, 1, "the queued output must keep waiting")
			world.fixture.deliver_posted_trigger()
			world.settle()
		end)
	end)

	helpers.it("fails the payload when announcing the action breaks before the handoff", function()
		with_posted_trigger(function(world, record)
			world.input.register_action_listener("unit", function() end)
			world.fixture.delayed_handles[#world.fixture.delayed_handles].start = function() error(Batches.poison(1)) end
			local consume, events = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "the trigger must not reach the application")
			helpers.assert_nil(events, "a payload that failed before its handoff must not be typed")
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction must end failed")
			world.assert_one_line("error", "dispatch failed - pump callback failed - undescribable failure", "the batch names the cause")
		end)
	end)

	helpers.it("still returns a payload whose bookkeeping broke after the handoff", function()
		with_posted_trigger(function(world, record)
			local payload = record.batch.events
			for _, handle in ipairs(world.fixture.delayed_handles) do
				handle.start = function() return nil end
			end
			world.fixture.timer_broken = true
			local consume, events = world.fixture.deliver_posted_trigger()
			helpers.assert_eq(consume, true, "the trigger must not reach the application")
			helpers.assert_true(events == payload, "output already handed off must still be returned")
			helpers.assert_eq(world.fixture.taps[1].stop_count, 0, "the pump delivered and must keep running")
		end, nil, function(fixture)
			local do_after = fixture.timer.doAfter
			fixture.timer.doAfter = function(...)
				if fixture.timer_broken then error(Batches.poison(2)) end
				return do_after(...)
			end
		end)
	end)
end)
