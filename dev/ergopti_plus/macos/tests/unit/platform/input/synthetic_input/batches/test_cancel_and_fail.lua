--- tests/unit/platform/input/synthetic_input/batches/test_cancel_and_fail.lua

--- ==============================================================================
--- MODULE: Synthetic Transaction Cancellation
--- DESCRIPTION:
--- Cancels and fails transactions at each stage of their output. Output that did
--- not leave is dropped with its marks and timers, output already handed to the
--- application still settles, and committed paced output refuses to be recalled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local TERMINAL_PID = 4242


--- Builds one live terminal application.
--- @param world table Batches world.
--- @return table app
local function terminal(world)
	local app = { pid = function() return TERMINAL_PID end }
	world.fixture.live_applications = { [TERMINAL_PID] = app }
	return app
end


--- Prepares one paced replacement inside an open callback.
--- @param world table Batches world.
--- @param publication table|nil Publication guards.
--- @return table record { tx, owner, completions, dispatches }
local function prepare_paced(world, publication)
	local input = world.input
	local record = world.open("replacement", publication)
	input.enter_callback()
	input.with_transaction(record.tx, function()
		input.emit_key_stroke({}, "delete", 0)
		input.emit_key_strokes("z")
	end)
	record.owner = input.prepare_collected_paced(record.tx, 1, 20000, terminal(world))
	helpers.assert_not_nil(record.owner, "the paced owner must be prepared")
	return record
end


--- Commits a prepared paced replacement and leaves its callback.
--- @param world table Batches world.
--- @param record table Record of prepare_paced().
local function commit_paced(world, record)
	local input = world.input
	input.seal(record.tx)
	input.authorize_collected_paced(record.owner)
	input.commit_collected_paced(record.owner)
	input.leave_callback(true)
end


helpers.describe("synthetic input batches: cancelling output that did not leave", function()
	helpers.it("drops every waiting batch, releases the producers and reports one end", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local token = input.retain(record.tx)
			local building = input.begin_batch(record.tx)
			input.keyStroke(building, {}, "a")
			local queued = input.begin_batch(record.tx)
			input.keyStroke(queued, {}, "b")
			input.dispatch(queued)
			helpers.assert_eq(input.cancel(record.tx), true, "waiting output can be recalled")
			helpers.assert_eq(input.cancel(record.tx), false, "cancelling twice changes nothing")
			helpers.assert_eq(input.release(record.tx, token), false, "a cancelled producer holds nothing")
			helpers.assert_eq(input.seal(record.tx), false, "a cancelled transaction is already closed")
			helpers.assert_eq(input.stats().records, 0, "recalled marks must be forgotten")
			world.settle()
			helpers.assert_eq(table.concat(record.dispatches, ","), "cancelled,cancelled", "both batches end cancelled")
			helpers.assert_eq(table.concat(record.completions, ","), "cancelled", "the end is reported once")
			helpers.assert_eq(world.fixture.post_count, 0, "recalled output must never be posted")
			world.assert_idle("a cancelled transaction leaves nothing behind")
		end)
	end)

	helpers.it("lets the next transaction through after its trigger was posted", function()
		Batches.run(function(world)
			local first = world.queue("a")
			local second = world.queue("b")
			world.fixture.fire_next_timer()
			local late = world.fixture.last_trigger
			helpers.assert_eq(world.input.cancel(first.tx), true, "undelivered output can be recalled")
			helpers.assert_eq(world.input.stats().pending, 1, "only the second batch still waits")
			local consume, events = world.fixture.deliver_posted_trigger(late)
			helpers.assert_eq(consume, true, "the late trigger must not reach the application")
			helpers.assert_nil(events, "the late trigger must not type recalled output")
			world.fixture.deliver_trigger = true
			world.settle()
			helpers.assert_eq(first.completions[1], "cancelled", "the recalled transaction ends cancelled")
			helpers.assert_eq(second.completions[1], "complete", "the next transaction must be delivered")
			helpers.assert_eq(world.fixture.trigger_posts, 2, "the recalled batch must not be retried")
		end, { deliver_trigger = false })
	end)

	helpers.it("leaves the batch in flight alone when a waiting one is recalled", function()
		Batches.run(function(world)
			local first = world.queue("a")
			local second = world.queue("b")
			world.fixture.fire_next_timer()
			world.input.cancel(second.tx)
			local third = world.queue("c")
			helpers.assert_eq(world.fixture.trigger_posts, 1, "one batch travels at a time")
			for _ = 1, 3 do
				if world.fixture.timers[1].delay == 0 then world.fixture.fire_next_timer() end
			end
			helpers.assert_eq(world.fixture.trigger_posts, 1, "the third batch must wait for the first")
			world.fixture.deliver_posted_trigger()
			world.fixture.deliver_trigger = true
			world.settle()
			helpers.assert_eq(first.completions[1], "complete", "the travelling batch must be delivered")
			helpers.assert_eq(third.completions[1], "complete", "the third batch must follow")
			helpers.assert_eq(second.completions[1], "cancelled", "the recalled batch ends cancelled")
		end, { deliver_trigger = false })
	end)
end)


