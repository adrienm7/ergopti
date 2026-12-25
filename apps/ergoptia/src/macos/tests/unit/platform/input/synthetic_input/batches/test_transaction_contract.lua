--- tests/unit/platform/input/synthetic_input/batches/test_transaction_contract.lua

--- ==============================================================================
--- MODULE: Synthetic Transaction Contract
--- DESCRIPTION:
--- Opens, retains, seals and fences transactions through the public surface. Each
--- misuse is refused with the name of the call and the broken rule, and each
--- transaction reports its end exactly once, after its last retained producer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local API = "adapters.synthetic_input."


--- Guards that authorize every publication.
--- @return table publication
local function open_publication()
	local function yes() return true end
	return { current = yes, cached = yes }
end


helpers.describe("synthetic input batches: opening a transaction", function()
	helpers.it("explains every malformed opening", function()
		Batches.run(function(world)
			local begin = world.input.begin
			for name, owner in pairs({ number = 5, empty = "", table = {} }) do
				Batches.assert_refused(API .. "begin: owner must be a non-empty string", "a " .. name .. " owner",
					begin, owner, "action")
			end
			for _, effect in ipairs({ "typing", "", 5 }) do
				Batches.assert_refused(API .. "begin: effect must be 'replacement' or 'action'",
					"effect " .. tostring(effect), begin, "unit", effect)
			end
			local yes = function() return true end
			for name, publication in pairs({ text = "yes", boolean = false, empty = {},
				["without cached guard"] = { current = yes }, ["without full guard"] = { cached = yes } }) do
				Batches.assert_refused("synthetic publication requires full and cached guards",
					"a publication " .. name, begin, "unit", "action", publication)
			end
			helpers.assert_eq(world.input.stats().active_transactions, 0, "a refused opening must open nothing")
			helpers.assert_eq(world.input.stats().generation, 0, "a refused opening must use no generation")
		end)
	end)

	helpers.it("numbers transactions, batches and keys from one", function()
		Batches.run(function(world)
			local input = world.input
			for generation, effect in ipairs({ "action", "replacement" }) do
				local record = world.open(effect, open_publication(), "unit.numbering")
				for batch_id = 1, 2 do
					local batch = input.begin_callback(record.tx)
					input.keyStroke(batch, { "shift" }, "a")
					local mark = world.provenance_of(batch.events[1])
					helpers.assert_eq(mark.generation, generation, "transactions are numbered in order")
					helpers.assert_eq(mark.batch, batch_id, "batches are numbered inside their transaction")
					helpers.assert_eq(mark.ordinal, batch_id, "keys are numbered across the batches")
					helpers.assert_eq(mark.owner, "unit.numbering", "the producer stays known")
					helpers.assert_eq(mark.effect, effect, "the effect stays known")
				end
			end
			helpers.assert_eq(input.stats().active_transactions, 2, "both transactions are open")
		end)
	end)
end)


helpers.describe("synthetic input batches: closing the admission", function()
	helpers.it("admits one fence, only while nothing is in progress", function()
		Batches.run(function(world)
			local input = world.input
			for name, owner in pairs({ number = 5, empty = "", table = {} }) do
				Batches.assert_refused(API .. "acquire_admission_fence: owner must be non-empty", "a " .. name .. " owner",
					input.acquire_admission_fence, owner)
			end
			helpers.assert_eq(input.admission_open(), true, "admission starts open")
			local record = world.open()
			helpers.assert_nil(input.acquire_admission_fence("unit.quit"), "an open transaction keeps the fence away")
			input.seal(record.tx)
			world.settle()
			local token = input.acquire_admission_fence("unit.quit")
			helpers.assert_eq(token.owner, "unit.quit", "the fence names its owner")
			helpers.assert_eq(input.admission_open(), false, "the fence closes admission")
			helpers.assert_nil(input.acquire_admission_fence("unit.reload"), "a second fence is refused")
			Batches.assert_refused(API .. "begin: lifecycle admission is fenced", "a transaction behind the fence",
				input.begin, "unit", "action")
			for _, foreign in ipairs({ 5, "token", {}, { owner = "unit.quit", active = true } }) do
				helpers.assert_eq(input.release_admission_fence(foreign), false, "a foreign token opens nothing")
			end
			helpers.assert_eq(input.release_admission_fence(nil), false, "a missing token opens nothing")
			helpers.assert_eq(input.admission_open(), false, "admission is still closed")
			helpers.assert_eq(input.release_admission_fence(token), true, "the owner may reopen admission")
			helpers.assert_eq(input.admission_open(), true, "admission is open again")
			local successor = input.acquire_admission_fence("unit.reload")
			helpers.assert_eq(input.release_admission_fence(token), false, "a used token cannot open a later fence")
			helpers.assert_eq(input.release_admission_fence(successor), true, "the later owner may")
			helpers.assert_eq(input.release_admission_fence(successor), false, "a fence opens once")
		end)
	end)
end)


