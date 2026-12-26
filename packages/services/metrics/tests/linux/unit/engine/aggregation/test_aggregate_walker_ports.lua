--- tests/unit/metrics/engine/aggregation/test_aggregate_walker_ports.lua

--- ==============================================================================
--- MODULE: What Linux Hands The Shared Walk
--- DESCRIPTION:
--- The finger of each keystroke, its hour and five-minute slot, the real pause
--- before it and the end of an application's context are what only this driver
--- knows. These cases state the rows each of them produces.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Timings = require("core.timing.engine.timings")
local Layouts = require("hotstrings.engine.input_reader")

local PAUSE_MS = Timings.ms("keystats", "max_keystroke_delay_ms")
local BURST_MS = Timings.ms("keystats", "burst_gap_ms")
local SESSION_MS = Timings.ms("keystats", "session_gap_ms")

local DAY, APP = "2026-11-05", "kate"
local KEY = DAY .. "\1" .. APP

local function fresh()
	return helpers.fresh_module("metrics.engine.aggregate_walker")
end

local function typed(text, delay, meta)
	local out = {}
	for char in text:gmatch(".") do out[#out + 1] = { char, delay or 120, meta or {} } end
	return out
end

local function clock(extra)
	local out = { physical_layout = "qwerty" }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

--- The key code the reference keyboard types a character with.
local function code_of(char)
	for code, typed_char in pairs(Layouts.get_layouts().qwerty.unshifted) do
		if typed_char == char then return code end
	end
	error("no key types " .. char)
end

--- Runs a body with one more physical family registered beside the real ones.
local function with_family(name, levels, body)
	local registry = Layouts.get_layouts()
	registry[name] = levels
	local ok, reason = xpcall(body, debug.traceback)
	registry[name] = nil
	if not ok then error(reason, 0) end
end

local function finger_run(walker, text, family, extra)
	local batch = walker.walk(typed(text), DAY, APP, nil, clock(extra or { physical_layout = family }))
	return batch.ergo[KEY].same_finger_streak_max
end

local function sessions(batch)
	local row = batch.sessions[KEY]
	return row and row.count_total or 0
end

helpers.describe("The physical keyboard a keystroke came from", function()
	it("counts the finger of each character on that keyboard", function()
		local walker = fresh()
		helpers.assert_eq(finger_run(walker, "frv", "qwerty"), 3)
		helpers.assert_eq(finger_run(walker, "fj", "qwerty"), 1)
		helpers.assert_eq(finger_run(walker, "F", "qwerty"), 1)
		helpers.assert_eq(finger_run(walker, "\1", "qwerty"), 0, "a character no key types has no finger")
	end)

	it("gives no finger to a character two different fingers type, whichever level", function()
		with_family("test_twice", {
			unshifted = { [code_of("f")] = "1", [code_of("j")] = "1", [code_of("r")] = "1",
				[code_of("d")] = "2", [code_of("g")] = "2",
				[code_of("t")] = "3", [code_of("v")] = "3", [30000] = "4" },
			shifted = { [code_of("k")] = "5", [code_of("l")] = 7 },
		}, function()
			local walker = fresh()
			helpers.assert_eq(finger_run(walker, "1", "test_twice"), 0, "both hands")
			helpers.assert_eq(finger_run(walker, "2", "test_twice"), 0, "two fingers of one hand")
			helpers.assert_eq(finger_run(walker, "33", "test_twice"), 2, "two keys of one finger")
			helpers.assert_eq(finger_run(walker, "4", "test_twice"), 0, "a key the reference keyboard lacks")
			helpers.assert_eq(finger_run(walker, "5", "test_twice"), 1, "a shifted character")
		end)
	end)

	it("reads a family without a shifted level", function()
		with_family("test_bare", { unshifted = { [code_of("f")] = "1" } }, function()
			helpers.assert_eq(finger_run(fresh(), "1", "test_bare"), 1)
		end)
	end)

	it("refuses to count before knowing the fingers of a family", function()
		with_family("test_broken", "not a table", function()
			local ok, reason = pcall(finger_run, fresh(), "a", "test_broken")
			helpers.assert_eq(ok, false)
			helpers.assert_true(reason:find("finger catalog", 1, true) ~= nil, reason)
		end)
	end)

	it("keeps no finger once two differed, and ignores a key the reference lacks", function()
		with_family("test_again", {
			unshifted = { [code_of("f")] = "1", [code_of("j")] = "1", [code_of("r")] = "2", [30000] = "2" },
			shifted = { [code_of("f")] = "1" },
		}, function()
			local walker = fresh()
			helpers.assert_eq(finger_run(walker, "1", "test_again"), 0)
			helpers.assert_eq(finger_run(walker, "22", "test_again"), 2)
		end)
	end)
end)

helpers.describe("The physical keyboard a keystroke came from, continued", function()
	it("says the finger catalog is unavailable when any part of it cannot be read", function()
		local FingerMap = require("metrics.engine.finger_map")
		local registry = Layouts.get_layouts()
		local function unavailable(name, stub)
			local saved, preload = package.loaded[name], package.preload[name]
			package.loaded[name] = stub
			if stub == nil then package.preload[name] = function() error("absent") end end
			local ok, reason = pcall(finger_run, fresh(), "a", "qwerty")
			package.loaded[name], package.preload[name] = saved, preload
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(reason):find("finger catalog", 1, true) ~= nil, tostring(reason))
		end
		unavailable("core.fs.engine.paths", { shared = function() return nil end })
		unavailable("core.fs.engine.paths", nil)
		unavailable("core.text.engine.json", nil)
		local load = FingerMap.load
		FingerMap.load = function() return nil end
		local ok, reason = pcall(finger_run, fresh(), "a", "qwerty")
		FingerMap.load = load
		helpers.assert_eq(ok, false)
		helpers.assert_true(reason:find("finger catalog", 1, true) ~= nil, reason)
		local qwerty = registry.qwerty
		registry.test_other, registry.qwerty = qwerty, {}
		ok, reason = pcall(finger_run, fresh(), "a", "test_other")
		registry.qwerty, registry.test_other = qwerty, nil
		helpers.assert_eq(ok, false)
		helpers.assert_true(reason:find("finger catalog", 1, true) ~= nil, reason)
	end)

	it("refuses a family this host does not register", function()
		for _, family in ipairs({ "dvorak-unregistered", 7, false }) do
			local ok, reason = pcall(fresh().walk, typed("a"), DAY, APP, nil,
				{ physical_layout = family ~= false and family or nil })
			helpers.assert_eq(ok, false)
			helpers.assert_true(reason:find("captured supported physical keyboard family", 1, true) ~= nil, reason)
		end
	end)

	it("walks another device's row with its fingers, or with none for a keyboard unknown here", function()
		local walker = fresh()
		helpers.assert_eq(finger_run(walker, "frv", nil, { physical_layout = "qwerty", foreign = true }), 3)
		for _, family in ipairs({ "mac-only", "", 7 }) do
			local batch = walker.walk(typed("frv"), DAY, APP, nil, { physical_layout = family, foreign = true })
			helpers.assert_eq(batch.ergo[KEY].same_finger_streak_max, 0)
			helpers.assert_eq(batch.app_day[KEY].chars, 3)
		end
	end)

	it("captures the family the keyboard hook reads through", function()
		local saved = package.loaded["platform.input.keyboard_hook"]
		local answer = "qwerty"
		local ok, reason = pcall(function()
			package.loaded["platform.input.keyboard_hook"] = { get_layout = function() return answer end }
			helpers.assert_eq(fresh().capture_layout(), "qwerty")
			answer = "nowhere"
			helpers.assert_eq(pcall(fresh().capture_layout), false)
			package.loaded["platform.input.keyboard_hook"] = {}
			local called, why = pcall(fresh().capture_layout)
			helpers.assert_eq(called, false)
			helpers.assert_true(why:find("no physical family provider", 1, true) ~= nil, why)
		end)
		package.loaded["platform.input.keyboard_hook"] = saved
		assert(ok, reason)
	end)
end)

