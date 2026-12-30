--- _shared/tests/lua/ai/policy/trigger_policy_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Prediction Privacy Intent Behaviour Contract
--- DESCRIPTION:
--- Pins which native snapshots admit a retained privacy check, starting from one
--- valid snapshot and listing single-field departures, and that a click never
--- borrows the intent of a source that moved.
--- ==============================================================================

local M = {}
local Policy = require("ai.engine.policy.trigger_policy")

-- Marks a departure that removes its field.
local ABSENT = {}

--- Builds a fresh valid snapshot around one owner, with one optional departure.
--- @param owner table Native owner.
--- @param case table|nil { field, value }.
--- @return table snapshot
local function snapshot_of(owner, case)
	local snapshot = {
		owner = owner, generation = 4, backend = "ollama", value = true, enabled = true,
		paused = false, blocked = false,
	}
	if case then
		local value = case[2]
		if value == ABSENT then value = nil end
		snapshot[case[1]] = value
	end
	return snapshot
end

--- Readiness.
--- @param helpers table Driver assertions and case registration.
local function ready_cases(helpers)
	helpers.it("the valid snapshot and its legal variants are ready", function()
		helpers.assert_eq(Policy.ready(snapshot_of({})), true, "the valid snapshot")
		local cases = {
			{ "generation", 0 }, { "value", false }, { "paused", true }, { "backend", "api" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Policy.ready(snapshot_of({}, case)), true, case[1] .. " = " .. tostring(case[2]))
		end
	end)
	helpers.it("every single invalid field is refused", function()
		local cases = {
			{ "no owner", "owner", ABSENT }, { "a named owner", "owner", "daemon" },
			{ "a negative generation", "generation", -1 },
			{ "a fractional generation", "generation", 1.5 },
			{ "an infinite generation", "generation", math.huge },
			{ "a generation that is not a number", "generation", 0 / 0 },
			{ "a text generation", "generation", "4" }, { "no generation", "generation", ABSENT },
			{ "an empty backend", "backend", "" }, { "a numeric backend", "backend", 1 },
			{ "no backend", "backend", ABSENT }, { "no value", "value", ABSENT },
			{ "a text value", "value", "true" }, { "a disabled master", "enabled", false },
			{ "a truthy master", "enabled", 1 }, { "no pause state", "paused", ABSENT },
			{ "a text pause state", "paused", "false" }, { "a blocked owner", "blocked", true },
			{ "unknown blocking", "blocked", ABSENT },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Policy.ready(snapshot_of({}, { case[2], case[3] })), false, case[1])
		end
		helpers.assert_eq(Policy.ready(nil), false, "no snapshot")
		helpers.assert_eq(Policy.ready("snapshot"), false, "a string snapshot")
	end)
end

--- Click resolution.
--- @param helpers table Driver assertions and case registration.
local function intent_cases(helpers)
	helpers.it("an unchanged source publishes the opposite value", function()
		for _, before in ipairs({ true, false }) do
			local owner = {}
			local decision = Policy.intent(snapshot_of(owner, { "value", before }),
				snapshot_of(owner, { "value", before }))
			helpers.assert_eq(decision, { admitted = true, value = not before })
		end
	end)
	helpers.it("a source that moved since rendering is refused", function()
		local owner = {}
		local cases = {
			{ "owner", {} }, { "generation", 5 }, { "backend", "mlx" }, { "value", false },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Policy.intent(snapshot_of(owner), snapshot_of(owner, case)),
				{ admitted = false }, "moved " .. case[1])
		end
	end)
	helpers.it("both the rendered and the current snapshot must be live", function()
		local owner = {}
		local live, dead = snapshot_of(owner), snapshot_of(owner, { "blocked", true })
		helpers.assert_eq(Policy.intent(dead, live), { admitted = false }, "rendered while blocked")
		helpers.assert_eq(Policy.intent(live, dead), { admitted = false }, "now blocked")
		helpers.assert_eq(Policy.intent(nil, live), { admitted = false }, "nothing rendered")
		helpers.assert_eq(Policy.intent(live, nil), { admitted = false }, "no current snapshot")
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Prediction privacy intent behaviour", function()
		ready_cases(helpers)
		intent_cases(helpers)
	end)
end

return M
