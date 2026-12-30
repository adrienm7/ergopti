--- _shared/tests/lua/ai/prediction/prompt_action_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Prompt Action Parameter Behaviour Contract
--- DESCRIPTION:
--- States the per-binding parameter of the prompt prediction action: the values
--- both Lua drivers admit, what they decode to, and how one is built. Expected
--- values are literals.
--- ==============================================================================

local M = {}
local PromptAction = require("ai.engine.prediction.prompt_action")

--- Registers the decoding cases.
--- @param helpers table Driver assertions and case registration.
local function run_parse(helpers)
	helpers.describe("Prompt action parameter decoding", function()
		helpers.it("reads the profile, its own count and a translation target", function()
			local long = string.rep("a", 128)
			local cases = {
				{ "basic", { profile_id = "basic" } },
				{ "user_A-9", { profile_id = "user_A-9" } },
				{ long, { profile_id = long } },
				{ "basic|1", { profile_id = "basic", num_predictions = 1 } },
				{ "basic|10", { profile_id = "basic", num_predictions = 10 } },
				{ "translate|2|Deutsch", { profile_id = "translate", num_predictions = 2, translation_target = "Deutsch" } },
			}
			for _, case in ipairs(cases) do
				local parsed, err = PromptAction.parse(case[1])
				helpers.assert_eq(parsed, case[2], case[1])
				helpers.assert_eq(err, nil, case[1] .. " has no reason")
				helpers.assert_eq(PromptAction.is_valid(case[1]), true, case[1])
			end
		end)

		helpers.it("refuses anything else and says why", function()
			local cases = {
				{ "no value", nil, "not a string" }, { "a number", 3, "not a string" },
				{ "empty", "", "empty profile id" }, { "a count alone", "|3", "empty profile id" },
				{ "a 129 byte id", string.rep("a", 129), "too long" },
				{ "a space in the id", "a b", "invalid profile id" },
				{ "a dot in the id", "a.b|2", "invalid profile id" },
				{ "an empty count", "basic|", "invalid prediction count" },
				{ "a word as count", "basic|x", "invalid prediction count" },
				{ "a fraction", "basic|1.5", "invalid prediction count" },
				{ "a negative count", "basic|-1", "invalid prediction count" },
				{ "a padded count", "basic| 1", "invalid prediction count" },
				{ "zero", "basic|0", "out of range" }, { "eleven", "basic|11", "out of range" },
				{ "a target for another profile", "basic|2|fr", "invalid translation target" },
				{ "an empty target", "translate|2|", "invalid translation target" },
				{ "a target with a separator", "translate|2|a|b", "invalid translation target" },
				{ "a target with a bad count", "translate|x|fr", "invalid prediction count" },
			}
			for _, case in ipairs(cases) do
				local parsed, err = PromptAction.parse(case[2])
				helpers.assert_eq(parsed, nil, case[1])
				helpers.assert_contains(tostring(err), case[3], case[1])
				helpers.assert_eq(PromptAction.is_valid(case[2]), false, case[1])
			end
		end)

		helpers.it("publishes the separator and the bounds of the menu setting", function()
			helpers.assert_eq(PromptAction.SEPARATOR, "|")
			helpers.assert_eq(PromptAction.MIN_PREDICTIONS, 1)
			helpers.assert_eq(PromptAction.MAX_PREDICTIONS, 10)
		end)
	end)
end

--- Registers the encoding cases.
--- @param helpers table Driver assertions and case registration.
local function run_format(helpers)
	helpers.describe("Prompt action parameter encoding", function()
		helpers.it("builds each shape of value", function()
			helpers.assert_eq(PromptAction.format("basic"), "basic")
			helpers.assert_eq(PromptAction.format("basic", 3), "basic|3")
			helpers.assert_eq(PromptAction.format("translate", 1, "fr"), "translate|1|fr")
		end)

		helpers.it("refuses to build a value parse() would reject", function()
			local cases = {
				{ "a bad id", { "a b" }, "invalid profile id" },
				{ "a count out of range", { "basic", 11 }, "out of range" },
				{ "a target without a count", { "translate", nil, "fr" }, "invalid prediction count" },
				{ "a target for another profile", { "basic", 2, "fr" }, "invalid translation target" },
			}
			for _, case in ipairs(cases) do
				local args = case[2]
				local ok, err = pcall(PromptAction.format, args[1], args[2], args[3])
				helpers.assert_eq(ok, false, case[1])
				helpers.assert_contains(tostring(err), "prompt_action.format: ", case[1])
				helpers.assert_contains(tostring(err), case[3], case[1])
			end
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	run_parse(helpers)
	run_format(helpers)
end

return M
