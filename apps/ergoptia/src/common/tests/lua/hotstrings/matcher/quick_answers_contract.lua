--- common/tests/lua/hotstrings/matcher/quick_answers_contract.lua

--- ==============================================================================
--- MODULE: Quick Answers Contract (tests)
--- DESCRIPTION:
--- Replays the written and the drawn questions through the shared rule
--- (hotstrings/engine/matcher/answers/quick_answers.lua), for the suites of macOS and Linux.
--- ==============================================================================

local M = {}

local QuickAnswers = require("hotstrings.engine.matcher.answers.quick_answers")
local SumData = require("tests.lua.typed_sum_data")

local FOLDER = "tests/corpus/hotstrings/"

-- The one language of the cases read with a decimal comma.
local WITH_COMMA = "fr"

local LANGUAGES = { "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no", "pl", "pt", "ru",
	"sv", "tr", "uk", "zh" }

-- The rows of the menu whose names hold an example between brackets.
local SUM_ROW, UNITS_ROW = "menu.hotstrings.typed_sums", "menu.hotstrings.quick_units"
local CURRENCIES_ROW = "menu.hotstrings.quick_currencies"

-- Rates that never change, whatever ships: one euro is two dollars.
local RATES_FILE = "hotstrings/data/quick_answers/rates.json"
local RATES = { source = "ECB", day = "2026-12-31", rates = { EUR = 1, USD = 2, GBP = 0.5, JPY = 160, CHF = 1, IDR = 20000,
	SEK = 10, NOK = 11, CNY = 8, CAD = 1.6 } }

--- Reads the shared data, with RATES for the rates.
local function read_fixed_rates(path)
	return path == RATES_FILE and RATES or SumData.read(path)
end

-- How a question about 40 of one currency is typed, the asked one last, then first.
local ASKED_LAST = { "40 %s in %s =", "40 %s %s =", "how much is 40 %s in %s ? =", "%s40 in %s =", "convert 40%s to %s=" }
local ASKED_FIRST = { "in %s, 40 %s =", "%s 40 %s =", "how many %s is 40 %s =", "to %s 40%s=" }

--- Checks that 40 of one currency are the same amount of another in every order.
local function check_pair(helpers, from, to)
	local money = QuickAnswers.prepare(read_fixed_rates, "en", "currencies")
	local expected = 40 / RATES.rates[from] * RATES.rates[to]
	-- The yen has no cents.
	local near = to == "JPY" and 0.500001 or 0.005001
	local function check(typed)
		local value, sign = (QuickAnswers.of(typed, false, money) or typed):match("^([%d.]+) (%u+)$")
		helpers.assert_eq(sign, to, typed)
		helpers.assert_true(math.abs(value - expected) <= near, typed .. " " .. value)
	end
	for _, order in ipairs(ASKED_LAST) do check(order:format(from, to)) end
	for _, order in ipairs(ASKED_FIRST) do check(order:format(to, from)) end
end

--- Checks the example each menu row shows, in every language.
local function check_examples(helpers)
	for _, language in ipairs(LANGUAGES) do
		local texts = SumData.read("core/i18n/data/locales/" .. language .. ".json")
		local units = QuickAnswers.prepare(SumData.read, language, "units")
		helpers.assert_eq(QuickAnswers.of("10 km to miles =", false, units), "6.21371 mi", language)
		helpers.assert_true(texts[SUM_ROW]:find("12[.,]5 × 4 =") ~= nil, language .. " shows a sum")
		helpers.assert_eq(QuickAnswers.of(texts[UNITS_ROW]:match("%d.*="), false, units), "6.21371 mi", language)
		local money = QuickAnswers.prepare(read_fixed_rates, language, "currencies")
		helpers.assert_eq(QuickAnswers.of(texts[CURRENCIES_ROW]:match("%d.*="), false, money), "12.50 EUR", language)
	end
end

--- The questions about units.
local function run_units(helpers)
	local prepared = {}

	local function asked(rule, language, typed)
		prepared[language] = prepared[language] or QuickAnswers.prepare(SumData.read, language, "units")
		return QuickAnswers[rule](typed, language == WITH_COMMA, prepared[language])
	end

	helpers.describe("quick answers: the shared cases", function()
		for index, vector in ipairs(SumData.read(FOLDER .. "quick_answers.cases.json").vectors) do
			helpers.it(string.format("case %d (%s): %q", index, vector.language, vector.typed), function()
				helpers.assert_eq(asked("of", vector.language, vector.typed), vector.expected)
			end)
		end

		helpers.it("a question gives one answer in every order of its parts", function()
			local vectors = SumData.read(FOLDER .. "_generated/quick_answers_random.cases.json").vectors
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
			check_examples(helpers)
		end)

		helpers.it("an offer tells whose unit it takes where the name has several sizes", function()
			local Answers = require("hotstrings.engine.matcher.answers.door")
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
			helpers.assert_eq(QuickAnswers.of("10 km to miles =", false, QuickAnswers.prepare(SumData.read, "xx", "units")), "6.21371 mi")
		end)
	end)
end

--- The questions about currencies.
local function run_currencies(helpers)
	helpers.describe("quick answers: the shared cases about money", function()
		for index, vector in ipairs(SumData.read(FOLDER .. "quick_currencies.cases.json").vectors) do
			helpers.it(string.format("currency %d (%s): %q", index, vector.language, vector.typed), function()
				local answer, day = QuickAnswers.of(vector.typed, vector.language == WITH_COMMA,
					QuickAnswers.prepare(read_fixed_rates, vector.language, "currencies"))
				helpers.assert_eq({ answer, day }, { vector.expected, vector.shown })
			end)
		end

		helpers.it("money gives one answer in every order of its parts, for every pair", function()
			for from in pairs(RATES.rates) do
				for to in pairs(RATES.rates) do
					if from ~= to then check_pair(helpers, from, to) end
				end
			end
		end)

		helpers.it("the rates that ship name their day, and every currency has one", function()
			local shipped = SumData.read(RATES_FILE)
			helpers.assert_true(shipped.day:find("^%d%d%d%d%-%d%d%-%d%d$") ~= nil, shipped.day)
			for _, currency in ipairs(SumData.read("hotstrings/data/quick_answers/currencies.json").units) do
				helpers.assert_true((shipped.rates[currency.id] or 0) > 0, currency.id)
			end
		end)
	end)
end

--- What the other ports and the menus share with the rule.
local function run_shared(helpers)
	helpers.describe("quick answers: what every port shares", function()
		helpers.it("the shared rule reads with the limits the other ports read", function()
			local rule = {}
			for _, part in ipairs({ "text", "lexicon", "units" }) do
				for name, value in pairs(require("hotstrings.engine.matcher.answers.quick_answers." .. part).RULE) do rule[name] = value end
			end
			helpers.assert_eq(rule, SumData.read("hotstrings/data/quick_answers/words.json").rule)
		end)

		helpers.it("every answerer has its menu row, in the order they are asked", function()
			local rows = {}
			for index, wire in ipairs(require("hotstrings.engine.matcher.answers.rows").WIRING) do
				helpers.assert_eq(wire.setting, "hotstrings." .. wire.id)
				rows[index] = wire.id
			end
			helpers.assert_eq(rows, require("hotstrings.engine.matcher.answers.door").LEAVES)
		end)
	end)
end

--- @param helpers table The driver's test helpers.
function M.run(helpers)
	run_units(helpers)
	run_currencies(helpers)
	run_shared(helpers)
end

return M
