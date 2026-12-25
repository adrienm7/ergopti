--- _shared/tests/lua/ai/request_plan/agent_behaviour_contract.lua

--- ==============================================================================
--- MODULE: LLM Request Plan — Agent Admission Contract
--- DESCRIPTION:
--- The promises of the agent's three decisions: which refusal a manual action
--- meets first, what keeps the automatic mode from triaging, and whether a typed
--- sentence is worth triaging. The order of a ladder is what the user sees, so
--- each step is checked against every later one failing at the same time.
--- ==============================================================================

local M = {}

local Agent = require("ai.engine.request_plan.agent")





-- ===========================
-- ===========================
-- ======= 1/ Fixtures =======
-- ===========================
-- ===========================

--- Asserts that a call raises, names the culprit and blames this file.
--- @param helpers table Driver assertions.
--- @param call function The offending call; it must not tail-call the module.
--- @param needle string Text the message must carry.
--- @param label string Case label.
local function assert_raises(helpers, call, needle, label)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, label .. " raises")
	helpers.assert_contains(message, needle, label .. " names the culprit")
	helpers.assert_eq(message:match("^[^\n]-agent_behaviour_contract%.lua:%d+: ") ~= nil, true,
		label .. " blames the caller, got " .. message)
end

--- Facts under which a manual action is admitted, with overrides applied.
--- @param overrides table Facts to replace.
--- @return table facts
local function manual(overrides)
	local facts = { paused = false, ai_enabled = true, mode = "action" }
	for name, value in pairs(overrides or {}) do facts[name] = value end
	return facts
end

--- Facts under which the automatic triage may run, with overrides applied.
--- @param overrides table Facts to replace.
--- @return table facts
local function automatic(overrides)
	local facts = { mode = "auto", paused = false, ai_enabled = true, live = false, ai_busy = false,
		vision = false, hotstring_preview = false, focus_blocked = false }
	for name, value in pairs(overrides or {}) do facts[name] = value end
	return facts
end





-- ===================================
-- ===================================
-- ======= 2/ Manual admission =======
-- ===================================
-- ===================================

--- Registers the ladder of a manual agent action.
--- @param helpers table Driver assertions and case registration.
local function admission_cases(helpers)
	local ladder = {
		{ label = "a paused script wins over every other refusal", step = "paused", notice = "paused",
			facts = { paused = true, ai_enabled = false, mode = "off", system2_usable = false, focus_blocked = true } },
		{ label = "a disabled AI comes second", step = "ai_off", notice = "disabled",
			facts = { ai_enabled = false, mode = "off", system2_usable = false, focus_blocked = true } },
		{ label = "the agent switched off comes third", step = "mode_off", notice = "agent_off",
			facts = { mode = "off", system2_usable = false, focus_blocked = true } },
		{ label = "a missing System 2 comes fourth", step = "no_system2", notice = "no_system2",
			facts = { system2_usable = false, focus_blocked = true } },
		{ label = "a blocked focus refuses last and silently", step = "focus_blocked",
			facts = { system2_usable = true, focus_blocked = true } },
	}
	for _, case in ipairs(ladder) do
		helpers.it(case.label, function()
			helpers.assert_eq(Agent.admit(manual(case.facts)),
				{ allowed = false, step = case.step, notice = case.notice })
		end)
	end

	local admitted = {
		{ label = "action mode with the later facts not asked yet", facts = {} },
		{ label = "automatic mode also takes manual actions", facts = { mode = "auto" } },
		{ label = "a usable System 2 and a free focus", facts = { system2_usable = true, focus_blocked = false } },
	}
	for _, case in ipairs(admitted) do
		helpers.it("admits: " .. case.label, function()
			helpers.assert_eq(Agent.admit(manual(case.facts)), { allowed = true })
		end)
	end

	helpers.it("rejects facts it cannot decide on, naming the wrong one", function()
		local invalid = {
			{ label = "no facts", needle = "facts table" },
			{ label = "facts as text", facts = "paused", needle = "facts table" },
			{ label = "paused missing", facts = { ai_enabled = true, mode = "action" }, needle = "admit: paused must be a boolean" },
			{ label = "paused as a number", facts = manual({ paused = 0 }), needle = "admit: paused must be a boolean" },
			{ label = "ai_enabled missing", facts = { paused = false, mode = "action" }, needle = "admit: ai_enabled must be a boolean" },
			{ label = "ai_enabled as text", facts = manual({ ai_enabled = "yes" }), needle = "admit: ai_enabled must be a boolean" },
			{ label = "mode missing", facts = { paused = false, ai_enabled = true }, needle = "mode" },
			{ label = "unknown mode", facts = manual({ mode = "on" }), needle = "mode" },
		}
		for _, case in ipairs(invalid) do
			assert_raises(helpers, function() local _ = Agent.admit(case.facts) end, case.needle, case.label)
		end
	end)
end





-- =====================================
-- =====================================
-- ======= 3/ Automatic blockers =======
-- =====================================
-- =====================================