helpers.describe("synthetic input batches: retaining and sealing", function()
	helpers.it("waits for the last retained producer, and counts each once", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local first, second = input.retain(record.tx), input.retain(record.tx)
			helpers.assert_eq(input.seal(record.tx), true, "the first seal closes the transaction to new producers")
			helpers.assert_eq(input.seal(record.tx), false, "sealing twice changes nothing")
			helpers.assert_eq(input.release(record.tx, first), true, "a producer may finish")
			helpers.assert_eq(input.release(record.tx, first), false, "finishing twice changes nothing")
			world.settle()
			helpers.assert_eq(#record.completions, 0, "one producer is still at work")
			helpers.assert_eq(input.release(record.tx, second), true, "the last producer may finish")
			world.settle()
			helpers.assert_eq(table.concat(record.completions, ","), "complete", "the end is reported once")
			world.assert_idle("a finished transaction leaves nothing behind")
		end)
	end)

	helpers.it("refuses to retain a transaction that takes no more output", function()
		Batches.run(function(world)
			local input = world.input
			local function refused(tx, case)
				Batches.assert_refused(API .. "retain: transaction is not retainable", case, input.retain, tx)
			end
			local sealed = world.open()
			local token = input.retain(sealed.tx)
			input.seal(sealed.tx)
			refused(sealed.tx, "a sealed transaction")
			input.release(sealed.tx, token)
			refused(sealed.tx, "a completed transaction")
			local cancelled = world.open()
			input.cancel(cancelled.tx)
			refused(cancelled.tx, "a cancelled transaction")
		end)
	end)

	helpers.it("refuses the token of another transaction", function()
		Batches.run(function(world)
			local input = world.input
			local one, other = world.open(), world.open()
			local token = input.retain(one.tx)
			for _, foreign in ipairs({ 5, {}, { tx = other.tx, active = true }, token }) do
				Batches.assert_refused(API .. "release: token does not belong to transaction", "a foreign token",
					input.release, other.tx, foreign)
			end
			Batches.assert_refused(API .. "release: token does not belong to transaction", "a missing token",
				input.release, other.tx, nil)
			helpers.assert_eq(input.release(one.tx, token), true, "the token is still valid for its own transaction")
		end)
	end)
end)


helpers.describe("synthetic input batches: observing a transaction", function()
	helpers.it("explains every malformed observer", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			Batches.assert_refused(API .. "on_dispatched: callback must be a function", "a missing observer",
				input.on_dispatched, record.tx, nil)
			Batches.assert_refused(API .. "on_complete: callback must be a function", "a missing observer",
				input.on_complete, record.tx, "done")
			Batches.assert_refused(API .. "when_idle: callback must be a function", "a missing observer",
				input.when_idle, nil)
			input.seal(record.tx)
			Batches.assert_refused(API .. "on_dispatched: transaction already completed", "an observer that came too late",
				input.on_dispatched, record.tx, function() end)
		end)
	end)

	helpers.it("tells a late observer how the transaction ended, after the current turn", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			input.fail(record.tx, "producer broke")
			input.seal(record.tx)
			world.settle()
			local heard = {}
			input.on_complete(record.tx, function(tx, status) heard[#heard + 1] = { tx = tx, status = status } end)
			helpers.assert_eq(#heard, 0, "an observer must not run on the caller's stack")
			world.settle()
			helpers.assert_eq(#heard, 1, "a late observer is told once")
			helpers.assert_true(heard[1].tx == record.tx, "it receives its transaction")
			helpers.assert_eq(heard[1].status, "failed", "it receives the final status")
			helpers.assert_eq(#record.completions, 1, "the earlier observer is not told again")
		end)
	end)

	helpers.it("tells every batch observer which batch ended, in order", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local heard = {}
			input.on_dispatched(record.tx, function(_, batch, status) heard[#heard + 1] = batch.id .. status end)
			for _ = 1, 2 do
				local batch = input.begin_callback(record.tx)
				input.keyStroke(batch, {}, "a")
				input.finish_callback(batch)
			end
			world.settle()
			helpers.assert_eq(table.concat(heard, ","), "1dispatched,2dispatched", "both batches are reported in order")
			helpers.assert_eq(#record.dispatches, 2, "every observer hears every batch")
			helpers.assert_eq(#record.completions, 0, "an unsealed transaction is not over")
		end)
	end)
end)


helpers.describe("synthetic input batches: observing an idle adapter", function()
	helpers.it("calls the idle observers once, when the last transaction ends", function()
		Batches.run(function(world)
			local input = world.input
			local record = world.open()
			local calls = {}
			for _, id in ipairs({ "first", "second" }) do
				helpers.assert_eq(input.when_idle(function() calls[#calls + 1] = id end), true, "an observer must be accepted")
			end
			for _ = 1, 6 do world.fixture.fire_next_timer() end
			helpers.assert_eq(#calls, 0, "an open transaction is not idle")
			input.seal(record.tx)
			world.settle()
			helpers.assert_eq(table.concat(calls, ","), "first,second", "each observer is called once, in order")
		end)
	end)

	helpers.it("calls an idle observer on the next turn when nothing is in progress", function()
		Batches.run(function(world)
			local calls = 0
			helpers.assert_eq(world.input.when_idle(function() calls = calls + 1 end), true, "the observer must be accepted")
			helpers.assert_eq(calls, 0, "an observer must not run on the caller's stack")
			helpers.assert_not_nil(world.fixture.fire_timer_matching(0), "an idle adapter answers on the next turn")
			helpers.assert_eq(calls, 1, "the observer must not wait for the periodic fallback")
			world.settle()
			helpers.assert_eq(calls, 1, "the periodic fallback must not call it again")
		end)
	end)

	helpers.it("refuses an idle observer it could never call", function()
		Batches.run(function(world)
			local calls = 0
			world.fixture.fail_next_timer_new = true
			helpers.assert_eq(world.input.when_idle(function() calls = calls + 1 end), false,
				"without a timer the observer must be refused")
			world.settle()
			helpers.assert_eq(calls, 0, "a refused observer is never called")
		end)
	end)
end)
