--- common/tests/lua/hotstrings/matcher/exchange_rates_contract.lua

--- ==============================================================================
--- MODULE: Exchange Rates Contract
--- DESCRIPTION:
--- Replays the shared cases of the public file of rates, and holds the daily question
--- to its promises: a timer alone asks, off asks nothing, the request holds nothing of
--- the user, and a refused file leaves the last good rates.
--- ==============================================================================

local M = {}

local QuickAnswers = require("hotstrings.engine.matcher.answers.quick_answers")
local Rates = require("hotstrings.engine.matcher.answers.quick_answers.rates")
local RatesRefresh = require("hotstrings.engine.matcher.answers.quick_answers.rates_refresh")
local SumData = require("tests.lua.typed_sum_data")

local CASES = "tests/corpus/hotstrings/exchange_rates.cases.json"
local DAY_SEC = 86400
local LATER = "2099-01-04"

local function silent() end

--- A driver whose timer, network, clock and store are tables of the test.
--- @param store table { value = what an earlier session kept }.
local function world(store)
	local self = { asked = {}, timers = {}, now = 1000000, is_wanted = true, is_paused = false, store = store or {}, logged = {} }
	self.owner = RatesRefresh.new(SumData.read(RatesRefresh.RULE_PATH), {
		request = function(url, headers, rule, callback)
			self.asked[#self.asked + 1] = { url = url, headers = headers, rule = rule, answer = callback }
		end,
		after = function(seconds, callback)
			local timer = { seconds = seconds, callback = callback }
			self.timers[#self.timers + 1] = timer
			return timer
		end,
		cancel = function(timer) timer.callback = silent end,
		load = function() return self.store.value end,
		save = function(record) self.store.value = record; return not self.store.is_broken end,
		now = function() return self.now end,
		is_wanted = function() return self.is_wanted end,
		is_paused = function() return self.is_paused end,
		log = { debug = silent, info = function() self.logged[#self.logged + 1] = "info" end,
			warn = function() self.logged[#self.logged + 1] = "warn" end,
			error = function() self.logged[#self.logged + 1] = "error" end },
	})
	--- Lets the last timer end.
	function self.ring() self.timers[#self.timers].callback() end
	return self
end

--- A good file of a day later than that of any version.
local function good_file()
	return (SumData.read(CASES).files[1].xml:gsub("2027%-01%-04", LATER))
end

local function dollars()
	local prepared = QuickAnswers.prepare(SumData.read, "en", "currencies")
	return { QuickAnswers.of("1 EUR in USD =", false, prepared) }
end

local function run_cases(helpers)
	local rule, cases = SumData.read(RatesRefresh.RULE_PATH), SumData.read(CASES)
	for _, case in ipairs(cases.files) do
		helpers.it("file: " .. case.name, function()
			local rates, problem = Rates.read(case.xml, rule)
			helpers.assert_eq(problem, case.problem)
			helpers.assert_eq(rates and rates.day, case.day)
			for code, rate in pairs(case.rates or {}) do helpers.assert_eq(rates.rates[code], rate, code) end
		end)
	end
	for _, case in ipairs(cases.kept) do
		helpers.it("kept: " .. case.name, function()
			local _, problem = Rates.admit(case.kept, rule)
			helpers.assert_eq(problem or "", case.problem)
		end)
	end
	for _, case in ipairs(cases.due) do
		helpers.it("due: " .. case.name, function() helpers.assert_eq(Rates.is_due(case.record, case.now, rule), case.due) end)
	end
	helpers.it("a file longer than the limit is refused, however good", function()
		local long = cases.files[1].xml .. string.rep(" ", rule.most_bytes)
		helpers.assert_eq({ Rates.read(long, rule) }, { nil, "too_long" })
	end)
end

local function run_question(helpers)
	helpers.it("off, no timer runs and nothing is asked", function()
		local driver = world()
		driver.is_wanted = false
		driver.owner:sync()
		helpers.assert_eq({ #driver.timers, #driver.asked }, { 0, 0 })
	end)

	helpers.it("the request holds the address of the file and the name of the program, nothing else", function()
		local driver = world()
		driver.owner:sync()
		helpers.assert_eq(#driver.asked, 0, "the start asks nothing by itself")
		driver.ring()
		helpers.assert_eq(#driver.asked, 1)
		helpers.assert_eq(driver.asked[1].url, "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")
		helpers.assert_eq(driver.asked[1].headers, { ["User-Agent"] = "ErgoptiPlus-Rates/1.0" })
		helpers.assert_true(driver.asked[1].rule.most_bytes > 0 and driver.asked[1].rule.timeout_ms > 0, "the answer is bounded")
	end)

	helpers.it("a good file serves at once and after a restart, and the offer shows its day", function()
		local driver = world()
		driver.owner:sync()
		driver.ring()
		driver.asked[1].answer(200, good_file(), nil)
		helpers.assert_eq(dollars(), { "1.06 USD", "EUR, ECB " .. LATER })
		Rates.keep(nil)
		world({ value = driver.store.value }).owner:sync()
		helpers.assert_eq(dollars(), { "1.06 USD", "EUR, ECB " .. LATER })
	end)

	helpers.it("asks once a day, whatever the number of looks", function()
		local driver = world()
		driver.owner:sync()
		driver.ring()
		driver.asked[1].answer(200, good_file(), nil)
		for _ = 1, 20 do driver.now = driver.now + 900; driver.ring() end
		helpers.assert_eq(#driver.asked, 1)
		driver.now = driver.now + DAY_SEC
		driver.ring()
		helpers.assert_eq(#driver.asked, 2)
	end)

	helpers.it("an answer that is late is not asked again", function()
		local driver = world()
		driver.owner:sync()
		driver.ring()
		driver.now = driver.now + 2 * DAY_SEC
		driver.ring()
		helpers.assert_eq(#driver.asked, 1)
	end)
end

local function run_refusals(helpers)
	helpers.it("a refused file, an error of the bank and a missing network leave the last good rates", function()
		local driver = world()
		driver.owner:sync()
		driver.ring()
		driver.asked[1].answer(200, good_file(), nil)
		for index, answer in ipairs({ { 200, "<html></html>" }, { 503, good_file() }, { 0, nil, "no network" } }) do
			driver.now = driver.now + DAY_SEC
			driver.ring()
			driver.asked[index + 1].answer(answer[1], answer[2], answer[3])
			helpers.assert_eq(dollars(), { "1.06 USD", "EUR, ECB " .. LATER })
			helpers.assert_eq(driver.store.value.rates.day, LATER)
		end
		helpers.assert_eq(driver.logged, { "info", "warn", "warn", "info" })
	end)

	helpers.it("turned off while it waits, the answer is dropped", function()
		local driver = world()
		driver.owner:sync()
		driver.ring()
		driver.is_wanted = false
		driver.owner:sync()
		driver.asked[1].answer(200, good_file(), nil)
		helpers.assert_eq(driver.store.value, nil)
		driver.ring()
		helpers.assert_eq(#driver.asked, 1)
	end)

	helpers.it("paused, it asks nothing and keeps looking", function()
		local driver = world()
		driver.is_paused = true
		driver.owner:sync()
		driver.ring()
		helpers.assert_eq(#driver.asked, 0)
		driver.is_paused = false
		driver.ring()
		helpers.assert_eq(#driver.asked, 1)
	end)

	helpers.it("what was kept and no longer reads well is refused with a warning", function()
		local driver = world({ value = { asked_at = 1, rates = { source = "ECB", day = LATER, rates = { USD = "1" } } } })
		driver.owner:sync()
		helpers.assert_eq(driver.logged, { "warn" })
		helpers.assert_eq(dollars()[2], "EUR, ECB " .. SumData.read("hotstrings/data/quick_answers/rates.json").day)
	end)

	helpers.it("a store that refuses is said, and the session keeps the rates", function()
		local driver = world({ is_broken = true })
		driver.owner:sync()
		driver.ring()
		driver.asked[1].answer(200, good_file(), nil)
		helpers.assert_eq(driver.logged, { "error", "info" })
		helpers.assert_eq(dollars()[2], "EUR, ECB " .. LATER)
	end)

	helpers.it("rates older than those of the version are left aside", function()
		local shipped = SumData.read("hotstrings/data/quick_answers/rates.json")
		Rates.keep({ day = "2001-01-01", source = "ECB", rates = { USD = 9 } })
		helpers.assert_eq(Rates.latest(shipped), shipped)
	end)

	helpers.it("a missing port is refused", function()
		local ok, problem = pcall(RatesRefresh.new, {}, {})
		helpers.assert_eq(ok, false)
		helpers.assert_contains(problem, "request port")
	end)
end

--- @param helpers table The driver's test helpers.
function M.run(helpers)
	helpers.describe("exchange rates: the shared cases and the daily question", function()
		if helpers.after_each then helpers.after_each(function() Rates.keep(nil) end) end
		run_cases(helpers)
		run_question(helpers)
		run_refusals(helpers)
		Rates.keep(nil)
	end)
end

return M
