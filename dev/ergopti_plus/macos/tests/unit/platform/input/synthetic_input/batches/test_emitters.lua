--- tests/unit/platform/input/synthetic_input/batches/test_emitters.lua

--- ==============================================================================
--- MODULE: Synthetic Emitters
--- DESCRIPTION:
--- Emits keys and text into an ambient callback or through the deferred pump. A
--- refused emission raises or answers false, cancels its whole transaction, and an
--- emission without a transaction opens and closes one of its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local API = "adapters.synthetic_input."
local MALFORMED_TEXT = "ab\xff"

local EMITTERS = {
	{ name = "emit_key_stroke", label = "key-stroke", emit = function(input, tx) return input.emit_key_stroke({}, "a", 0, tx) end },
	{ name = "emit_key_strokes", label = "key-strokes", emit = function(input, tx) return input.emit_key_strokes("a", tx) end },
	{ name = "emit_loopback_key_stroke", label = "loopback key-stroke",
		emit = function(input, tx) return input.emit_loopback_key_stroke({}, "f16", 0, tx) end },
}

-- Emitters that build one batch, inside a callback or for the pump.
local BATCH_EMITTERS = { EMITTERS[1], EMITTERS[2] }


--- Asserts that a refused emission cancelled its transaction and left nothing.
--- @param world table Batches world.
--- @param record table Transaction record.
--- @param case string Case name.
local function assert_cancelled(world, record, case)
	world.settle()
	helpers.assert_eq(record.completions[1], "cancelled", case .. " must cancel its transaction")
	helpers.assert_eq(world.fixture.key_posts, 0, case .. " must post no key")
	helpers.assert_eq(world.input.stats().records, 0, case .. " must leave no mark")
	world.assert_idle(case .. " must leave nothing behind")
end


