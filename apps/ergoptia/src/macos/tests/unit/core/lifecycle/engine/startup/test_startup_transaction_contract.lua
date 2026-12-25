--- tests/unit/core/lifecycle/engine/startup/test_startup_transaction_contract.lua

--- ==============================================================================
--- MODULE: Ordered Startup Transaction Contract
--- DESCRIPTION:
--- Pins what a startup transaction refuses before its first step, and the log
--- line of each refusal, each failed step and each cleanup that did not settle.
---
--- FEATURES & RATIONALE:
--- 1. A malformed descriptor found halfway would leave a tap started with no way
---    to stop it: the whole list is judged before anything starts.
--- 2. A cleanup debt that is not logged is a live event tap nobody knows of.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorded = require("tests.support.core.lifecycle.recorded_module")

local MODULE = "core.lifecycle.engine.startup_transaction"

local function with_transaction(callback) Recorded.run(MODULE, callback) end
local function assert_log(log, ...) Recorded.assert_log(MODULE, log, ...) end

--- Builds a step recording its calls in `ran`; functions answer by being called.
local function step(ran, name, start, stop)
	local function answer(verb, value)
		return function()
			ran[#ran + 1] = verb .. " " .. name
			if type(value) == "function" then return value() end
			return value
		end
	end
	return { name = name, start = answer("start", start), stop = answer("stop", stop) }
end

helpers.describe("startup transaction: refused lists", function()
	local cases = {
		{ "no list", function() return nil end, "at least one step" },
		{ "an empty list", function() return {} end, "at least one step" },
		{ "a step that is no table", function(good) return { good, true } end, "step 2 is malformed" },
		{ "a missing name", function(good, bad) bad.name = nil; return { good, bad } end, "step 2 is malformed" },
		{ "an empty name", function(good, bad) bad.name = ""; return { good, bad } end, "step 2 is malformed" },
		{ "a missing start", function(good, bad) bad.start = nil; return { good, bad } end, "step 2 is malformed" },
		{ "a missing stop", function(good, bad) bad.stop = nil; return { good, bad } end, "step 2 is malformed" },
		{ "a repeated name", function(good, bad) bad.name = "good"; return { good, bad } end, "'good' is duplicated" },
		{ "a vague availability", function(good, bad) bad.allow_unavailable = "yes"; return { good, bad } end,
			"'bad' has an invalid availability contract" },
	}
	for _, case in ipairs(cases) do
		helpers.it("starts nothing for " .. case[1], function()
			with_transaction(function(transaction, log)
				local ran = {}
				local steps = case[2](step(ran, "good", true, true), step(ran, "bad", true, true))
				helpers.assert_eq(transaction.run(steps), false)
				helpers.assert_eq(ran, {})
				assert_log(log, case[3])
			end)
		end)
	end
end)

helpers.describe("startup transaction: commits and rollbacks", function()
	helpers.it("commits a single step, and an explicitly unavailable one", function()
		with_transaction(function(transaction, log)
			local ran = {}
			local optional = step(ran, "optional", nil, true)
			optional.allow_unavailable = true
			local strict = step(ran, "strict", true, true)
			strict.allow_unavailable = false
			helpers.assert_eq(transaction.run({ strict, optional }), true)
			helpers.assert_eq(ran, { "start strict", "start optional" })
			assert_log(log)
		end)
	end)

	for _, case in ipairs({
		{ "refuses", false, "did not commit: false" },
		{ "answers nothing", nil, "did not commit: nil" },
		{ "answers something other than true", 1, "did not commit: 1" },
		{ "raises", function() error("tap denied") end, "tap denied" },
	}) do
		helpers.it("stops the failing step, then its predecessors, when it " .. case[1], function()
			with_transaction(function(transaction, log)
				local ran = {}
				helpers.assert_eq(transaction.run({ step(ran, "one", true, true), step(ran, "two", true, true),
					step(ran, "three", case[2], true), step(ran, "four", true, true) }), false)
				helpers.assert_eq(ran, { "start one", "start two", "start three", "stop three", "stop two", "stop one" })
				assert_log(log, case[3])
				helpers.assert_contains(log[1], "'three'")
			end)
		end)
	end

	helpers.it("logs each cleanup that did not settle and still runs the others", function()
		with_transaction(function(transaction, log)
			local ran = {}
			helpers.assert_eq(transaction.run({
				step(ran, "one", true, function() error("tap stuck") end),
				step(ran, "two", true, nil),
				step(ran, "three", true, true),
				step(ran, "four", false, false),
			}), false)
			helpers.assert_eq(#ran, 8)
			assert_log(log, "'four' did not commit", "rollback for 'four' did not settle: false",
				"rollback for 'two' did not settle: nil", "rollback for 'one' did not settle: ")
			helpers.assert_contains(log[4], "tap stuck")
		end)
	end)
end)

return true
