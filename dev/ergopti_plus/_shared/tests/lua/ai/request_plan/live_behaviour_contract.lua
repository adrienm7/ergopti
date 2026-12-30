--- _shared/tests/lua/ai/request_plan/live_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Request Plan Live Behaviour Contract
--- DESCRIPTION:
--- States what live mode promises: live.json is accepted only with whole,
--- non-negative numbers, a keystroke asks for the receipt's prompt and count, a
--- deleted prompt stops live mode, and a misuse is blamed on the caller.
--- ==============================================================================

local M = {}
local Live = require("ai.engine.request_plan.live")

local NAN = 0 / 0
local OWN_LINE = "^[^:]*live_behaviour_contract%.lua:%d+: "

--- Registers what a decoded live.json gives.
--- @param helpers table Driver assertions and case registration.
local function run_config(helpers)
	for _, valid in ipairs({ { 0, 0 }, { 1, 3 }, { 75, 1 } }) do
		helpers.it("live.json accepts " .. valid[1] .. " ms and " .. valid[2] .. " words", function()
			local config, reason = Live.config({ debounce_ms = valid[1], min_words = valid[2], note = "ignored" })
			helpers.assert_eq(config, { debounce_ms = valid[1], min_words = valid[2] })
			helpers.assert_nil(reason)
		end)
	end

	local cases = {
		{ "a missing file", nil, "live.json is missing" },
		{ "a bare number", 80, "live.json is missing" },
		{ "no delay", { min_words = 2 }, "debounce_ms" },
		{ "a delay written as text", { debounce_ms = "80", min_words = 2 }, "debounce_ms" },
		{ "a negative delay", { debounce_ms = -1, min_words = 2 }, "debounce_ms" },
		{ "a fractional delay", { debounce_ms = 80.5, min_words = 2 }, "debounce_ms" },
		{ "an undefined delay", { debounce_ms = NAN, min_words = 2 }, "debounce_ms" },
		{ "an endless delay", { debounce_ms = math.huge, min_words = 2 }, "debounce_ms" },
		{ "no word count", { debounce_ms = 80 }, "min_words" },
		{ "a negative word count", { debounce_ms = 80, min_words = -1 }, "min_words" },
		{ "a fractional word count", { debounce_ms = 80, min_words = 0.5 }, "min_words" },
	}
	for _, case in ipairs(cases) do
		helpers.it("live.json is unusable with " .. case[1], function()
			local config, reason = Live.config(case[2])
			helpers.assert_nil(config)
			helpers.assert_contains(tostring(reason), case[3])
		end)
	end
end

--- Registers what a live keystroke asks for.
--- @param helpers table Driver assertions and case registration.
local function run_decide(helpers)
	local profile = { id = "basic" }
	local cases = {
		{ "the menu count when the receipt has none", { profile_id = "basic" }, 3, 3 },
		{ "the receipt count over the menu's", { profile_id = "basic", num_predictions = 2 }, 5, 2 },
		{ "a single prediction from the menu", { profile_id = "basic" }, 1, 1 },
		{ "a single prediction from the receipt", { profile_id = "basic", num_predictions = 1 }, 5, 1 },
	}
	for _, case in ipairs(cases) do
		helpers.it("a live keystroke asks for " .. case[1], function()
			local decision = Live.decide({ debounce_ms = 80, min_words = 0 }, case[2], case[3], profile)
			helpers.assert_eq(decision,
				{ action = "request", profile = { id = "basic" }, num_predictions = case[4], min_words = 0 })
			helpers.assert_eq(rawequal(decision.profile, profile), true, "the looked-up prompt itself")
		end)
	end

	helpers.it("the word minimum of live.json reaches the request", function()
		local decision = Live.decide({ debounce_ms = 80, min_words = 3 }, { profile_id = "basic" }, 1, profile)
		helpers.assert_eq(decision.min_words, 3)
	end)

	helpers.it("a deleted prompt stops live mode", function()
		helpers.assert_eq(Live.decide({ debounce_ms = 80, min_words = 2 }, { profile_id = "gone" }, 3, nil),
			{ action = "stop", cause = "prompt deleted" })
	end)
end

--- Registers the refused calls: each names its argument and blames its caller.
--- @param helpers table Driver assertions and case registration.
local function run_refusals(helpers)
	local config, receipt = { debounce_ms = 80, min_words = 2 }, { profile_id = "basic" }
	local cases = {
		{ "no configuration", "config must", nil, receipt, 3 },
		{ "an unvalidated configuration", "config must", { min_words = -1 }, receipt, 3 },
		{ "no receipt", "profile_id", config, nil, 3 },
		{ "a receipt without a prompt", "profile_id", config, {}, 3 },
		{ "a receipt with a blank prompt", "profile_id", config, { profile_id = "" }, 3 },
		{ "no menu count", "menu_count", config, receipt, nil },
		{ "a zero menu count", "menu_count", config, receipt, 0 },
		{ "a fractional menu count", "menu_count", config, receipt, 1.5 },
		{ "a zero receipt count", "num_predictions", config, { profile_id = "basic", num_predictions = 0 }, 3 },
		{ "a receipt count that is a switch", "num_predictions", config,
			{ profile_id = "basic", num_predictions = false }, 3 },
	}
	for _, case in ipairs(cases) do
		helpers.it("a live decision refuses " .. case[1], function()
			local ok, err = pcall(function()
				local decision = Live.decide(case[3], case[4], case[5], { id = "basic" })
				return decision
			end)
			helpers.assert_eq(ok, false, "the call must raise")
			helpers.assert_contains(tostring(err), case[2])
			helpers.assert_not_nil(tostring(err):match(OWN_LINE), "blames its caller: " .. tostring(err))
		end)
	end
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Request plan live behaviour", function()
		run_config(helpers)
		run_decide(helpers)
		run_refusals(helpers)
	end)
end

return M
