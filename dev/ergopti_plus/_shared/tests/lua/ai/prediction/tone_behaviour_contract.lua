--- _shared/tests/lua/ai/prediction/tone_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Tone Ladder Behaviour Contract
--- DESCRIPTION:
--- Pins the register a "more formal" or "more familiar" step moves to, which text
--- it rewrites, and how the model's answer is read.
--- ==============================================================================

local M = {}

local LABELS = { [false] = "stopping", [true] = "cycling" }

--- Registers the ladder and step cases.
--- @param helpers table Driver assertions and case registration.
--- @param Tone table The module under test.
local function step_cases(helpers, Tone)
	helpers.it("the ladder, its start, its directions and its tag are the ones the actions use", function()
		for index, id in ipairs({ "tone_familiar", "tone_neutral", "tone_formal", "tone_very_formal" }) do
			helpers.assert_eq(Tone.LADDER[index], id)
		end
		helpers.assert_eq(#Tone.LADDER, 4)
		helpers.assert_eq(Tone.START_LEVEL, 2)
		helpers.assert_eq(Tone.MORE_FORMAL, 1)
		helpers.assert_eq(Tone.MORE_FAMILIAR, -1)
		helpers.assert_eq(Tone.OUTPUT_TAG, "REWRITE:")
	end)

	helpers.it("a step moves one rung, and stops or wraps at an end", function()
		for _, case in ipairs({
			{ 1, 1, 2, 2 }, { 2, 1, 3, 3 }, { 3, 1, 4, 4 }, { 4, 1, false, 1 },
			{ 4, -1, 3, 3 }, { 3, -1, 2, 2 }, { 2, -1, 1, 1 }, { 1, -1, false, 4 },
		}) do
			local level, direction = case[1], case[2]
			for _, cycle in ipairs({ false, true }) do
				local expected = case[cycle and 4 or 3] or nil
				helpers.assert_eq(Tone.step(level, direction, cycle), expected,
					level .. " by " .. direction .. " " .. LABELS[cycle])
			end
		end
	end)

	helpers.it("a wrong direction or level raises and names it", function()
		for _, case in ipairs({
			{ 2, 0, "direction must be" }, { 2, 2, "direction must be" }, { 2, false, "direction must be" },
			{ 2, "1", "direction must be" }, { 0, 1, "level out of range: 0" }, { 5, -1, "level out of range: 5" },
			{ 0.5, 1, "level out of range: 0.5" }, { 4.5, -1, "level out of range: 4.5" },
			{ "2", 1, "level out of range: 2" }, { false, 1, "level out of range: nil" },
		}) do
			local ok, err = pcall(Tone.step, case[1] or nil, case[2] or nil, true)
			helpers.assert_eq(ok, false, case[3])
			helpers.assert_true(tostring(err):find(case[3], 1, true) ~= nil, case[3] .. " in " .. tostring(err))
		end
	end)
end

--- Registers the planning cases.
--- @param helpers table Driver assertions and case registration.
--- @param Tone table The module under test.
local function plan_cases(helpers, Tone)
	helpers.it("a selection the actions did not write starts from itself at neutral", function()
		local other = { source = "salut", output = "Bonjour.", level = 3 }
		for label, memory in pairs({ none = false, number = 5, boolean = true, text = "memo", other = other }) do
			local plan, reason = Tone.plan("coucou", memory or nil, 1, false)
			helpers.assert_eq(plan.source, "coucou", label)
			helpers.assert_eq(plan.level, 3, label)
			helpers.assert_eq(plan.profile_id, "tone_formal", label)
			helpers.assert_eq(reason, nil, label)
		end
		local familiar = Tone.plan("coucou", nil, -1, false)
		helpers.assert_eq(familiar.level, 1)
		helpers.assert_eq(familiar.profile_id, "tone_familiar")
	end)

	helpers.it("the last rewrite resumes from its original, through remember", function()
		local first = Tone.plan("salut", nil, 1, false)
		local memory = Tone.remember(first, "Bonjour.")
		helpers.assert_eq(memory.source, "salut")
		helpers.assert_eq(memory.output, "Bonjour.")
		helpers.assert_eq(memory.level, 3)
		local second = Tone.plan("Bonjour.", memory, 1, false)
		helpers.assert_eq(second.source, "salut")
		helpers.assert_eq(second.level, 4)
		helpers.assert_eq(second.profile_id, "tone_very_formal")
	end)

	helpers.it("an end of the ladder says so, or wraps when cycling", function()
		local memory = { source = "salut", output = "Veuillez.", level = 4 }
		local plan, reason = Tone.plan("Veuillez.", memory, 1, false)
		helpers.assert_eq(plan, nil)
		helpers.assert_eq(reason, "end_of_ladder")
		local wrapped = Tone.plan("Veuillez.", memory, 1, true)
		helpers.assert_eq(wrapped.level, 1)
		helpers.assert_eq(wrapped.source, "salut")
	end)

	helpers.it("a blank or missing selection has nothing to rewrite", function()
		for _, selection in ipairs({ "", "  \n\t", false, 7, { "x" } }) do
			local plan, reason = Tone.plan(selection or nil, nil, 1, true)
			helpers.assert_eq(plan, nil, tostring(selection))
			helpers.assert_eq(reason, "empty_selection", tostring(selection))
		end
	end)
end

--- Registers the answer reading cases.
--- @param helpers table Driver assertions and case registration.
--- @param Tone table The module under test.
local function extract_cases(helpers, Tone)
	helpers.it("the first line after the tag is read, trimmed and without bold", function()
		for _, case in ipairs({
			{ "plain", "REWRITE: Merci.", "Merci." },
			{ "any casing", "ReWrItE: Merci.", "Merci." },
			{ "preamble", "Sure! rewrite : Hi there.  ", "Hi there." },
			{ "tag on its own line", "REWRITE\t:\n\n  Salut", "Salut" },
			{ "line feed ends it", "REWRITE: Bonjour.\nNote: vous.", "Bonjour." },
			{ "carriage return ends it", "REWRITE: Bonjour.\rNote", "Bonjour." },
			{ "bold tag", "**REWRITE:** Merci !", "Merci !" },
			{ "bold word", "REWRITE: un **grand** merci", "un grand merci" },
		}) do
			helpers.assert_eq(Tone.extract(case[2]), case[3], case[1])
		end
	end)

	helpers.it("one quote pair wrapping the whole answer is removed, nothing else", function()
		for _, case in ipairs({
			{ "straight", 'REWRITE: "Merci pour tout."', "Merci pour tout." },
			{ "one letter", 'REWRITE: "a"', "a" },
			{ "curly", "REWRITE: “Merci.”", "Merci." },
			{ "guillemets with spaces", "REWRITE: « Merci. »", "Merci." },
			{ "doubled keeps one", 'REWRITE: ""oui""', '"oui"' },
			{ "only the outer pair", 'REWRITE: "« oui »"', "« oui »" },
			{ "inner quotes", "REWRITE: Il a dit « oui » hier.", "Il a dit « oui » hier." },
			{ "opening only", 'REWRITE: "oui, dit-il', '"oui, dit-il' },
			{ "closing only", 'REWRITE: il a dit "oui"', 'il a dit "oui"' },
			{ "mismatched", 'REWRITE: "oui»', '"oui»' },
			{ "a lone quote", 'REWRITE: "', '"' },
			{ "two quoted parts", 'REWRITE: "Oui" ou "non"', '"Oui" ou "non"' },
			{ "two parts, the first ending on a lone letter", 'REWRITE: "Plan B" ou "rien"', '"Plan B" ou "rien"' },
			{ "a guillemet pair opening the answer", "REWRITE: ««Oui» dit-il»", "«Oui» dit-il" },
			{ "two parts in guillemets", "REWRITE: « a » et « b »", "« a » et « b »" },
			{ "a quote inside the pair", 'REWRITE: "Il a dit "oui" hier."', 'Il a dit "oui" hier.' },
			{ "a bracketed quote inside the pair", 'REWRITE: "Lui ("oui") et moi"', 'Lui ("oui") et moi' },
			{ "guillemets inside the pair", "REWRITE: « Il a dit « oui » hier »", "Il a dit « oui » hier" },
		}) do
			helpers.assert_eq(Tone.extract(case[2]), case[3], case[1])
		end
	end)

	helpers.it("an answer holding no rewrite reads as nothing", function()
		for _, block in ipairs({
			"Merci pour votre aide.", "rewrite this please", "REWRITE:   ", "REWRITE: ****",
			'REWRITE: "  "', 'REWRITE: ""', "REWRITE: «»", "", false, 12, { "REWRITE: x" },
		}) do
			helpers.assert_eq(Tone.extract(block or nil), nil, tostring(block))
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	local Tone = require("ai.engine.prediction.tone")
	helpers.describe("Tone ladder behaviour", function()
		step_cases(helpers, Tone)
		plan_cases(helpers, Tone)
		extract_cases(helpers, Tone)
	end)
end

return M
