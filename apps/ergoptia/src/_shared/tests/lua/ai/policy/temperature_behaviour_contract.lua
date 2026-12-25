--- _shared/tests/lua/ai/policy/temperature_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diversity Temperature Behaviour Contract
--- DESCRIPTION:
--- The bounds of the variant ladder of temperature.lua, what the user's setting
--- becomes with and without the automatic raise, and which argument each refusal
--- names.
---
--- FEATURES & RATIONALE:
--- 1. The policy is a fixture whose five numbers differ, so a result says which
---    of them was read; the shipped tuning never edits these cases.
--- 2. Every expected value is a literal, compared within 1e-9.
--- ==============================================================================

local M = {}

local Temperature = require("ai.engine.policy.temperature")

-- The end of a raised error's position when it blames its caller
local OWN_FILE = "temperature_behaviour_contract.lua:"

--- Builds a complete policy section.
--- @param key string|nil A key to change.
--- @param value any Its value; nil removes the key.
--- @return table policy
local function policy_with(key, value)
	local policy = {
		step_when_base_le_0_15 = 0.3,
		step_when_base_le_0_35 = 0.2,
		step_default = 0.1,
		effective_base_floor = 0.25,
		max_temperature = 1.5,
	}
	if key then policy[key] = value end
	return policy
end

--- Registers the validation of a policy section.
--- @param helpers table Driver assertions and case registration.
local function policy_cases(helpers)
	helpers.describe("Diversity temperature: the policy section", function()
		helpers.it("is returned itself when complete", function()
			local policy = policy_with()
			helpers.assert_true(Temperature.validate(policy) == policy, "the same table is returned")
		end)
		helpers.it("is refused when it is not a table, blaming the caller", function()
			local message = helpers.assert_throws(function() Temperature.validate("0.3") end)
			helpers.assert_contains(message, OWN_FILE)
			helpers.assert_contains(message, "diversity_temperature policy must be a table")
		end)
		for _, key in ipairs({
			"step_when_base_le_0_15", "step_when_base_le_0_35", "step_default", "effective_base_floor", "max_temperature",
		}) do
			helpers.it("is refused without a numeric " .. key .. ", blaming the caller", function()
				local missing = helpers.assert_throws(function() Temperature.validate(policy_with(key, nil)) end)
				helpers.assert_contains(missing, OWN_FILE)
				helpers.assert_contains(missing, "diversity_temperature." .. key .. " is not a number")
				local text = helpers.assert_throws(function() Temperature.validate(policy_with(key, "0.3")) end)
				helpers.assert_contains(text, "diversity_temperature." .. key .. " is not a number")
			end)
		end
		helpers.it("is checked by every calculation, even one that needs no such key", function()
			local broken = policy_with("max_temperature", nil)
			for name, call in pairs({
				step = function() Temperature.step(broken, 0.1) end,
				variant = function() Temperature.variant(broken, 0.5, 1, 0.1) end,
				candidate = function() Temperature.candidate(broken, 0.5, 1, true) end,
			}) do
				helpers.assert_contains(helpers.assert_throws(call, name), "diversity_temperature.max_temperature", name)
			end
		end)
	end)
end

--- Registers the step and the ladder.
--- @param helpers table Driver assertions and case registration.
local function ladder_cases(helpers)
	-- label, base, index, explicit step (nil lets the base choose), temperature
	local variants = {
		{ "the first keeps a base below the floor", 0.1, 1, nil, 0.1 },
		{ "the second climbs from the floor", 0.1, 2, nil, 0.55 },
		{ "the third climbs two steps", 0.1, 3, nil, 0.85 },
		{ "a base above the floor is kept", 0.3, 2, nil, 0.5 },
		{ "a high base takes the small step", 0.5, 3, nil, 0.7 },
		{ "an explicit step replaces the base's", 0.5, 3, 0.4, 1.3 },
		{ "an explicit step of 0 keeps every variant level", 0.5, 4, 0, 0.5 },
		{ "the maximum caps the ladder", 0.5, 4, 0.4, 1.5 },
		{ "the maximum caps the first variant too", 1.8, 1, nil, 1.5 },
	}
	helpers.describe("Diversity temperature: the ladder", function()
		for _, case in ipairs({
			{ 0, 0.3 }, { 0.15, 0.3 }, { 0.16, 0.2 }, { 0.35, 0.2 }, { 0.36, 0.1 }, { 1.2, 0.1 },
		}) do
			helpers.it(("a base of %s climbs by %s"):format(case[1], case[2]), function()
				helpers.assert_eq(Temperature.step(policy_with(), case[1]), case[2])
			end)
		end
		for _, case in ipairs(variants) do
			helpers.it(case[1], function()
				local got = Temperature.variant(policy_with(), case[2], case[3], case[4])
				helpers.assert_true(math.abs(got - case[5]) < 1e-9, ("expected %s, got %s"):format(case[5], got))
			end)
		end
	end)
end

--- Registers the candidates of a request and the refused arguments.
--- @param helpers table Driver assertions and case registration.
local function candidate_cases(helpers)
	local policy = policy_with()
	-- label, call, what the message names
	local refusals = {
		{ "a variant's base as text", function() Temperature.variant(policy, "0.5", 1, 0.1) end,
			"the base temperature must be a number" },
		{ "a variant's index as text", function() Temperature.variant(policy, 0.5, "1") end,
			"the variant index must be a number from 1" },
		{ "a variant's index of 0", function() Temperature.variant(policy, 0.5, 0) end,
			"the variant index must be a number from 1" },
		{ "a step as text", function() Temperature.variant(policy, 0.5, 2, "0.1") end,
			"an explicit step must be a number" },
		{ "a step of false", function() Temperature.variant(policy, 0.5, 2, false) end,
			"an explicit step must be a number" },
		{ "a missing automatic raise", function() Temperature.candidate(policy, 0.5, 1) end,
			"auto_raise must be a boolean" },
		{ "a level candidate's base as text", function() Temperature.candidate(policy, "0.5", 1, false) end,
			"the base temperature must be a number" },
	}
	helpers.describe("Diversity temperature: the candidates of a request", function()
		helpers.it("climb the ladder from the user's setting with the automatic raise", function()
			for index, expected in ipairs({ 0.1, 0.55, 0.85 }) do
				local got = Temperature.candidate(policy, 0.1, index, true)
				helpers.assert_true(math.abs(got - expected) < 1e-9, ("candidate %d: got %s"):format(index, got))
			end
		end)
		helpers.it("all keep the user's setting without it, even above the maximum", function()
			helpers.assert_eq(Temperature.candidate(policy, 0.1, 3, false), 0.1)
			helpers.assert_eq(Temperature.candidate(policy, 1.8, 2, false), 1.8)
		end)
		for _, case in ipairs(refusals) do
			helpers.it("refuse " .. case[1], function()
				helpers.assert_contains(helpers.assert_throws(case[2]), case[3])
			end)
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	policy_cases(helpers)
	ladder_cases(helpers)
	candidate_cases(helpers)
end

return M
