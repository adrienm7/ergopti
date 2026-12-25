--- _shared/tests/lua/ai/request_plan/token_budget_behaviour_contract.lua

--- ==============================================================================
--- MODULE: LLM Request Plan — Token Budget Contract
--- DESCRIPTION:
--- The promises of a call's output budget: a single prediction keeps its base
--- budget, a batch adds each variant's base plus five tokens of numbering, and a
--- retry adds the policy's room. Anything but whole counts is refused.
--- ==============================================================================

local M = {}

local TokenBudget = require("ai.engine.request_plan.token_budget")





-- ========================
-- ========================
-- ======= 1/ Cases =======
-- ========================
-- ========================

--- Asserts that a call raises, names the culprit and blames this file.
--- @param helpers table Driver assertions.
--- @param call function The offending call; it must not tail-call the module.
--- @param needle string Text the message must carry.
--- @param label string Case label.
--- @return string message The raised error.
local function assert_raises(helpers, call, needle, label)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, label .. " raises")
	helpers.assert_contains(message, needle, label .. " names the culprit")
	helpers.assert_eq(message:match("^[^\n]-token_budget_behaviour_contract%.lua:%d+: ") ~= nil, true,
		label .. " blames the caller, got " .. message)
	return message
end

--- Registers the budgets of accepted counts.
--- @param helpers table Driver assertions and case registration.
local function budget_cases(helpers)
	local calls = {
		{ label = "a single prediction keeps the base budget", base = 100, per_call = 1, tokens = 100 },
		{ label = "a batch of two pays two bases and two overheads", base = 100, per_call = 2, tokens = 210 },
		{ label = "a batch of three", base = 100, per_call = 3, tokens = 315 },
		{ label = "the smallest base still gets the overhead", base = 1, per_call = 4, tokens = 24 },
		{ label = "the smallest single call", base = 1, per_call = 1, tokens = 1 },
	}
	for _, case in ipairs(calls) do
		helpers.it(case.label, function()
			helpers.assert_eq(TokenBudget.for_call(case.base, case.per_call), case.tokens)
		end)
	end

	local retries = {
		{ label = "a retry adds the extra room", tokens = 100, extra = 50, budget = 150 },
		{ label = "a retry with no extra room keeps the budget", tokens = 100, extra = 0, budget = 100 },
		{ label = "the smallest retried call", tokens = 1, extra = 0, budget = 1 },
	}
	for _, case in ipairs(retries) do
		helpers.it(case.label, function()
			helpers.assert_eq(TokenBudget.for_retry(case.tokens, case.extra), case.budget)
		end)
	end
end

--- Registers the refusal of counts that are not whole numbers above the minimum.
--- @param helpers table Driver assertions and case registration.
local function refusal_cases(helpers)
	-- Line of the module's direct caller: the frame every refusal must blame.
	local at
	local function here() at = debug.getinfo(2, "l").currentline end
	local arguments = {
		{ name = "base_tokens", minimum = 1, call = function(v) here(); local _ = TokenBudget.for_call(v, 2) end },
		{ name = "per_call", minimum = 1, call = function(v) here(); local _ = TokenBudget.for_call(100, v) end },
		{ name = "call_tokens", minimum = 1, call = function(v) here(); local _ = TokenBudget.for_retry(v, 5) end },
		{ name = "extra_tokens", minimum = 0, call = function(v) here(); local _ = TokenBudget.for_retry(100, v) end },
	}
	local values = {
		{ label = "nothing" },
		{ label = "text", value = "3" },
		{ label = "a table", value = {} },
		{ label = "a fraction", value = 2.5 },
		{ label = "NaN", value = 0 / 0 },
		{ label = "infinity", value = math.huge },
		{ label = "a negative number", value = -1 },
	}
	for _, argument in ipairs(arguments) do
		helpers.it("refuses a bad " .. argument.name, function()
			local needle = argument.name .. " must be a whole number from " .. argument.minimum
			for _, case in ipairs(values) do
				local message = assert_raises(helpers, function() argument.call(case.value) end, needle, case.label)
				helpers.assert_contains(message, ":" .. at .. ": ", case.label .. " blames the direct caller")
			end
			if argument.minimum == 1 then
				assert_raises(helpers, function() argument.call(0) end, needle, "zero")
			end
		end)
	end
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Request plan token budget: counts", function() budget_cases(helpers) end)
	helpers.describe("Request plan token budget: refusals", function() refusal_cases(helpers) end)
end

return M