helpers.describe("synthetic input batches: cancelling around output that has an owner", function()
	helpers.it("lets output already returned to Quartz settle before the end", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local batch = input.begin_callback(record.tx)
			input.keyStroke(batch, {}, "a")
			input.finish_callback(batch, true)
			helpers.assert_eq(input.cancel(record.tx), true, "the rest of the transaction can be recalled")
			helpers.assert_eq(input.stats().active_transactions, 1, "the returned batch still owns its transaction")
			world.settle()
			helpers.assert_eq(table.concat(record.dispatches, ","), "dispatched", "returned output is dispatched, not cancelled")
			helpers.assert_eq(table.concat(record.completions, ","), "cancelled", "the transaction ends cancelled")
			helpers.assert_eq(input.cancel(record.tx), false, "an ended transaction cannot be cancelled")
		end)
	end)

	helpers.it("stops the timers of a paced, a reserved and a replayed owner", function()
		Batches.run(function(world)
			local record = prepare_paced(world)
			helpers.assert_eq(world.input.cancel(record.tx), true, "a paced plan can be recalled before its commit")
			world.input.abort_callback()
			helpers.assert_nil(record.owner.timer, "the paced timer must be stopped")
			world.settle()
			world.assert_idle("a recalled paced plan leaves nothing behind")

			local predecessor = world.open("replacement")
			local reserved = world.input.prepare_reserved_successor(predecessor.tx, function()
				return world.input.emit_key_stroke({}, "return", 0)
			end)
			world.input.commit_reserved_successor(reserved)
			helpers.assert_eq(world.input.cancel(reserved.tx), true, "a reserved successor can be recalled")
			helpers.assert_nil(reserved.timer, "its timer must be stopped")
			helpers.assert_eq(world.input.stats().pending, 0, "it no longer waits")
			world.input.seal(predecessor.tx)
			world.settle()
			world.assert_idle("a recalled successor leaves nothing behind")
		end)
	end)
end)


helpers.describe("synthetic input batches: cancelling committed paced output", function()
	helpers.it("refuses, says so and still types the whole replacement", function()
		Batches.run(function(world)
			local record = prepare_paced(world)
			commit_paced(world, record)
			helpers.assert_eq(world.input.cancel(record.tx), false, "committed output cannot be recalled")
			world.settle()
			helpers.assert_eq(record.completions[1], "complete", "the replacement must be typed to its end")
			helpers.assert_eq(world.fixture.targeted_key_posts, 4, "every key of the replacement must be posted")
			world.assert_one_line("warn", "unit.batches", "the refusal names the producer")
		end)
	end)

	helpers.it("ends guarded paced output at the next turn, without a warning", function()
		Batches.run(function(world)
			local yes = function() return true end
			local record = prepare_paced(world, { current = yes, cached = yes })
			commit_paced(world, record)
			helpers.assert_eq(world.input.cancel(record.tx), false, "the cancellation is only requested")
			helpers.assert_eq(#record.completions, 0, "the owner ends its own output")
			world.settle()
			helpers.assert_eq(record.completions[1], "cancelled", "the requested cancellation must win")
			helpers.assert_eq(world.fixture.targeted_key_posts, 0, "no key may be posted after the request")
			helpers.assert_eq(#world.logged("warn"), 0, "a request that is honoured needs no warning")
		end)
	end)

	helpers.it("lets a finished paced batch not hold a later cancellation back", function()
		Batches.run(function(world)
			local record = world.open("replacement")
			local input = world.input
			local token = input.retain(record.tx)
			input.enter_callback()
			input.with_transaction(record.tx, function()
				input.emit_key_stroke({}, "delete", 0)
			end)
			record.owner = input.prepare_collected_paced(record.tx, 1, 20000, terminal(world))
			commit_paced(world, record)
			world.settle()
			helpers.assert_eq(record.dispatches[1], "dispatched", "the paced batch must be over")
			local rest = input.begin_batch(record.tx, token)
			input.keyStroke(rest, {}, "a")
			helpers.assert_eq(input.cancel(record.tx), true, "the rest can still be recalled")
			world.settle()
			helpers.assert_eq(record.completions[1], "cancelled", "the transaction ends cancelled")
		end)
	end)
end)


helpers.describe("synthetic input batches: failing a transaction", function()
	helpers.it("keeps the first cause and reports a failed end after its output settled", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local batch = input.begin_callback(record.tx)
			input.keyStroke(batch, {}, "a")
			input.finish_callback(batch, true)
			input.seal(record.tx)
			helpers.assert_eq(input.fail(record.tx, "producer broke"), true, "an open transaction can fail")
			helpers.assert_eq(input.fail(record.tx, "again"), false, "it fails once")
			helpers.assert_eq(record.tx.failure, "producer broke", "the first cause must be kept")
			helpers.assert_eq(input.stats().active_transactions, 1, "the returned output still settles")
			world.settle()
			helpers.assert_eq(table.concat(record.completions, ","), "failed", "the end is reported once, as a failure")
			helpers.assert_eq(input.fail(record.tx, "late"), false, "an ended transaction cannot fail")
		end)
	end)

	helpers.it("ends a sealed transaction at once, and always has a cause", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			helpers.assert_eq(input.fail(record.tx), true, "a failure without a cause is accepted")
			helpers.assert_eq(record.tx.failure, "synthetic producer failed", "a missing cause is replaced")
			input.seal(record.tx)
			world.settle()
			helpers.assert_eq(record.completions[1], "failed", "the transaction ends failed")
			local cancelled = world.open()
			input.cancel(cancelled.tx)
			helpers.assert_eq(input.fail(cancelled.tx, "late"), false, "a cancelled transaction cannot fail")
			helpers.assert_nil(cancelled.tx.failure, "a cancellation has no cause")
		end)
	end)
end)
