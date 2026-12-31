--- common/tests/lua/hotstrings/matcher/quick_answers_contract.lua

--- ==============================================================================
--- MODULE: Quick Answers Contract (tests)
--- DESCRIPTION:
--- Replays the written and the drawn questions through the shared rule
--- (hotstrings/engine/matcher/quick_answers.lua), for the suites of macOS and Linux.
--- ==============================================================================

local M = {}

local QuickAnswers = require("hotstrings.engine.matcher.quick_answers")
local SumData = require("tests.lua.typed_sum_data")

local FOLDER = "tests/corpus/hotstrings/"

-- The one language of the cases read with a decimal comma.
local WITH_COMMA = "fr"

local LANGUAGES = { "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no", "pl", "pt", "ru",
	"sv", "tr", "uk", "zh" }

-- The rows of the menu whose names hold an example between brackets.
local SUM_ROW, UNITS_ROW = "menu.hotstrings.typed_sums", "menu.hotstrings.quick_units"

--- @param helpers table The driver's test helpers.
function M.run(helpers)
	local prepared = {}

	local function asked(rule, language, typed)
		prepared[language] = prepared[language] or QuickAnswers.prepare(SumData.read, language)
		return QuickAnswers[rule](typed, language == WITH_COMMA, prepared[language])
	end

	helpers.describe("quick answers: the shared cases", function()
		for index, vector in ipairs(SumData.read(FOLDER .. "quick_answers.cases.json").vectors) do
			helpers.it(string.format("case %d (%s): %q", index, vector.language, vector.typed), function()
				helpers.assert_eq(asked("of", vector.language, vector.typed), vector.expected)
			end)
		end

		helpers.it("a question gives one answer in every order of its parts", function()
			local vectors = SumData.read(FOLDER .. "quick_answers_random.cases.json").vectors
			helpers.assert_true(#vectors > 0, "the file holds questions")
			for _, vector in ipairs(vectors) do
				for _, typed in ipairs(vector.typed) do
					helpers.assert_eq(asked("of", vector.language, typed), vector.expected, typed)
				end
			end
		end)

		helpers.it("what is typed keeps the space before « = »", function()
			helpers.assert_eq(asked("written", "fr", "10 km en m ="), " 10000 m")
			helpers.assert_eq(asked("written", "fr", "10 km en m="), "10000 m")
			helpers.assert_eq(asked("written", "fr", "10 km ="), nil)
		end)

		helpers.it("every language reads its own names", function()
			for _, language in ipairs(LANGUAGES) do
				local answers = QuickAnswers.prepare(SumData.read, language)
				helpers.assert_eq(QuickAnswers.of("10 km to miles =", false, answers), "6.21371 mi", language)
				local texts = SumData.read("core/i18n/data/locales/" .. language .. ".json")
				helpers.assert_true(texts[SUM_ROW]:find("12[.,]5 × 4 =") ~= nil, language .. " shows a sum")
				local example = texts[UNITS_ROW]:match("%d.*=")
				helpers.assert_eq(QuickAnswers.of(example, false, answers), "6.21371 mi", language .. ": " .. example)
			end
		end)

		helpers.it("an offer tells whose unit it takes where the name has several sizes", function()
			local Answers = require("hotstrings.engine.matcher.answers")
			local function shown(typed)
				local written, mode, variant = Answers.after(typed, function() return "offer" end, "en", SumData.read)
				helpers.assert_eq(mode, "offer")
				return Answers.shown(written, variant)
			end
			helpers.assert_eq(shown("1 gallon in liters ="), "3.78541 L (US)")
			helpers.assert_eq(shown("4.54609 liters in imperial gallons ="), "1 imp gal")
			helpers.assert_eq(shown("12 + 30 ="), "42")
		end)

		helpers.it("a language without words is read in English", function()
			helpers.assert_eq(QuickAnswers.of("10 km to miles =", false, QuickAnswers.prepare(SumData.read, "xx")), "6.21371 mi")
		end)
	end)
end

return M
