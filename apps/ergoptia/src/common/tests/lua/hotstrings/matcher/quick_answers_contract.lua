--- common/tests/lua/hotstrings/matcher/quick_answers_contract.lua

--- ==============================================================================
--- MODULE: Quick Answers Contract (tests)
--- DESCRIPTION:
--- Replays the written and the drawn questions through the shared rule
--- (hotstrings/engine/matcher/answers/quick_answers.lua), for the suites of macOS and Linux.
--- ==============================================================================

local M = {}

local QuickAnswers = require("hotstrings.engine.matcher.answers.quick_answers")
local Civil = require("core.timing.engine.civil")
local SumData = require("tests.lua.typed_sum_data")
local Zones = require("hotstrings.engine.matcher.answers.quick_answers.zones")

local FOLDER = "tests/corpus/hotstrings/"

-- The one language of the cases read with a decimal comma.
local WITH_COMMA = "fr"

local LANGUAGES = { "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no", "pl", "pt", "ru",
	"sv", "tr", "uk", "zh" }

-- The rows of the menu whose names hold an example between brackets.
local SUM_ROW, UNITS_ROW = "menu.hotstrings.typed_sums", "menu.hotstrings.quick_units"
local CURRENCIES_ROW, TIMES_ROW = "menu.hotstrings.quick_currencies", "menu.hotstrings.quick_times"
local DATES_ROW = "menu.hotstrings.quick_dates"
local NUMBERS_ROW = "menu.hotstrings.quick_numbers"

-- What « in 3 weeks » answers at the instant of the cases, without the day of the week.
local THREE_WEEKS = { "26", "2027" }

local PLACES_FILE = "hotstrings/data/quick_answers/places.json"
local NAMES_FOLDER = "hotstrings/data/quick_answers/locales/"

-- « Congo » is two countries, and answers nothing where they have no other name.
local SHARED_NAME = "CG"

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
			helpers.assert_eq(QuickAnswers.of("combien font 10 km en m =", false, QuickAnswers.prepare(SumData.read, "fr-CA", "units")), "10000 m")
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

--- The clock of the cases about the hour.
--- @param data table quick_times.cases.json.
local function fixed_clock(data)
	local year, month, day, hour, minute = data.now:match("^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+)Z$")
	local now = Civil.days_from_civil(tonumber(year), tonumber(month), tonumber(day)) * 1440 + tonumber(hour) * 60 + tonumber(minute)
	local zone = SumData.read(PLACES_FILE).zones[data.here]
	return { now = function() return now end, offset_at = function(instant) return Zones.offset_at(zone, instant) end }
end

--- Every name of a place reads as the index of its language writes it.
local function check_names(helpers, language)
	local fold = SumData.read("core/text/data/text_fold.json").fold
	local lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon").new(fold)
	local english, own = SumData.read(NAMES_FOLDER .. "en.json"), SumData.read(NAMES_FOLDER .. language .. ".json")
	for name in pairs(own.index) do helpers.assert_eq(lexicon:key(name), name, language) end
	local places = SumData.read(PLACES_FILE).places
	for place, name in pairs(own.names) do
		local key = lexicon:key(name)
		-- A country with several hours is named and never found.
		if places[place] and place ~= SHARED_NAME then helpers.assert_true((own.index[key] or english.index[key]) ~= nil, language .. " finds " .. name) end
	end
end

