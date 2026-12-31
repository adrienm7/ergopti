--- common/tests/lua/dictionary/statistics_words_contract.lua

--- The words of the statistics are read one day a turn, never under a key, and leave with the statistics.
--- windows/tests/unit/dictionary/test_statistics_words.ahk plays the same scenes; what a day teaches the engine is
--- in word_host_vectors.json.
local StatisticsWords = require("dictionary.engine.statistics_words")
local Counted = require("dictionary.engine.words.data.counted_words")

local SETTINGS = { days = 30, quiet_ms = 1000, turn_s = 0.05, refresh_s = 600 }

--- The letters and the limits counted_words.lua asks.
local LETTERS = { to_lower = function(_, word) return word:lower() end, fold = function(_, word) return word end,
	shape = function() return "lower" end, write = function(_, word) return word end }
local RULES = { number = function() return 100 end }

--- A driver whose clock and timers the scene moves, over the real counting.
local function driver(ledger)
	local d = { ledger = ledger, on = true, now = 10000, timers = {}, asked = {}, erased = 0, reports = {}, forgot = 0 }
	d.counted = Counted.new(LETTERS, RULES)
	d.reading = StatisticsWords.new({
		is_on = function() return d.on end,
		days = function(count)
			d.window = count
			if d.silent then return nil end
			local days = {}
			for day in pairs(d.ledger) do days[#days + 1] = day end
			table.sort(days, function(a, b) return a > b end)
			return days
		end,
		words_of = function(day)
			if d.broken then error("no such table") end
			if d.mute then return nil end
			d.asked[#d.asked + 1] = day
			local rows = {}
			for word, count in pairs(d.ledger[day]) do rows[#rows + 1] = { word, count } end
			return rows
		end,
		after = function(seconds, fn)
			local timer = { at = seconds, fn = fn }
			d.timers[#d.timers + 1] = timer
			return timer
		end,
		cancel = function(timer) timer.cancelled = true end,
		now_ms = function() return d.now end,
		erasures = function() return d.erased end,
		report = function(message) d.reports[#d.reports + 1] = message end,
	}, {
		counted_days = function(days) return d.counted:days_to_read(days) end,
		count_day = function(day, rows) return d.counted:add_day(day, rows) end,
		forget_counted = function() d.forgot = d.forgot + 1; d.counted:clear() end,
	}, SETTINGS)
	--- Runs the next turn and gives how long the one after it waits.
	function d.turn()
		local timer = table.remove(d.timers, 1)
		assert(timer, "nothing waits")
		if not timer.cancelled then timer.fn() end
		return d.timers[1] and d.timers[1].at
	end
	--- Runs turns until the reading rests.
	function d.settle()
		for _ = 1, 100 do
			if d.turn() == SETTINGS.refresh_s then return end
		end
		error("the reading never rests")
	end
	function d.times(word)
		local entry = d.counted.words[word]
		return entry and entry.times
	end
	d.reading:follow(true)
	return d
end

--- What is read, and when.
local function reading(helpers)
	helpers.it("words of the statistics: the days add up, the newest first, one a turn (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 2 }, ["2026-01-03"] = { alpha = 3, beta = 1 } })
		helpers.assert_eq(d.turn(), SETTINGS.turn_s, "the first day")
		helpers.assert_eq(table.concat(d.asked, " "), "2026-01-03", "one day a turn")
		d.settle()
		helpers.assert_eq({ d.times("alpha"), d.times("beta"), d.window }, { 5, 1, SETTINGS.days })
		helpers.assert_eq(table.concat(d.asked, " "), "2026-01-03 2026-01-01", "order")
	end)

	helpers.it("words of the statistics: nothing is read under the fingers (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.reading:touched()
		d.now = d.now + 400
		helpers.assert_eq(d.turn(), 0.6, "the rest of the pause")
		helpers.assert_eq(#d.asked, 0, "read while typing")
		d.now = d.now + 600
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "read after the pause")
	end)

	helpers.it("words of the statistics: the day that goes on is not counted twice (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.settle()
		d.ledger["2026-01-01"].alpha = 4
		d.settle()
		helpers.assert_eq(d.times("alpha"), 4, "the same day later")
		d.ledger["2026-01-01"].alpha, d.ledger["2026-01-02"] = 5, { alpha = 1 }
		d.settle()
		helpers.assert_eq(d.times("alpha"), 6, "its end and the next day")
		d.settle()
		helpers.assert_eq(d.times("alpha"), 6, "nothing new")
	end)
end

--- What takes the words away.
local function leaving(helpers)
	helpers.it("words of the statistics: erased statistics take them away at once (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 }, ["2026-01-02"] = { beta = 3 } })
		d.settle()
		d.erased = 1
		helpers.assert_eq(d.reading:check(), true, "the statistics are still on")
		helpers.assert_eq({ d.times("alpha"), d.times("beta") }, {}, "kept after the statistics were erased")
		d.reading:check()
		helpers.assert_eq(d.forgot, 1, "forgotten once")
		d.ledger = { ["2026-01-02"] = { beta = 3 } }
		d.settle()
		helpers.assert_eq({ d.times("alpha") or 0, d.times("beta") }, { 0, 3 }, "only what stays is read again")
	end)

	helpers.it("words of the statistics: a day that lost words is read again with the others (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 }, ["2026-01-02"] = { beta = 9 } })
		d.settle()
		d.ledger["2026-01-02"].beta = 4
		d.settle()
		helpers.assert_eq({ d.times("alpha"), d.times("beta") }, { 3, 4 })
		d.ledger = { ["2026-01-03"] = { gamma = 3 } }
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "a day older than the window keeps what it taught")
		d.ledger = {}
		d.settle()
		helpers.assert_eq(d.times("gamma"), nil, "nothing is left")
	end)

	helpers.it("words of the statistics: they need the statistics on (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.settle()
		d.on = false
		helpers.assert_eq(d.reading:check(), false)
		helpers.assert_eq(d.times("alpha"), nil, "offered with the statistics off")
		d.asked = {}
		helpers.assert_eq(d.turn(), SETTINGS.refresh_s, "waits")
		helpers.assert_eq(#d.asked, 0, "read with the statistics off")
		d.on = true
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "on again")
	end)

	helpers.it("words of the statistics: a store that does not answer is asked later (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.silent = true
		helpers.assert_eq(d.turn(), SETTINGS.refresh_s, "waits for the days")
		d.silent, d.mute = false, true
		helpers.assert_eq(d.turn(), SETTINGS.refresh_s, "waits for a day")
		d.mute, d.broken = false, true
		helpers.assert_eq(d.turn(), SETTINGS.refresh_s, "waits after an error")
		helpers.assert_eq(#d.reports, 1, "reported once")
		d.broken = false
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "read in the end")
	end)

	helpers.it("words of the statistics: once nothing is offered, nothing goes on (statistics-words)", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.settle()
		d.reading:follow(true)
		helpers.assert_eq(#d.timers, 1, "wanted twice, read once")
		d.reading:follow(false)
		helpers.assert_eq({ d.times("alpha") or 0, d.timers[1].cancelled }, { 0, true })
		d.reading:follow(false)
		helpers.assert_eq(d.forgot, 1, "stopped twice, forgotten once")
	end)

	helpers.it("words of the statistics: a missing port is refused (statistics-words)", function()
		local made, failure = pcall(StatisticsWords.new, {}, {}, SETTINGS)
		assert(not made and tostring(failure):find("is_on", 1, true), tostring(failure))
	end)
end

--- What a driver gives it, and what it keeps.
local function bounds(helpers)
	helpers.it("words of the statistics: only the most typed words are kept (statistics-words)", function()
		local counted = Counted.new(LETTERS, { number = function(_, key) return key == "learning.max_entries" and 2 or 100 end })
		counted:add_day("2026-01-01", { { "beta", 2 }, { "alpha", 2 }, { "gamma", 1 }, { "delta", 5 } })
		local kept = {}
		for word in pairs(counted.words) do kept[#kept + 1] = word end
		table.sort(kept)
		helpers.assert_eq(kept, { "alpha", "delta" }, "as often typed, the first of the two in order stays")
		counted:add_day("2026-01-02", { { "gamma", 9 } })
		helpers.assert_eq({ counted.words.gamma.times, counted.words.alpha == nil, counted.word_count }, { 9, true, 2 })
	end)

	helpers.it("words of the statistics: a store that raises is said in the driver's log (statistics-words)", function()
		local Recorder = require("tests.lua.dictionary.recorder")
		local logger, lines = Recorder.logger()
		local timers = {}
		Recorder.with_modules({
			["dictionary.engine.statistics_words"] = false,
			["core.logger.engine.shim"] = logger, ["core.logger.engine.logger"] = logger,
			["core.events.timer_scheduler"] = { cancel = function() end,
				after = function(seconds, fn) timers[#timers + 1] = { seconds, fn } return timers[#timers] end },
		}, function()
			local asked
			local reading_words = require("dictionary.engine.statistics_words").of_driver("/data", function(path)
				asked = path
				return "[statistics_words]\ndays = 30\nquiet_ms = 1000\nturn_s = 0.05\nrefresh_s = 600\n"
			end, { is_on = function() return true end, days = function() error("no such table", 0) end,
				words_of = function() end, erasures = function() return 0 end }, function() return 10000 end,
			{ counted_days = function() return {} end, count_day = function() end, forget_counted = function() end })
			helpers.assert_eq(asked, "/data/constants.toml")
			reading_words:follow(true)
			timers[1][2]()
			helpers.assert_eq(#lines, 1)
			helpers.assert_contains(lines[1], "error ")
			helpers.assert_contains(lines[1], "no such table")
			helpers.assert_eq({ timers[1][1], timers[2][1] }, { 0.05, 600 }, "asked again later")
		end)
	end)
end

return function(helpers)
	reading(helpers)
	leaving(helpers)
	bounds(helpers)
end
