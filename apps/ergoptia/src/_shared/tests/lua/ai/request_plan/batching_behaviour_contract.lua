--- _shared/tests/lua/ai/request_plan/batching_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Request Plan Batching Behaviour Contract
--- DESCRIPTION:
--- States how many backend calls one prediction request takes, when those calls
--- may overlap, which backends allow it, and which misuse is refused and blamed
--- on the caller.
--- ==============================================================================

local M = {}
local Batching = require("ai.engine.request_plan.batching")

local OWN_LINE = "^[^:]*batching_behaviour_contract%.lua:%d+: "

--- Registers the plan of each kind of request.
--- @param helpers table Driver assertions and case registration.
local function run_plan(helpers)
	-- label, batch_profile, requested, sequential_mode, overlaps, then mode, calls, per_call, concurrent
	local cases = {
		{ "a batch prompt asks once for all", true, 3, false, true, "batch", 1, 3, false },
		{ "a batch of two is a batch", true, 2, false, true, "batch", 1, 2, false },
		{ "a batch prompt for one prediction is a plain call", true, 1, false, true, "sequential", 1, 1, false },
		{ "a plain prompt asks once per prediction", false, 3, false, true, "sequential", 3, 1, true },
		{ "two plain calls may overlap", false, 2, false, true, "sequential", 2, 1, true },
		{ "a single call overlaps nothing", false, 1, false, true, "sequential", 1, 1, false },
		{ "the sequential switch forbids overlap", false, 3, true, true, "sequential", 3, 1, false },
		{ "a one-at-a-time backend forbids overlap", false, 3, false, false, "sequential", 3, 1, false },
	}
	for _, case in ipairs(cases) do
		helpers.it("batching: " .. case[1], function()
			helpers.assert_eq(Batching.plan(case[2], case[3], case[4], case[5]),
				{ mode = case[6], calls = case[7], per_call = case[8], concurrent = case[9] })
		end)
	end
end

--- Registers which backends serve several calls at once.
--- @param helpers table Driver assertions and case registration.
local function run_overlaps(helpers)
	local policy = { concurrent_backends = { "ollama", "vllm" } }
	for backend, expected in pairs({ ollama = true, vllm = true, mlx = false, Ollama = false }) do
		helpers.it("backend " .. backend .. " overlaps: " .. tostring(expected), function()
			helpers.assert_eq(Batching.backend_overlaps(policy, backend), expected)
		end)
	end
end

--- Registers the refused calls: each names its argument and blames its caller.
--- @param helpers table Driver assertions and case registration.
local function run_refusals(helpers)
	local function plan(...)
		local batch_profile, requested, sequential_mode, overlaps = ...
		return function() Batching.plan(batch_profile, requested, sequential_mode, overlaps) end
	end
	local function overlaps(candidates, backend)
		return function() Batching.backend_overlaps(candidates, backend) end
	end
	local policy = { concurrent_backends = { "ollama" } }
	local cases = {
		{ "an unset batch flag", "batch_profile must", plan(nil, 2, false, false) },
		{ "a count written as text", "requested must", plan(false, "2", false, false) },
		{ "no prediction", "requested must", plan(false, 0, false, false) },
		{ "a fractional count", "requested must", plan(false, 1.5, false, false) },
		{ "an undefined count", "requested must", plan(false, 0 / 0, false, false) },
		{ "an endless count", "requested must", plan(true, math.huge, false, false) },
		{ "an unset sequential switch", "sequential_mode must", plan(false, 2, nil, false) },
		{ "an unset overlap", "overlaps must", plan(false, 2, false, nil) },
		{ "a missing candidates policy", "concurrent_backends", overlaps(nil, "ollama") },
		{ "a policy without its list", "concurrent_backends", overlaps({}, "ollama") },
		{ "a missing backend", "backend must", overlaps(policy, nil) },
		{ "a blank backend", "backend must", overlaps(policy, "") },
	}
	for _, case in ipairs(cases) do
		helpers.it("batching refuses " .. case[1], function()
			local ok, err = pcall(case[3])
			helpers.assert_eq(ok, false, "the call must raise")
			helpers.assert_contains(tostring(err), case[2])
			helpers.assert_not_nil(tostring(err):match(OWN_LINE), "blames its caller: " .. tostring(err))
		end)
	end
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Request plan batching behaviour", function()
		run_plan(helpers)
		run_overlaps(helpers)
		run_refusals(helpers)
	end)
end

return M
