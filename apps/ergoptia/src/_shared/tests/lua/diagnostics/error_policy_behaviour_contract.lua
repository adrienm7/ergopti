--- _shared/tests/lua/diagnostics/error_policy_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Error Window Policy Behaviour
--- DESCRIPTION:
--- Adds to the shared policy vectors the exact refusal of each field at its
--- limit, the signature returned with every verdict and what each verdict
--- records in the session.
--- ==============================================================================

local THIS_FILE = "error_policy_behaviour_contract.lua"
local SEPARATOR_REFUSAL = "error_policy: signature_separator must be a non-empty string"
local DIALOGS_REFUSAL = "error_policy: max_dialogs must be a whole number of at least 1"
local WINDOW_REFUSAL = "error_policy: window_sec must be a positive number"
local DELAY_REFUSAL = "error_policy: present_delay_ms must be a whole number of at least 0"

--- Builds a valid policy at the lowest value each field accepts.
--- @param changes table|nil Fields to replace.
--- @return table
local function policy_with(changes)
	local policy = { signature_separator = "|", max_dialogs = 1, window_sec = 0.5, present_delay_ms = 0 }
	for key, value in pairs(changes or {}) do policy[key] = value end
	return policy
end

--- Builds an event that would open the window.
--- @param template string
--- @param at number
--- @param changes table|nil Fields to replace.
--- @return table
local function event_with(template, at, changes)
	local event = { module = "Engine", template = template, at = at, enabled = true, open = false }
	for key, value in pairs(changes or {}) do event[key] = value end
	return event
end

--- Each policy field at and just outside its range.
local function validation_cases(helpers, Policy, raises)
	helpers.describe("error policy behaviour: validation", function()
		helpers.it("returns the policy it was given when each field is at its lowest accepted value", function()
			local policy = policy_with()
			helpers.assert_true(rawequal(Policy.validate(policy), policy))
		end)

		helpers.it("refuses each field just outside its range and blames the caller", function()
			for _, case in ipairs({
				{ { signature_separator = "" }, SEPARATOR_REFUSAL },
				{ { signature_separator = 1 }, SEPARATOR_REFUSAL },
				{ { max_dialogs = 0 }, DIALOGS_REFUSAL },
				{ { max_dialogs = 1.5 }, DIALOGS_REFUSAL },
				{ { max_dialogs = "1" }, DIALOGS_REFUSAL },
				{ { window_sec = 0 }, WINDOW_REFUSAL },
				{ { window_sec = -1 }, WINDOW_REFUSAL },
				{ { window_sec = "1" }, WINDOW_REFUSAL },
				{ { present_delay_ms = -1 }, DELAY_REFUSAL },
				{ { present_delay_ms = 0.5 }, DELAY_REFUSAL },
				{ { present_delay_ms = "0" }, DELAY_REFUSAL },
			}) do
				raises(THIS_FILE, function() Policy.validate(policy_with(case[1])) end, case[2])
			end
		end)

		helpers.it("refuses a policy that is not a table", function()
			raises(THIS_FILE, function() Policy.validate("policy") end, "error_policy: the policy must be a table")
		end)
	end)
end

--- Each verdict and what it records.
local function verdict_cases(helpers, Policy)
	helpers.describe("error policy behaviour: verdicts", function()
		helpers.it("lists its verdicts in the order its checks run", function()
			helpers.assert_eq(Policy.VERDICTS, { "disabled", "duplicate", "folded", "rate_limited", "show" })
		end)

		helpers.it("starts every session with its own empty record", function()
			local first, second = Policy.new_state(), Policy.new_state()
			helpers.assert_eq(first, { seen = {}, shown = {} })
			Policy.decide(first, policy_with(), event_with("a", 0))
			helpers.assert_eq(second, { seen = {}, shown = {} })
		end)

		helpers.it("returns the signature with each verdict and records only what was shown or folded", function()
			local policy, state = policy_with({ window_sec = 10 }), Policy.new_state()
			helpers.assert_eq({ Policy.decide(state, policy, event_with("off", 0, { enabled = false })) },
				{ "disabled", "Engine|off" })
			helpers.assert_eq(state, { seen = {}, shown = {} })

			helpers.assert_eq({ Policy.decide(state, policy, event_with("first", 1)) }, { "show", "Engine|first" })
			helpers.assert_eq(state, { seen = { ["Engine|first"] = true }, shown = { 1 } })

			helpers.assert_eq({ Policy.decide(state, policy, event_with("first", 2)) }, { "duplicate", "Engine|first" })
			helpers.assert_eq({ Policy.decide(state, policy, event_with("joined", 3, { open = true })) },
				{ "folded", "Engine|joined" })
			helpers.assert_eq(state, { seen = { ["Engine|first"] = true, ["Engine|joined"] = true }, shown = { 1 } })

			helpers.assert_eq({ Policy.decide(state, policy, event_with("late", 4)) }, { "rate_limited", "Engine|late" })
			helpers.assert_eq(state, { seen = { ["Engine|first"] = true, ["Engine|joined"] = true }, shown = { 1 } })
		end)

		helpers.it("only an explicit true enables the window or counts it as open", function()
			local policy, state = policy_with(), Policy.new_state()
			helpers.assert_eq((Policy.decide(state, policy, event_with("a", 0, { enabled = "yes" }))), "disabled")
			helpers.assert_eq((Policy.decide(state, policy, event_with("a", 0, { open = "yes" }))), "show")
			helpers.assert_eq(state.shown, { 0 })
		end)

		helpers.it("frees one place exactly when the oldest window reaches the period", function()
			local policy, state = policy_with({ max_dialogs = 2, window_sec = 10 }), Policy.new_state()
			helpers.assert_eq((Policy.decide(state, policy, event_with("a", 100))), "show")
			helpers.assert_eq((Policy.decide(state, policy, event_with("b", 105))), "show")
			helpers.assert_eq((Policy.decide(state, policy, event_with("c", 109.5))), "rate_limited")
			helpers.assert_eq((Policy.decide(state, policy, event_with("c", 110))), "show")
			helpers.assert_eq(state.shown, { 105, 110 })
			helpers.assert_eq((Policy.decide(state, policy, event_with("d", 120))), "show")
			helpers.assert_eq(state.shown, { 120 }, "every window older than the period is forgotten at once")
		end)
	end)
end

return function(helpers)
	local raises = require("tests.lua.diagnostics.raised_message")
	local Policy = require("diagnostics.engine.reports.error_policy")

	validation_cases(helpers, Policy, raises)
	verdict_cases(helpers, Policy)
end