--- Registers the ladder of the automatic mode.
--- @param helpers table Driver assertions and case registration.
local function blocker_cases(helpers)
	helpers.it("lets the triage run when nothing stands in its way", function()
		helpers.assert_eq(Agent.auto_blocker(automatic()), nil)
	end)

	helpers.it("only the automatic mode looks at the typing", function()
		for _, mode in ipairs({ "off", "action" }) do
			helpers.assert_eq(Agent.auto_blocker(automatic({ mode = mode, paused = true })), "mode", mode)
		end
	end)

	helpers.it("reports the first blocker in the documented order", function()
		-- Each row clears the blocker above it while all the ones below still hold.
		local facts = automatic({ paused = true, ai_enabled = false, live = true, ai_busy = true,
			vision = true, hotstring_preview = true, focus_blocked = true })
		local ladder = {
			{ expected = "paused", fact = "paused", cleared = false },
			{ expected = "ai_off", fact = "ai_enabled", cleared = true },
			{ expected = "live", fact = "live", cleared = false },
			{ expected = "ai_busy", fact = "ai_busy", cleared = false },
			{ expected = "vision", fact = "vision", cleared = false },
			{ expected = "hotstring_preview", fact = "hotstring_preview", cleared = false },
			{ expected = "focus_blocked", fact = "focus_blocked", cleared = false },
		}
		for _, row in ipairs(ladder) do
			helpers.assert_eq(Agent.auto_blocker(facts), row.expected, row.expected)
			facts[row.fact] = row.cleared
		end
		helpers.assert_eq(Agent.auto_blocker(facts), nil, "every blocker cleared")
	end)

	helpers.it("rejects a missing or non-boolean fact, naming it", function()
		for _, name in ipairs({ "paused", "ai_enabled", "live", "ai_busy", "vision", "hotstring_preview",
			"focus_blocked" }) do
			local missing, numeric = automatic(), automatic({ [name] = 1 })
			missing[name] = nil
			local needle = "auto_blocker: " .. name .. " must be a boolean"
			assert_raises(helpers, function() local _ = Agent.auto_blocker(missing) end, needle, name .. " missing")
			assert_raises(helpers, function() local _ = Agent.auto_blocker(numeric) end, needle, name .. " number")
		end
		assert_raises(helpers, function() local _ = Agent.auto_blocker(nil) end, "facts table", "no facts")
		assert_raises(helpers, function() local _ = Agent.auto_blocker(true) end, "facts table", "a boolean")
	end)
end





-- ========================================
-- ========================================
-- ======= 4/ Triage and vocabulary =======
-- ========================================
-- ========================================

--- Registers the triage filter and the names drivers map to their wording.
--- @param helpers table Driver assertions and case registration.
local function triage_cases(helpers)
	local cases = {
		{ label = "one character under the minimum is too short", chars = 7, done = false, skip = "too_short" },
		{ label = "exactly the minimum is triaged", chars = 8, done = false },
		{ label = "above the minimum is triaged", chars = 9, done = false },
		{ label = "a sentence already triaged is skipped", chars = 9, done = true, skip = "already_triaged" },
		{ label = "shortness is reported before repetition", chars = 2, done = true, skip = "too_short" },
	}
	for _, case in ipairs(cases) do
		helpers.it(case.label, function()
			local skip = Agent.triage_skip({ chars = case.chars, min_chars = 8, already_triaged = case.done })
			helpers.assert_eq(skip, case.skip)
		end)
	end

	helpers.it("rejects incomplete triage facts, naming them", function()
		local invalid = {
			{ label = "no facts" },
			{ label = "facts as a number", facts = 4 },
			{ label = "chars missing", facts = { min_chars = 8, already_triaged = false } },
			{ label = "min_chars as text", facts = { chars = 9, min_chars = "8", already_triaged = false } },
			{ label = "already_triaged missing", facts = { chars = 9, min_chars = 8 } },
		}
		for _, case in ipairs(invalid) do
			assert_raises(helpers, function() local _ = Agent.triage_skip(case.facts) end,
				"chars, min_chars and already_triaged", case.label)
		end
	end)

	helpers.it("publishes the modes, steps, blockers and reasons drivers key their wording on", function()
		helpers.assert_eq({ Agent.MODE_OFF, Agent.MODE_ACTION, Agent.MODE_AUTO }, { "off", "action", "auto" })
		helpers.assert_eq(Agent.ADMIT_STEPS, { "paused", "ai_off", "mode_off", "no_system2", "focus_blocked" })
		helpers.assert_eq(Agent.ADMIT_NOTICE,
			{ paused = "paused", ai_off = "disabled", mode_off = "agent_off", no_system2 = "no_system2" })
		helpers.assert_eq(Agent.AUTO_BLOCKERS,
			{ "mode", "paused", "ai_off", "live", "ai_busy", "vision", "hotstring_preview", "focus_blocked" })
		helpers.assert_eq(Agent.SKIP_TOO_SHORT, "too_short")
		helpers.assert_eq(Agent.SKIP_ALREADY_TRIAGED, "already_triaged")
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Request plan agent: manual admission", function() admission_cases(helpers) end)
	helpers.describe("Request plan agent: automatic blockers", function() blocker_cases(helpers) end)
	helpers.describe("Request plan agent: triage", function() triage_cases(helpers) end)
end

return M