helpers.describe("What a walk is handed", function()
	it("adds nothing for no stream, without asking for a context", function()
		local walker = fresh()
		local batch = walker.walk(nil, DAY, APP)
		helpers.assert_nil(next(batch.app_day))
		local own = { marker = true }
		helpers.assert_eq(walker.walk("abc", DAY, APP, own), own)
	end)

	it("refuses a stream without a usable input context", function()
		local walker = fresh()
		for _, case in ipairs({
			{ nil, "captured input context" }, { "qwerty", "captured input context" },
			{ { physical_layout = "qwerty", layout = 7 }, "Invalid captured metrics layout label" },
		}) do
			local ok, reason = pcall(walker.walk, typed("a"), DAY, APP, nil, case[1])
			helpers.assert_eq(ok, false)
			helpers.assert_true(reason:find(case[2], 1, true) ~= nil, reason)
		end
	end)

	it("adds to the batch it is given", function()
		local walker = fresh()
		local batch = walker.walk(typed("a"), DAY, APP, nil, clock())
		walker.walk(typed("b"), DAY, APP, batch, clock())
		helpers.assert_eq(batch.app_day[KEY].chars, 2)
	end)
end)

helpers.describe("The hour and five-minute slot of a keystroke", function()
	local NOON = os.time({ year = 2026, month = 11, day = 5, hour = 14, min = 37, sec = 0 })

	local function slots(extra)
		local batch = fresh().walk(typed("a"), DAY, APP, nil, clock(extra))
		local hours, five = {}, {}
		for _, row in pairs(batch.hourly) do hours[#hours + 1] = row.hour end
		for _, row in pairs(batch.hourly_min5) do five[#five + 1] = row.slot end
		return table.concat(hours, ","), table.concat(five, ",")
	end

	local function expect(extra, hour, five)
		local got_hour, got_five = slots(extra)
		helpers.assert_eq(got_hour, hour)
		helpers.assert_eq(got_five, five)
	end

	it("takes the wall time captured with the key first", function()
		expect({ wall_times = { NOON }, times = { 5 }, wall_offset_ms = 3 }, "14", "14:35")
		expect({ wall_times = { tostring(NOON + 180) } }, "14", "14:40")
	end)

	it("else dates the monotonic stamp with the wall offset", function()
		expect({ times = { 5000 }, wall_offset_ms = NOON * 1000 - 5000 }, "14", "14:35")
		expect({ times = { NOON * 1000 } }, "14", "14:35")
		expect({ times = { tostring(NOON * 1000) }, wall_offset_ms = "none" }, "14", "14:35")
	end)

	it("does not round a stamp up into the next slot", function()
		expect({ times = { (NOON - 120) * 1000 - 1 } }, "14", "14:30")
	end)

	it("keeps the slot a replayed row carries", function()
		expect({ slot = { hour = "07", min5 = "07:05" }, wall_times = { NOON } }, "07", "07:05")
	end)

	it("fills no hour table for a keystroke without a time", function()
		expect({}, "", "")
		expect({ times = 5, wall_times = 7 }, "", "")
		expect({ times = { "x" }, wall_times = { "y" } }, "", "")
	end)
end)

helpers.describe("The pause before a keystroke", function()
	local function walk(events, times)
		local batch = fresh().walk(events, DAY, APP, nil, clock({ times = times }))
		return sessions(batch)
	end

	it("cuts a session on the stamps, which the capped delays cannot show", function()
		helpers.assert_eq(walk(typed("ab"), { 1000, 1000 + SESSION_MS + 1000 }), 2)
		helpers.assert_eq(walk(typed("ab"), { 1000, 2000 }), 1)
		helpers.assert_eq(walk(typed("ab")), 1)
	end)

	it("measures a gap between late stamps, not their size", function()
		helpers.assert_eq(walk(typed("ab"), { 10 ^ 9, 10 ^ 9 + 1000 }), 1)
	end)

	it("takes the recorded delay when it is the longer of the two", function()
		local events = { { "a", 120, {} }, { "b", SESSION_MS + 1000, {} } }
		helpers.assert_eq(walk(events, { 1000, 1001 }), 2)
	end)

	it("measures from the last key the user pressed, not from generated text", function()
		for _, mark in ipairs({ true, 1 }) do
			local events = { { "a", 120, {} }, { "x", 1, { s = mark, st = "hotstring" } }, { "b", 1, {} } }
			helpers.assert_eq(walk(events, { 1000, SESSION_MS + 2000, SESSION_MS + 2001 }), 2, tostring(mark))
		end
	end)

	it("reads keystrokes recorded without a third field", function()
		helpers.assert_eq(walk({ { "a", 120 }, { "b", 120 } }, { 1000, SESSION_MS + 2000 }), 2)
	end)
end)

local function words(batch, day)
	local out = {}
	for key, row in pairs(batch.ngram.ngram_words) do
		if key:sub(1, 10) == (day or DAY) then out[#out + 1] = key:match("\1([^\1]*)$") .. ":" .. row.c end
	end
	table.sort(out)
	return table.concat(out, ",")
end

helpers.describe("An application's context across flushes", function()
	it("carries the word, the day and the last stamp to the next flush", function()
		local walker = fresh()
		local ctx = {}
		local first = walker.walk(typed("he"), DAY, APP, nil, clock({ times = { 1000, 1100 } }), ctx)
		helpers.assert_eq(words(first), "", "nothing is over yet")
		helpers.assert_eq(sessions(first), 0)
		helpers.assert_eq(ctx.date, DAY)
		helpers.assert_eq(ctx.app, APP)
		helpers.assert_eq(ctx.last_time, 1100)
		local batch = walker.walk(typed("y "), DAY, APP, nil, clock({ times = { 1200, 1300 } }), ctx)
		helpers.assert_eq(words(batch), "hey:1")
		local later = walker.walk(typed("a"), DAY, APP, nil, clock({ times = { 1300 + SESSION_MS + 1000 } }), ctx)
		helpers.assert_eq(sessions(later), 1, "the gap across flushes ends the session")
	end)

	it("continues a same-finger run over a flush", function()
		local walker = fresh()
		local ctx = {}
		walker.walk(typed("fr"), DAY, APP, nil, clock(), ctx)
		local batch = walker.walk(typed("v"), DAY, APP, nil, clock(), ctx)
		helpers.assert_eq(batch.ergo[KEY].same_finger_streak_max, 3)
		helpers.assert_eq(batch.ergo[KEY].same_hand_streak_max, 3)
	end)

	it("returns the batch it is given even when nothing has ended", function()
		local walker = fresh()
		local ctx = {}
		walker.walk(typed("ab"), DAY, APP, nil, clock({ times = { 1000, 1100 } }), ctx)
		local own = walker.walk(typed("z"), DAY, "other", nil, clock(), {})
		helpers.assert_eq(walker.settle(ctx, 1101, own), own)
	end)

	it("ends the previous day's word under its own day", function()
		local walker = fresh()
		local ctx = {}
		walker.walk(typed("old"), "2026-11-04", APP, nil, clock(), ctx)
		local batch = walker.walk(typed("new"), DAY, APP, nil, clock(), ctx)
		helpers.assert_eq(words(batch, "2026-11-04"), "old:1")
		helpers.assert_eq(words(batch), "")
		helpers.assert_eq(ctx.date, DAY)
	end)

	it("settles only what the elapsed time has ended", function()
		local walker = fresh()
		local ctx = {}
		walker.walk(typed("ab"), DAY, APP, nil, clock({ times = { 1000, 1100 } }), ctx)
		helpers.assert_nil(walker.settle(ctx, 1101))
		helpers.assert_nil(walker.settle(ctx, nil))
		helpers.assert_nil(walker.settle(ctx, "later"))
		helpers.assert_nil(walker.settle(ctx, 1100 + BURST_MS))
		local batch = walker.settle(ctx, 1100 + BURST_MS + 1)
		helpers.assert_eq(batch.bursts[KEY].count_total, 1)
		helpers.assert_eq(words(batch), "")
		batch = walker.settle(ctx, 1100 + PAUSE_MS)
		helpers.assert_eq(words(batch), "ab:1")
		helpers.assert_eq(sessions(batch), 0)
		batch = walker.settle(ctx, 1100 + SESSION_MS + 1)
		helpers.assert_eq(sessions(batch), 1)
		helpers.assert_eq(ctx.date, DAY, "an unforced settle keeps the context")
	end)

	it("judges nothing for a context without a stamp", function()
		local walker = fresh()
		local ctx = {}
		walker.walk(typed("ab"), DAY, APP, nil, clock(), ctx)
		helpers.assert_nil(walker.settle(ctx, 10 ^ 9))
	end)
end)

helpers.describe("An application's context across flushes, continued", function()
	it("ends everything when forced, into the batch it is given", function()
		local walker = fresh()
		local ctx = {}
		walker.walk(typed("ab"), DAY, APP, nil, clock(), ctx)
		local own = walker.walk(typed("z"), DAY, "other", nil, clock(), {})
		helpers.assert_eq(walker.settle(ctx, nil, own, true), own)
		helpers.assert_eq(own.sessions[KEY].count_total, 1)
		helpers.assert_nil(next(ctx))
		helpers.assert_eq(walker.settle(ctx, nil, own, true), own)
		helpers.assert_eq(own.sessions[KEY].count_total, 1, "an emptied context credits nothing twice")
		helpers.assert_nil(walker.settle(ctx, nil, nil, true))
		helpers.assert_nil(walker.settle(nil, nil, nil, true))
		helpers.assert_eq(walker.settle("x", 1, own), own)
	end)

	it("credits the open word at once for a stream without a context", function()
		local batch = fresh().walk(typed("tail"), DAY, APP, nil, clock())
		helpers.assert_eq(words(batch), "tail:1")
		helpers.assert_eq(sessions(batch), 1)
	end)
end)

helpers.describe("A batch read out for the writer", function()
	it("groups each family's tokens by day and application, with their totals", function()
		local walker = fresh()
		local rows = walker.batches_for_writer({ ngram = { ngram_chars = {
			["2026-11-05\1kate\1a"] = { c = 2, td = 30, cd = 4, e = 1, esrc = { none = 1 } },
			["2026-11-05\1kate\1b"] = { c = 1 },
			["2026-11-05\1mail\1a"] = { c = 9 },
			["2026-11-04\1kate\1a"] = { c = 7 },
			["2026-11-05\1kate\1"] = { c = 5 },
			["no separators"] = { c = 5 },
			["2026-11-05\1a\1b\1token"] = { c = 3, identity = { date = "2026-11-05", app = "a\1b", token = "token" } },
		}, ngram_words = { ["2026-11-05\1kate\1"] = { c = 1 } } } })
		local by = {}
		for _, group in ipairs(rows) do
			helpers.assert_eq(group.table_name, "ngram_chars")
			by[group.date .. "/" .. group.app] = group.ngrams
		end
		helpers.assert_eq(#rows, 4)
		local a = by["2026-11-05/kate"].a
		helpers.assert_eq(table.concat({ a.c, a.td, a.cd, a.e, a.sources.none }, " "), "2 30 4 1 1")
		helpers.assert_eq(by["2026-11-05/kate"].b.c, 1)
		helpers.assert_eq(by["2026-11-05/mail"].a.c, 9)
		helpers.assert_eq(by["2026-11-04/kate"].a.c, 7)
		helpers.assert_eq(by["2026-11-05/a\1b"].token.c, 3)
	end)

	it("answers empty lists for no batch, and one row per stored row", function()
		local walker = fresh()
		for _, nothing in ipairs({ false, "x", {} }) do
			helpers.assert_eq(#walker.batches_for_writer(nothing or nil), 0)
		end
		local families = { "chars_class", "errors", "hourly", "hourly_min5", "bursts", "sessions", "app_buckets", "ergo",
			"layouts" }
		local empty = walker.daily_rows(nil)
		local full = {}
		for _, name in ipairs(families) do
			helpers.assert_eq(#empty[name], 0, name)
			full[name] = { one = { id = name .. 1 }, two = { id = name .. 2 } }
		end
		local rows = walker.daily_rows(full)
		for _, name in ipairs(families) do helpers.assert_eq(#rows[name], 2, name) end
		helpers.assert_eq(#walker.daily_rows({}).errors, 0)
	end)
end)
