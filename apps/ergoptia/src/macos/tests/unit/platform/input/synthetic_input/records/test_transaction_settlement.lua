--- tests/unit/platform/input/synthetic_input/records/test_transaction_settlement.lua

--- ==============================================================================
--- MODULE: Synthetic Input Transaction Settlement Tests
--- DESCRIPTION:
--- A transaction ends once, after its seal, its retained producers and all its
--- batches; its observers learn each batch's fate and one final status, always
--- after the callback that caused it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- Opens a transaction whose observers write into a list.
--- @param synthetic table Adapter.
--- @return table tx, table seen
local function observed(synthetic)
	local tx = synthetic.begin("unit.observed", "replacement")
	local seen = {}
	for _, name in ipairs({ "one", "two" }) do
		synthetic.on_dispatched(tx, function(owner, batch, status)
			seen[#seen + 1] = name .. " batch " .. batch.id .. " " .. status
			assert_eq(owner == tx, true, "the observer receives its transaction")
		end)
		synthetic.on_complete(tx, function(owner, status)
			seen[#seen + 1] = name .. " " .. status
			assert_eq(owner == tx, true, "the observer receives its transaction")
		end)
	end
	return tx, seen
end

--- Opens a callback batch holding one key.
local function key_batch(synthetic, tx)
	local batch = synthetic.begin_callback(tx)
	synthetic.keyStroke(batch, {}, "a")
	return batch
end

helpers.describe("synthetic input: a transaction completes once, last", function()
	helpers.it("waits for the seal, every retain and every batch", function()
		World.run(nil, function(synthetic, fixture)
			local tx, seen = observed(synthetic)
			local token = synthetic.retain(tx)
			local first, second = key_batch(synthetic, tx), key_batch(synthetic, tx)
			assert_eq({ first.id, second.id }, { 1, 2 }, "batches are numbered in order")
			synthetic.finish_callback(first, true)
			World.settle(fixture)
			assert_eq(seen, { "one batch 1 dispatched", "two batch 1 dispatched" }, "first batch")
			synthetic.seal(tx)
			synthetic.finish_callback(second, true)
			World.settle(fixture)
			assert_eq(#seen, 4, "a retained producer keeps the transaction open")
			assert_eq(synthetic.stats().active_transactions, 1, "still active")
			synthetic.release(tx, token)
			assert_eq(#seen, 4, "completion never runs inside the call that caused it")
			assert_eq(synthetic.stats().active_transactions, 0, "settled")
			World.settle(fixture)
			assert_eq({ seen[5], seen[6], #seen }, { "one complete", "two complete", 6 }, "one final status each")
		end)
	end)

	helpers.it("does not complete on its last batch before it is sealed", function()
		World.run(nil, function(synthetic, fixture)
			local tx, seen = observed(synthetic)
			synthetic.finish_callback(key_batch(synthetic, tx), true)
			World.settle(fixture)
			assert_eq(#seen, 2, "only the batch is reported")
			assert_eq(synthetic.stats().active_transactions, 1, "it may still receive work")
			synthetic.seal(tx)
			World.settle(fixture)
			assert_eq(#seen, 4, "the seal completes it")
		end)
	end)

	helpers.it("reports a cancelled batch and a cancelled transaction", function()
		World.run(nil, function(synthetic, fixture)
			local tx, seen = observed(synthetic)
			local batch = key_batch(synthetic, tx)
			local tag = World.tag_of(batch.events[1])
			synthetic.cancel(tx)
			World.settle(fixture)
			assert_eq(seen, { "one batch 1 cancelled", "two batch 1 cancelled",
				"one cancelled", "two cancelled" }, "both levels")
			assert_eq(#batch.events + #batch.tags, 0, "nothing is left to send")
			assert_eq(synthetic.stats().records, 0, "its records are discarded")
			assert_eq(synthetic.lookup_tag(tag).stale, true, "its tag is no live output")
			assert_eq(tx.failed, false, "a cancellation is no failure")
		end)
	end)

	helpers.it("reports a producer's failure as the final status", function()
		World.run(nil, function(synthetic, fixture)
			local tx, seen = observed(synthetic)
			synthetic.fail(tx, "producer gave up")
			synthetic.seal(tx)
			World.settle(fixture)
			assert_eq(seen, { "one failed", "two failed" }, "failed, not complete")
		end)
	end)
end)

helpers.describe("synthetic input: a handoff nobody can confirm fails", function()
	helpers.it("ends the transaction as failed when no timer confirms the handoff", function()
		for label, refuse in pairs({
			["answers nil"] = function(fixture) fixture.fail_next_do_after = true end,
			raises = function(fixture)
				fixture.options.throw_on_do_after_call = fixture.do_after_calls + 1
			end,
		}) do
			World.run(nil, function(synthetic, fixture)
				local tx, seen = observed(synthetic)
				local batch = key_batch(synthetic, tx)
				synthetic.seal(tx)
				refuse(fixture)
				local consume, events = synthetic.finish_callback(batch, true)
				assert_eq({ consume, #events }, { true, 2 }, label .. ": the output still goes out")
				assert_eq(#fixture.logs, 0, label .. ": no log file is written inside the callback")
				assert_eq(tx.failure, "dispatch confirmation timer could not be scheduled", label)
				World.settle(fixture)
				assert_eq(seen, { "one batch 1 failed", "two batch 1 failed", "one failed", "two failed" },
					label .. ": observers must not chain on it")
				assert_eq(World.logged(fixture, "error"), 1, label .. ": the refusal is logged")
				assert_eq(synthetic.stats().active_transactions, 0, label .. ": nothing hangs")
			end)
		end
	end)

	helpers.it("keeps the native reason in the log", function()
		World.run(nil, function(synthetic, fixture)
			local tx = synthetic.begin("unit.reason", "replacement")
			local batch = key_batch(synthetic, tx)
			fixture.options.throw_on_do_after_call = fixture.do_after_calls + 1
			synthetic.finish_callback(batch, true)
			World.settle(fixture)
			helpers.assert_true(fixture.logs[1]:find("doAfter exploded", 1, true) ~= nil,
				"got: " .. fixture.logs[1]:sub(1, 160))
		end)
	end)
end)

helpers.describe("synthetic input: late or repeated confirmations", function()
	helpers.it("settles a batch once, however often its confirmation is delivered", function()
		World.run(nil, function(synthetic, fixture)
			local tx, seen = observed(synthetic)
			synthetic.finish_callback(key_batch(synthetic, tx), true)
			synthetic.seal(tx)
			local confirm = fixture.timers[#fixture.timers].callback
			World.settle(fixture)
			assert_eq(#seen, 4, "settled")
			confirm()
			World.settle(fixture)
			assert_eq(#seen, 4, "a second delivery reports nothing")
			assert_eq(tx.pending_batches, 0, "and counts nothing twice")
		end)
	end)

	helpers.it("ignores a confirmation that arrives after the batch was failed", function()
		local confirm
		World.run({
			prepare = function(fixture)
				local schedule = fixture.timer.doAfter
				function fixture.timer.doAfter(delay, callback)
					if fixture.arm_then_raise then
						fixture.arm_then_raise = false
						confirm = callback
						error("the binding raised after arming")
					end
					return schedule(delay, callback)
				end
			end,
		}, function(synthetic, fixture)
			local tx, seen = observed(synthetic)
			local batch = key_batch(synthetic, tx)
			synthetic.seal(tx)
			fixture.arm_then_raise = true
			synthetic.finish_callback(batch, true)
			World.settle(fixture)
			confirm()
			World.settle(fixture)
			assert_eq(seen, { "one batch 1 failed", "two batch 1 failed", "one failed", "two failed" },
				"the first verdict stands")
			assert_eq(tx.pending_batches, 0, "and nothing is counted twice")
		end)
	end)
end)

helpers.describe("synthetic input: opaque handles are checked", function()
	helpers.it("refuses anything that is not its own transaction or batch", function()
		World.run(nil, function(synthetic)
			local tx = synthetic.begin("unit.handles", "action")
			local batch = synthetic.begin_callback(tx)
			for _, case in ipairs({
				{ "invalid transaction", synthetic.seal, { nil, "tx", {}, batch } },
				{ "invalid batch", synthetic.discard_batch, { nil, "batch", {}, tx } },
			}) do
				for index = 1, 4 do
					local ok, err = pcall(case[2], case[3][index])
					assert_eq(ok, false, case[1] .. " " .. index)
					helpers.assert_true(tostring(err):find(case[1], 1, true) ~= nil,
						case[1] .. " " .. index .. " is named, got: " .. tostring(err))
				end
			end
			assert_eq(synthetic.discard_batch(batch), true, "its own batch is accepted")
		end)
	end)

	helpers.it("opens a batch after the seal only for an active retain of that transaction", function()
		World.run(nil, function(synthetic)
			local tx, other = synthetic.begin("unit.a", "action"), synthetic.begin("unit.b", "action")
			local token, spent = synthetic.retain(tx), synthetic.retain(tx)
			local foreign = synthetic.retain(other)
			synthetic.release(tx, spent)
			synthetic.seal(tx)
			for label, candidate in pairs({ none = false, text = "token", table = {}, transaction = tx,
				spent = spent, foreign = foreign }) do
				local ok, err = pcall(synthetic.begin_batch, tx, candidate or nil)
				assert_eq(ok, false, label .. " token")
				helpers.assert_true(tostring(err):find("needs its active retain token", 1, true) ~= nil,
					label .. " token refusal says why, got: " .. tostring(err))
			end
			assert_eq(synthetic.begin_batch(tx, token).status, "building", "the active retain may")
			synthetic.cancel(tx)
			local ok, err = pcall(synthetic.begin_batch, tx, token)
			assert_eq(ok, false, "never after a cancellation")
			helpers.assert_true(tostring(err):find("no longer active", 1, true) ~= nil, "and says why")
			local done = synthetic.begin("unit.done", "action")
			synthetic.seal(done)
			ok, err = pcall(synthetic.begin_batch, done)
			assert_eq(ok, false, "never after the completion")
			helpers.assert_true(tostring(err):find("no longer active", 1, true) ~= nil, "and says why")
		end)
	end)
end)