--- The questions about the hour somewhere else.
local function run_times(helpers)
	helpers.describe("quick answers: the shared cases about the hour", function()
		local data = SumData.read(FOLDER .. "quick_times.cases.json")
		local clock, prepared = fixed_clock(data), {}
		for index, vector in ipairs(data.vectors) do
			helpers.it(string.format("hour %d (%s): %q", index, vector.language, vector.typed), function()
				local language = vector.language
				prepared[language] = prepared[language] or QuickAnswers.prepare(SumData.read, language, "times")
				local answer, shown = QuickAnswers.of(vector.typed, language == WITH_COMMA, prepared[language], clock)
				helpers.assert_eq({ answer, shown }, { vector.expected, vector.shown })
			end)
		end

		for index, vector in ipairs(SumData.read(FOLDER .. "_generated/quick_times_random.cases.json").vectors) do
			helpers.it(string.format("drawn hour %d (%s): %q", index, vector.language, vector.typed[1]), function()
				local language = vector.language
				prepared[language] = prepared[language] or QuickAnswers.prepare(SumData.read, language, "times")
				for _, typed in ipairs(vector.typed) do
					helpers.assert_eq((QuickAnswers.of(typed, language == WITH_COMMA, prepared[language], clock)), vector.expected, typed)
				end
			end)
		end

		helpers.it("each zone has the offset the system gives it, year after year", function()
			local proof, zones = SumData.read(FOLDER .. "zone_offsets.cases.json"), SumData.read(PLACES_FILE).zones
			for zone, offsets in pairs(proof.offsets) do
				for index, offset in ipairs(offsets) do
					helpers.assert_eq(Zones.offset_at(zones[zone], proof.instants[index]), offset, zone .. " " .. index)
				end
			end
		end)

		helpers.it("each name of a place is read as it is written", function()
			for _, file in ipairs(LANGUAGES) do check_names(helpers, file) end
		end)

		helpers.it("the example of each language answers", function()
			for _, language in ipairs(LANGUAGES) do
				local text = SumData.read("core/i18n/data/locales/" .. language .. ".json")[TIMES_ROW]
				local answer = QuickAnswers.of(text:match("（(.-=)") or text:match("%((.-=)"), true, QuickAnswers.prepare(SumData.read, language, "times"), clock)
				helpers.assert_true((answer or ""):find("^0?9[:.]30$") ~= nil, text .. " " .. tostring(answer))
			end
		end)

		helpers.it("the places are read only for a question about the hour", function()
			local read = {}
			local rule = QuickAnswers.prepare(function(path)
				read[path] = true
				return SumData.read(path)
			end, "en", "times")
			helpers.assert_eq(QuickAnswers.of("x + 3 =", false, rule, clock), nil)
			helpers.assert_eq(read[PLACES_FILE], nil)
			helpers.assert_eq(QuickAnswers.of("time New York =", false, rule, clock), "09:30")
			helpers.assert_eq(read[PLACES_FILE], true)
		end)

		helpers.it("the Windows port reads the limits of this one", function()
			local rule = SumData.read("hotstrings/data/quick_answers/time_words.json").rule
			for name, value in pairs(require("hotstrings.engine.matcher.answers.quick_answers.times").RULE) do
				helpers.assert_eq(rule[name], value, name)
			end
		end)

		helpers.it("the clock of the computer is read in minutes", function()
			local system = require("hotstrings.engine.matcher.answers.quick_answers.times").SYSTEM_CLOCK
			local now = system.now()
			helpers.assert_eq(now, math.floor(now))
			helpers.assert_true(math.abs(now * 60 - os.time()) < 120, "it is now")
			local offset = system.offset_at(now)
			helpers.assert_true(offset % 15 == 0 and math.abs(offset) <= 14 * 60, "an offset a zone has")
		end)
	end)
end

