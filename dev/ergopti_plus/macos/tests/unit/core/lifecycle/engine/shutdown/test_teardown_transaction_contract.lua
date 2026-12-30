--- tests/unit/core/lifecycle/engine/shutdown/test_teardown_transaction_contract.lua

--- ==============================================================================
--- MODULE: Teardown Transaction Contract
--- DESCRIPTION:
--- Pins what the teardown transaction refuses before it runs anything, the line
--- each refusal leaves in the log, and the exact verdict of a partial run.
---
--- FEATURES & RATIONALE:
--- 1. A malformed list must run no step at all: a half-run teardown cannot be
---    rolled back.
--- 2. An incomplete teardown reported as complete lets a quit finalize the timers
---    and the logger under owners that still run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorded = require("tests.support.core.lifecycle.recorded_module")

local MODULE = "core.lifecycle.engine.shutdown.teardown_transaction"

local function with_transaction(callback) Recorded.run(MODULE, callback) end
local function assert_one_line(log, ...) Recorded.assert_log(MODULE, log, ...) end

--- Builds a step that counts its runs in `ran` and answers `result`.
local function step(ran, name, result)
	return { name = name, run = function()
		ran[#ran + 1] = name
		return result
	end }
end

--- Lists every malformed step list, each with one healthy step where it can hold one.
local function malformed(ran)
	local good = step(ran, "good")
	local noop = function() ran[#ran + 1] = "bad" end
	return {
		{ "a missing list", nil, "must be a table" },
		{ "a text list", "steps", "must be a table" },
		{ "a named key", { good, extra = good }, "dense array" },
		{ "a zero index", { [0] = good, [1] = good }, "dense array" },
		{ "a fractional index", { good, [1.5] = good }, "dense array" },
		{ "a hole", { good, nil, good }, "dense array" },
		{ "a step that is no table", { good, "step" }, "step 2 is malformed" },
		{ "a step without a name", { good, { run = noop } }, "step 2 is malformed" },
		{ "a step with a numeric name", { good, { name = 7, run = noop } }, "step 2 is malformed" },
		{ "a step with an empty name", { good, { name = "", run = noop } }, "step 2 is malformed" },
		{ "a step without a function", { good, { name = "idle", run = "noop" } }, "step 2 is malformed" },
		{ "a repeated name", { good, step(ran, "good") }, "'good' is duplicated" },
	}
end

helpers.describe("teardown transaction: refused step lists", function()
	for index = 1, 12 do
		local name = malformed({})[index][1]
		helpers.it("runs nothing for " .. name, function()
			with_transaction(function(transaction, log)
				local ran = {}
				local case = malformed(ran)[index]
				helpers.assert_eq(transaction.run(transaction.new_state(), case[2]), false)
				assert_one_line(log, case[3])
				log[1] = nil
				helpers.assert_eq(transaction.run_with_finalizer(transaction.new_state(), case[2],
					step(ran, "finalizer")), false)
				assert_one_line(log, case[3])
				helpers.assert_eq(#ran, 0, "no step ran")
			end)
		end)
	end

	for name, state in pairs({ none = false, text = "state", bare = {}, named = { completed = "yes" } }) do
		helpers.it("refuses the invalid state '" .. name .. "'", function()
			with_transaction(function(transaction, log)
				local ran = {}
				helpers.assert_eq(transaction.run(state or nil, { step(ran, "good") }), false)
				helpers.assert_eq(#ran, 0)
				assert_one_line(log, "state is invalid")
			end)
		end)
	end
end)

helpers.describe("teardown transaction: verdicts", function()
	helpers.it("starts idle with nothing completed", function()
		with_transaction(function(transaction)
			helpers.assert_eq(transaction.new_state(), { running = false, completed = {} })
			helpers.assert_eq(transaction.run(transaction.new_state(), {}), true, "nothing to stop is complete")
		end)
	end)

	helpers.it("reports the failed step alone, then completes by retrying it alone", function()
		with_transaction(function(transaction, log)
			local ran, state = {}, transaction.new_state()
			local refused = step(ran, "refused", false)
			local steps = { step(ran, "first", nil), refused, step(ran, "last", "done") }
			helpers.assert_eq(transaction.run(state, steps), false)
			helpers.assert_eq(ran, { "first", "refused", "last" })
			assert_one_line(log, "'refused' failed: false")
			helpers.assert_eq(state, { running = false, completed = { first = true, last = true } })
			steps[2] = step(ran, "refused", true)
			helpers.assert_eq(transaction.run(state, steps), true)
			helpers.assert_eq(ran, { "first", "refused", "last", "refused" })
			helpers.assert_eq(#log, 1)
		end)
	end)

	helpers.it("logs what a raising step said", function()
		with_transaction(function(transaction, log)
			helpers.assert_eq(transaction.run(transaction.new_state(),
				{ { name = "tap", run = function() error("tap refused to stop") end } }), false)
			assert_one_line(log, "tap refused to stop")
		end)
	end)

	helpers.it("rejects a run started from one of its own steps", function()
		with_transaction(function(transaction, log)
			local state, ran, nested = transaction.new_state(), {}, nil
			local steps = { { name = "outer", run = function()
				helpers.assert_eq(state.running, true)
				nested = transaction.run(state, { step(ran, "inner") })
			end } }
			helpers.assert_eq(transaction.run(state, steps), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#ran, 0)
			assert_one_line(log, "Re-entrant")
		end)
	end)

	helpers.it("is incomplete when a later step revokes what an earlier one completed", function()
		with_transaction(function(transaction)
			local state = transaction.new_state()
			-- An owner that restarts while a sibling stops withdraws its own completion.
			helpers.assert_eq(transaction.run(state, {
				{ name = "timer", run = function() end },
				{ name = "owner", run = function() state.completed.timer = nil end },
			}), false)
		end)
	end)

	helpers.it("stays incomplete when a sibling records the completion of a step that failed", function()
		with_transaction(function(transaction)
			local state = transaction.new_state()
			helpers.assert_eq(transaction.run(state, {
				{ name = "timer", run = function() return false end },
				{ name = "owner", run = function() state.completed.timer = true end },
			}), false)
		end)
	end)
end)

helpers.describe("teardown transaction: the dependent finalizer", function()
	helpers.it("blames the owner list before the finalizer when both are malformed", function()
		with_transaction(function(transaction, log)
			local good = step({}, "good")
			helpers.assert_eq(transaction.run_with_finalizer(transaction.new_state(), { good, nil, good }, {}), false)
			assert_one_line(log, "dense array")
		end)
	end)

	helpers.it("refuses a finalizer that is no descriptor", function()
		with_transaction(function(transaction, log)
			local ran = {}
			helpers.assert_eq(transaction.run_with_finalizer(transaction.new_state(), { step(ran, "owner") }, "drain"), false)
			helpers.assert_eq(#ran, 0)
			assert_one_line(log, "finalizer must be a descriptor table")
		end)
	end)

	for name, case in pairs({
		malformed = { function() return { name = "drain" } end, "step 2 is malformed" },
		duplicated = { function(ran) return step(ran, "owner") end, "'owner' is duplicated" },
	}) do
		helpers.it("runs no owner before a " .. name .. " finalizer", function()
			with_transaction(function(transaction, log)
				local ran = {}
				helpers.assert_eq(transaction.run_with_finalizer(transaction.new_state(),
					{ step(ran, "owner") }, case[1](ran)), false)
				helpers.assert_eq(#ran, 0)
				assert_one_line(log, case[2])
			end)
		end)
	end

	helpers.it("finalizes once, after every owner", function()
		with_transaction(function(transaction, log)
			local ran, state = {}, transaction.new_state()
			local owner, finalizer = step(ran, "owner", false), step(ran, "drain", true)
			helpers.assert_eq(transaction.run_with_finalizer(state, { owner }, finalizer), false)
			helpers.assert_eq(ran, { "owner" }, "the finalizer waits for a refused owner")
			assert_one_line(log, "'owner' failed")
			helpers.assert_eq(transaction.run_with_finalizer(state, { step(ran, "owner", true) }, finalizer), true)
			helpers.assert_eq(transaction.run_with_finalizer(state, { owner }, finalizer), true)
			helpers.assert_eq(ran, { "owner", "owner", "drain" })
		end)
	end)
end)

return true
