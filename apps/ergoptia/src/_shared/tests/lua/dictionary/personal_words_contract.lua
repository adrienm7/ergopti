--- _shared/tests/lua/dictionary/personal_words_contract.lua

--- The user's own words are gathered from the statistics in short turns, never
--- under a key, and leave with them. windows/tests/unit/dictionary/
--- test_personal_words.ahk plays the same scenes.
local Words = require("dictionary.engine.personal_words")

local SETTINGS = { days = 30, quiet_ms = 1000, rows_a_turn = 2, turn_s = 0.05, refresh_s = 600 }
local LIMITS = { times = 3, shortest = 3, longest = 40, most_words = 100, most_pairs = 0, most_addresses = 0 }

--- A driver whose clock and timers the scene moves.
local function driver(ledger)
	local d = { ledger = ledger, on = true, now = 10000, timers = {}, asked = {}, erased = 0, reports = {} }
	d.words = Words.new({
		is_on = function() return d.on end,
		days = function()
			if d.silent then return nil end
			local days = {}
			for day in pairs(d.ledger) do days[#days + 1] = day end
			table.sort(days, function(a, b) return a > b end)
			return days
		end,
		words_of = function(day)
			if d.broken then error("no such table") end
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
	})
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
		local memory = d.words:memory()
		local entry = memory and memory.words[word]
		return entry and entry.times
	end
	local letters = { to_lower = {}, to_upper = {}, base = {} }
	for byte = 97, 122 do
		local small, capital = string.char(byte), string.char(byte - 32)
		letters.to_lower[small], letters.to_lower[capital] = small, small
		letters.to_upper[small], letters.to_upper[capital] = capital, capital
		letters.base[small] = small
	end
	d.words:start({ constants = { personal = SETTINGS }, charset = letters,
		personal_limits = function() return LIMITS end })
	return d
end

--- What is read, and when.
local function reading(helpers)
	helpers.it("personal words: the days add up, the newest first", function()
		local d = driver({ ["2026-01-01"] = { alpha = 2 }, ["2026-01-03"] = { alpha = 3, beta = 1 } })
		d.settle()
		helpers.assert_eq(d.times("alpha"), 5, "alpha")
		helpers.assert_eq(d.times("beta"), 1, "beta")
		helpers.assert_eq(table.concat(d.asked, " "), "2026-01-03 2026-01-01", "order")
	end)

	helpers.it("personal words: a turn reads a few rows only", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3, beta = 3, gamma = 3, delta = 3, epsilon = 3 } })
		d.turn() -- the list
		d.turn() -- the day
		d.turn()
		helpers.assert_eq(d.words:memory().word_count, SETTINGS.rows_a_turn, "words after one turn")
	end)

	helpers.it("personal words: nothing is read under the fingers", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.words:touched()
		d.now = d.now + 400
		helpers.assert_eq(d.turn(), 0.6, "the rest of the pause")
		helpers.assert_eq(#d.asked, 0, "read while typing")
		d.now = d.now + 600
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "read after the pause")
	end)

	helpers.it("personal words: the day that goes on is not counted twice", function()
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
	helpers.it("personal words: erased statistics take them away at once", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 }, ["2026-01-02"] = { beta = 3 } })
		d.settle()
		d.erased = 1
		helpers.assert_eq(d.words:memory(), nil, "kept after the statistics were erased")
		d.ledger = { ["2026-01-02"] = { beta = 3 } }
		d.settle()
		helpers.assert_eq(d.times("alpha"), nil, "an erased word")
		helpers.assert_eq(d.times("beta"), 3, "a word that stays")
	end)

	helpers.it("personal words: a day that lost words is gathered again", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 }, ["2026-01-02"] = { beta = 9 } })
		d.settle()
		d.ledger["2026-01-02"].beta = 4
		d.settle()
		helpers.assert_eq(d.times("beta"), 4, "beta")
		helpers.assert_eq(d.times("alpha"), 3, "alpha")
		d.ledger = { ["2026-01-03"] = { gamma = 3 } }
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "a day older than the window keeps what it taught")
		d.ledger = {}
		d.settle()
		helpers.assert_eq(d.times("gamma"), nil, "nothing is left")
	end)

	helpers.it("personal words: they need the statistics on", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.settle()
		d.on = false
		helpers.assert_eq(d.words:memory(), nil, "offered with the statistics off")
		d.asked = {}
		helpers.assert_eq(d.turn(), SETTINGS.refresh_s, "waits")
		helpers.assert_eq(#d.asked, 0, "read with the statistics off")
		d.on = true
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "on again")
	end)

	helpers.it("personal words: a store that does not answer is asked later", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.silent = true
		helpers.assert_eq(d.turn(), SETTINGS.refresh_s, "waits")
		d.silent, d.broken = false, true
		d.turn()
		helpers.assert_eq(d.turn(), SETTINGS.refresh_s, "waits after an error")
		helpers.assert_eq(#d.reports, 1, "reported once")
		d.broken = false
		d.settle()
		helpers.assert_eq(d.times("alpha"), 3, "read in the end")
	end)

	helpers.it("personal words: stopped, nothing goes on", function()
		local d = driver({ ["2026-01-01"] = { alpha = 3 } })
		d.settle()
		d.words:stop()
		helpers.assert_eq(d.words:memory(), nil, "kept once stopped")
		helpers.assert_eq(d.timers[1].cancelled, true, "the next turn")
	end)

	helpers.it("personal words: a missing port is refused", function()
		local made, failure = pcall(Words.new, {})
		assert(not made and tostring(failure):find("is_on", 1, true), tostring(failure))
	end)
end

return function(helpers)
	reading(helpers)
	leaving(helpers)
end