--- Checks the written questions of one kind, then the drawn ones in every order of their parts.
--- @param asked function(language, typed) -> answer, shown
--- @param name string What the cases are about, « quick_dates ».
--- @param file string The written cases.
--- @param drawn string The drawn ones.
local function check_cases(helpers, asked, name, file, drawn)
	for index, vector in ipairs(SumData.read(FOLDER .. file).vectors) do
		helpers.it(string.format("%s %d (%s): %q", name, index, vector.language, vector.typed), function()
			local answer, shown = asked(vector.language, vector.typed)
			helpers.assert_eq({ answer, shown }, { vector.expected, vector.shown })
		end)
	end

	helpers.it(name .. ": one answer in every order of the parts", function()
		local vectors = SumData.read(FOLDER .. "_generated/" .. drawn).vectors
		helpers.assert_true(#vectors > 0, "the file holds questions")
		for _, vector in ipairs(vectors) do
			for _, typed in ipairs(vector.typed) do
				helpers.assert_eq((asked(vector.language, typed)), vector.expected, typed)
			end
		end
	end)
end

--- The questions about days.
local function run_dates(helpers)
	helpers.describe("quick answers: the shared cases about days", function()
		local data = SumData.read(FOLDER .. "quick_dates.cases.json")
		local clock, prepared = fixed_clock(data), {}

		local function asked(language, typed)
			prepared[language] = prepared[language] or QuickAnswers.prepare(SumData.read, language, "dates")
			return QuickAnswers.of(typed, language == WITH_COMMA, prepared[language], clock)
		end

		check_cases(helpers, asked, "quick_dates", "quick_dates.cases.json", "quick_dates_random.cases.json")

		helpers.it("the example of each language answers", function()
			for _, language in ipairs(LANGUAGES) do
				local text = SumData.read("core/i18n/data/locales/" .. language .. ".json")[DATES_ROW]
				local answer = asked(language, text:match("（(.-=)") or text:match("%((.-=)")) or ""
				for _, part in ipairs(THREE_WEEKS) do
					helpers.assert_true(answer:find(part, 1, true) ~= nil, text .. " " .. answer)
				end
			end
		end)

		helpers.it("two dates with their years are days, and « 25/12 » stays a sum", function()
			local Answers = require("hotstrings.engine.matcher.answers.door")
			local function answer(typed)
				return (Answers.after(typed, function() return "offer" end, "en", SumData.read))
			end
			helpers.assert_eq(answer("12/25/2027 - 12/1/2027 ="), " 24 days")
			helpers.assert_eq(answer("2027-12-25 - 2027-12-01 ="), " 24 days")
			helpers.assert_eq(answer("25/5 ="), " 5")
		end)

		helpers.it("the Windows port reads the limits about days of this one", function()
			local rule = SumData.read("hotstrings/data/quick_answers/date_words.json").rule
			for name, value in pairs(require("hotstrings.engine.matcher.answers.quick_answers.date_days").RULE) do
				helpers.assert_eq(rule[name], value, name)
			end
		end)
	end)
end

--- The questions about numbers.
local function run_numbers(helpers)
	helpers.describe("quick answers: the shared cases about numbers", function()
		-- Each draw gives the largest number it may.
		local clock, prepared = { draw = function(most) return most end }, {}

		local function asked(language, typed)
			prepared[language] = prepared[language] or QuickAnswers.prepare(SumData.read, language, "numbers")
			return QuickAnswers.of(typed, language == WITH_COMMA, prepared[language], clock)
		end

		check_cases(helpers, asked, "quick_numbers", "quick_numbers.cases.json", "quick_numbers_random.cases.json")

		helpers.it("the example of each language answers", function()
			for _, language in ipairs(LANGUAGES) do
				local text = SumData.read("core/i18n/data/locales/" .. language .. ".json")[NUMBERS_ROW]
				helpers.assert_eq((asked(language, text:match("（(.-=)") or text:match("%((.-=)"))), "0xFF", text)
			end
		end)

		helpers.it("a draw of the computer stays in its range and changes", function()
			local rule, seen = prepared.en or QuickAnswers.prepare(SumData.read, "en", "numbers"), {}
			local kinds = 0
			for _ = 1, 200 do
				local drawn = tonumber((QuickAnswers.of("random number between 3 and 7 =", false, rule)))
				helpers.assert_true(drawn >= 3 and drawn <= 7 and drawn % 1 == 0, "a whole number from 3 to 7")
				if not seen[drawn] then seen[drawn], kinds = true, kinds + 1 end
			end
			helpers.assert_eq(kinds, 5, "each number of the range comes")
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
	run_times(helpers)
	run_dates(helpers)
	run_numbers(helpers)
	run_shared(helpers)
end

return M