helpers.describe("synthetic input batches: emitting through the pump", function()
	helpers.it("delivers an emission without a transaction as one closed action", function()
		for _, emitter in ipairs(EMITTERS) do
			Batches.run(function(world)
				helpers.assert_eq(emitter.emit(world.input), true, emitter.name .. " must be accepted")
				helpers.assert_eq(world.input.stats().active_transactions, 1, emitter.name .. " opens its own transaction")
				world.settle()
				local delivered = world.fixture.pump_deliveries[1]
				local event = delivered and delivered.events[1] or world.fixture.key_attempts[1]
				local mark = world.provenance_of(event)
				helpers.assert_eq(mark.owner, "ambient.deferred", emitter.name .. " names where it came from")
				helpers.assert_eq(mark.effect, "action", emitter.name .. " is an action")
				helpers.assert_eq(#world.logged("error"), 0, emitter.name .. " is no failure")
				world.assert_idle(emitter.name .. " closes its own transaction")
			end)
		end
	end)

	helpers.it("leaves an explicit transaction open for more output", function()
		for _, emitter in ipairs(EMITTERS) do
			Batches.run(function(world)
				local record = world.open("action", nil, "unit.explicit")
				helpers.assert_eq(emitter.emit(world.input, record.tx), true, emitter.name .. " must be accepted")
				world.settle()
				helpers.assert_eq(record.dispatches[1], "dispatched", emitter.name .. " must reach the application")
				helpers.assert_eq(#record.completions, 0, emitter.name .. " must not close the caller's transaction")
				helpers.assert_eq(world.input.stats().generation, 1, emitter.name .. " must open no transaction of its own")
				local token = world.input.retain(record.tx)
				world.input.seal(record.tx)
				helpers.assert_eq(emitter.emit(world.input, record.tx), true, "a retained producer may still emit")
				world.input.release(record.tx, token)
				world.settle()
				helpers.assert_eq(#record.dispatches, 2, "the retained producer's output must arrive")
				helpers.assert_eq(record.completions[1], "complete", "the transaction ends with its last producer")
			end)
		end
	end)

	helpers.it("uses the transaction bound around it", function()
		Batches.run(function(world)
			local record = world.open("action", nil, "unit.bound")
			world.input.with_transaction(record.tx, function()
				for _, emitter in ipairs(EMITTERS) do emitter.emit(world.input) end
			end)
			world.input.seal(record.tx)
			world.settle()
			helpers.assert_eq(#record.dispatches, #EMITTERS, "every emission belongs to the bound transaction")
			helpers.assert_eq(world.input.stats().generation, 1, "no other transaction may be opened")
		end)
	end)
end)


helpers.describe("synthetic input batches: a deferred emission that fails", function()
	helpers.it("answers false and cancels when the output cannot be scheduled", function()
		for _, emitter in ipairs(BATCH_EMITTERS) do
			for _, implicit in ipairs({ true, false }) do
				Batches.run(function(world)
					local record = world.open()
					world.fixture.fail_next_do_after = true
					local accepted = emitter.emit(world.input, not implicit and record.tx or nil)
					helpers.assert_eq(accepted, false, emitter.name .. " must be refused")
					if implicit then world.input.cancel(record.tx) end
					world.settle()
					helpers.assert_eq(record.completions[1], "cancelled", emitter.name .. " must cancel its transaction")
					helpers.assert_eq(world.fixture.trigger_posts, 0, "refused output must not be posted")
					world.assert_idle(emitter.name .. " must leave nothing behind")
				end)
			end
		end
	end)

	helpers.it("raises and cancels when the batch cannot be built or queued", function()
		local faults = {
			construction = function(world) world.fixture.options.new_key_event_throw_at = 1; return "newKeyEvent exploded" end,
			dispatch = function(world)
				world.input.dispatch = function() error("queue unavailable", 0) end
				return "queue unavailable"
			end,
			opening = function(world)
				world.input.begin_batch = function() error("no batch left", 0) end
				return "no batch left"
			end,
		}
		for name, break_world in pairs(faults) do
			Batches.run(function(world)
				local record = world.open()
				local reason = break_world(world)
				Batches.assert_refused(reason, "a broken " .. name, world.input.emit_key_stroke, {}, "a", 0, record.tx)
				assert_cancelled(world, record, "a broken " .. name)
			end)
			if name ~= "construction" then
				Batches.run(function(world)
					local record = world.open()
					local reason = break_world(world)
					Batches.assert_refused(reason, "a broken " .. name, world.input.emit_key_strokes, "a", record.tx)
					assert_cancelled(world, record, "a broken " .. name)
				end)
			end
		end
	end)
end)


helpers.describe("synthetic input batches: malformed emissions", function()
	helpers.it("accepts only the delays Hammerspoon truncates to zero", function()
		for _, name in ipairs({ "emit_key_stroke", "emit_loopback_key_stroke" }) do
			for _, delay in ipairs({ -0.5, 1, 20000, "0", true }) do
				Batches.run(function(world)
					local record = world.open()
					Batches.assert_refused(API .. name .. ": delay must be in [0, 1) microseconds",
						name .. " with delay " .. tostring(delay), world.input[name], {}, "a", delay, record.tx)
					assert_cancelled(world, record, name .. " with delay " .. tostring(delay))
				end)
			end
			for _, delay in ipairs({ 0, 0.5, false }) do
				Batches.run(function(world)
					local given = delay or nil
					helpers.assert_eq(world.input[name]({}, "a", given), true, "delay " .. tostring(given) .. " must be accepted")
					world.settle()
				end)
			end
		end
	end)

	helpers.it("refuses text that is no text, and treats an empty text as done", function()
		Batches.run(function(world)
			local record = world.open()
			helpers.assert_eq(world.input.emit_key_strokes(""), true, "nothing to type is a success")
			helpers.assert_eq(world.input.stats().generation, 1, "an empty text opens no transaction")
			Batches.assert_refused(API .. "emit_key_strokes: value must be a string", "a number",
				world.input.emit_key_strokes, 12, record.tx)
			assert_cancelled(world, record, "a number")
		end)
		Batches.run(function(world)
			local record = world.open()
			helpers.assert_eq(world.input.emit_key_strokes(MALFORMED_TEXT, record.tx), false, "malformed text must be refused")
			assert_cancelled(world, record, "malformed text")
		end)
	end)

	helpers.it("refuses a loopback inside a replacement", function()
		Batches.run(function(world)
			local record = world.open("replacement")
			Batches.assert_refused(API .. "emit_loopback_key_stroke: transaction effect must be action", "a replacement",
				world.input.emit_loopback_key_stroke, {}, "f16", 0, record.tx)
			assert_cancelled(world, record, "a loopback in a replacement")
		end)
	end)

	helpers.it("still raises the emission's own error when the cancellation fails too", function()
		local misuses = {
			{ label = "key-stroke", reason = "delay must be", arguments = { {}, "a", 1 }, name = "emit_key_stroke" },
			{ label = "key-strokes", reason = "value must be a string", arguments = { 12 }, name = "emit_key_strokes" },
			{ label = "loopback key-stroke", reason = "delay must be", arguments = { {}, "f16", 1 },
				name = "emit_loopback_key_stroke" },
		}
		for _, misuse in ipairs(misuses) do
			Batches.run(function(world)
				world.input.cancel = function() error("cancel unavailable", 0) end
				Batches.assert_refused(misuse.reason, misuse.name, world.input[misuse.name], table.unpack(misuse.arguments))
				world.settle()
				world.assert_one_line("error", "Cannot cancel failed " .. misuse.label .. " transaction - cancel unavailable",
					"the second failure is reported with its emitter")
			end)
		end
	end)
end)


helpers.describe("synthetic input batches: emitting inside a callback", function()
	helpers.it("collects an emission without a transaction and closes it at the return", function()
		for _, emitter in ipairs(BATCH_EMITTERS) do
			Batches.run(function(world)
				local input = world.input
				input.enter_callback()
				helpers.assert_eq(emitter.emit(input), true, emitter.name .. " must be accepted")
				local consume, events = input.leave_callback()
				helpers.assert_eq(consume, true, "collected output replaces the event")
				helpers.assert_eq(#events, 2, "the whole key must be returned")
				helpers.assert_eq(world.provenance_of(events[1]).owner, "ambient.callback", emitter.name .. " names its origin")
				world.settle()
				helpers.assert_eq(world.fixture.trigger_posts, 0, "collected output needs no pump")
				world.assert_idle(emitter.name .. " closes its own transaction")
			end)
		end
	end)

	helpers.it("groups the emissions of one transaction, and keeps those of another apart", function()
		Batches.run(function(world)
			local input = world.input
			local one, other = world.open(), world.open()
			local token = input.retain(one.tx)
			input.seal(one.tx)
			local collector = input.enter_callback()
			local _, first = input.emit_key_stroke({}, "a", 0, one.tx)
			local _, second = input.emit_key_stroke({}, "b", 0, other.tx)
			local _, third = input.emit_key_stroke({}, "c", 0, one.tx)
			input.emit_key_strokes("d", other.tx)
			helpers.assert_true(first == third, "one transaction is one batch")
			helpers.assert_true(first ~= second, "two transactions are two batches")
			helpers.assert_eq(#collector.batches, 2, "each transaction opens its batch once")
			helpers.assert_nil(next(collector.implicit_transactions), "an explicit transaction stays the caller's")
			local _, events = input.leave_callback()
			local typed = {}
			for index = 1, #events, 2 do typed[#typed + 1] = events[index].unicode or events[index].key end
			helpers.assert_eq(table.concat(typed), "abcd", "the output keeps the order of the emissions")
			input.release(one.tx, token)
			world.settle()
			helpers.assert_eq(one.completions[1], "complete", "the retained transaction ends")
			helpers.assert_eq(#other.completions, 0, "the other one still belongs to its caller")
		end)
	end)
end)


helpers.describe("synthetic input batches: a collected emission that fails", function()
	helpers.it("takes a refused emission out of the return", function()
		Batches.run(function(world)
			local input = world.input
			local collector = input.enter_callback()
			local record = world.open()
			input.emit_key_stroke({}, "k", 0)
			helpers.assert_eq(input.emit_key_strokes(MALFORMED_TEXT, record.tx), false, "malformed text must be refused")
			local before = input.stats().active_transactions
			helpers.assert_eq(input.emit_key_strokes(MALFORMED_TEXT), false, "malformed text must be refused")
			helpers.assert_eq(input.stats().active_transactions, before, "its own transaction must be cancelled")
			Batches.assert_refused("key must be a string or number", "a malformed key", input.emit_key_stroke, {}, true, 0)
			Batches.assert_refused("value must be a string", "a number", input.emit_key_strokes, 12)
			local kept = 0
			for _ in pairs(collector.implicit_transactions) do kept = kept + 1 end
			helpers.assert_eq(kept, 1, "only the accepted emission waits for the return")
			local _, events = input.leave_callback()
			helpers.assert_eq(#events, 2, "only the accepted key may be returned")
			world.settle()
			helpers.assert_eq(record.completions[1], "cancelled", "the refused emission ends its transaction")
			world.assert_idle("refused emissions leave nothing behind")
		end)
	end)

	helpers.it("raises and cancels when the collected batch cannot be built", function()
		Batches.run(function(world)
			local input = world.input
			input.keyStrokes = function() error("text unavailable", 0) end
			input.enter_callback()
			local record = world.open()
			Batches.assert_refused("text unavailable", "a broken text", input.emit_key_strokes, "a", record.tx)
			input.leave_callback()
			assert_cancelled(world, record, "a broken text")
		end)
	end)
end)
