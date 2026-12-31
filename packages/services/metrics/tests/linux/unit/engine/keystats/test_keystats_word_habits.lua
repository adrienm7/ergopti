--- tests/unit/metrics/engine/keystats/test_keystats_word_habits.lua

--- ==============================================================================
--- MODULE: Keystats Word Habits and Live Speed (Linux)
--- DESCRIPTION:
--- The words the user repeats, which the dashboard offers as hotstrings: how
--- the editing keys change the word being typed, what a change of window
--- forgets, what is stored of it. Also how an expansion moves the live speed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local DAY = "2026-03-10"
local CONTEXT = { app_id = "editor", native_identity = 7, title = "notes" }

local function unknown() return false end

local function text(w, value, context) return w.kl.record_roi_text(value, context or CONTEXT, unknown) end
local function key(w, name, detail) return w.kl.record_roi_key(name, detail, CONTEXT, unknown) end

--- The words offered as hotstrings in the committed writes.
local function candidates(w)
	local words = {}
	for _, row in ipairs(w.raw("roi")) do
		if row.kind == "new_trigger_candidate" then words[#words + 1] = row.meta.word end
	end
	return words
end

--- Types a word the five times that make it a candidate, then writes.
local function five(w, type_once)
	for _ = 1, 5 do type_once() end
	w.kl.flush()
	return candidates(w)
end

helpers.describe("keystats lends the typed words to the completions", function()
	local READER = "metrics.engine.reader.word_reader"

	--- Runs a case whose reader of words writes down what it is asked.
	local function lending(body)
		return function(w)
			local previous, asked = package.loaded[READER], {}
			local function answer(name) return function(...) asked[#asked + 1] = { name, ... }; return name end end
			package.loaded[READER] = { days = answer("days"), of_day = answer("words") }
			local ok, failure = pcall(body, w, asked)
			package.loaded[READER] = previous
			if not ok then error(failure, 0) end
		end
	end

	World.it("from its own store, over the days asked", lending(function(w, asked)
		helpers.assert_eq({ w.kl.word_days(30), w.kl.day_words("2026-03-10") }, { "days", "words" })
		local today = os.date("*t")
		helpers.assert_eq(asked, {
			{ "days", asked[1][2], os.date("%Y-%m-%d", os.time({ year = today.year, month = today.month, day = today.day - 30, hour = 12 })) },
			{ "words", asked[1][2], "2026-03-10" },
		})
		helpers.assert_eq(asked[1][2], w.db_path)
	end))

	World.it("and nothing while the statistics are off", lending(function(w, asked)
		helpers.assert_eq({ w.kl.word_days(30) or "none", w.kl.day_words("2026-03-10") or "none", #asked }, { "none", "none", 0 })
	end), { consent = false })
end)

helpers.describe("keystats offers a repeated word as a hotstring", function()
	World.it("stores the word once with its application and instant, and no context", function(w)
		local found = five(w, function() helpers.assert_eq(text(w, "word "), true) end)
		helpers.assert_eq(found, { "word" })
		local row = w.raw("roi")[1]
		helpers.assert_eq({ row.app, row.date, row.kind }, { "editor", DAY, "new_trigger_candidate" })
		helpers.assert_eq(row.ts, os.date("!%Y-%m-%d %H:%M:%S", World.NOON))
		helpers.assert_eq(row.meta, { word = "word", occurrences = 5 })
	end)

	World.it("follows a Backspace in the word being typed", function(w)
		helpers.assert_eq(five(w, function()
			text(w, "worx")
			helpers.assert_eq(key(w, "backspace"), true)
			text(w, "d ")
		end), { "word" })
	end)

	for _, name in ipairs({ "enter", "tab" }) do
		World.it("ends a word with " .. name, function(w)
			helpers.assert_eq(five(w, function()
				text(w, "word")
				helpers.assert_eq(key(w, name), true)
			end), { "word" })
		end)
	end

	for _, name in ipairs({ "escape", "pageup", "pagedown", "home", "end", "left", "right", "up", "down", "delete", "insert" }) do
		World.it("drops the word being typed when " .. name .. " moves away from it", function(w)
			helpers.assert_eq(five(w, function()
				text(w, "word")
				key(w, name)
				text(w, " ")
			end), {})
		end)
	end

	World.it("keeps the word through a key that neither edits nor moves", function(w)
		helpers.assert_eq(five(w, function()
			text(w, "word")
			key(w, "f5", { mods = { shift = true } })
			text(w, " ")
		end), { "word" })
	end)

	for label, press in pairs({
		["a shortcut"] = { "shortcut" },
		["a Ctrl chord"] = { "backspace", { mods = { ctrl = true } } },
		["an Alt chord"] = { "backspace", { mods = { alt = true } } },
		["a Super chord"] = { "backspace", { mods = { meta = true } } },
	}) do
		World.it("drops the word being typed at " .. label, function(w)
			helpers.assert_eq(five(w, function()
				text(w, "word")
				helpers.assert_eq(key(w, press[1], press[2]), false)
				text(w, " ")
			end), {})
		end)
	end
end)

helpers.describe("keystats offers a repeated word as a hotstring (2)", function()
	World.it("drops the word at another window, an expansion or an interrupted fragment", function(w)
		local other = { app_id = "editor", native_identity = 8, title = "notes" }
		for _, interrupt in ipairs({
			function() helpers.assert_eq(w.kl.observe_roi_context(other), true) end,
			function() w.kl.record_hotstring("editor", "a", "bb", w.advance(10), "autocorrect", 0) end,
			function() w.kl.discard_roi() end,
		}) do
			for _ = 1, 5 do
				text(w, "word")
				interrupt()
				text(w, " ")
			end
		end
		w.kl.flush()
		helpers.assert_eq(candidates(w), {})
	end)

	World.it("keeps the word through a report of the same window", function(w)
		helpers.assert_eq(five(w, function()
			text(w, "wo")
			w.kl.observe_roi_context(CONTEXT)
			text(w, "rd ")
		end), { "word" })
	end)

	World.it("takes nothing from a context that is missing, unidentified or kept out", function(w)
		for _, context in ipairs({ false, {}, { app_id = "editor", title = "t" },
			{ app_id = "editor", native_identity = 7 }, { app_id = "keepassxc", native_identity = 7, title = "t" } }) do
			helpers.assert_eq(w.kl.record_roi_text("word ", context or nil, unknown), false)
			helpers.assert_eq(w.kl.record_roi_key("enter", {}, context or nil, unknown), false)
			helpers.assert_eq(w.kl.observe_roi_context(context or nil), false)
		end
		w.kl.set_private_window(true)
		helpers.assert_eq(text(w, "word "), false)
		w.kl.set_private_window(false)
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), 0)
	end)

	World.it("counts the expansions and what they saved, written at the stop", function(w)
		w.kl.on_app_focus("editor", w.advance(10))
		w.kl.record_hotstring("editor", "ab", "abcdef", w.advance(100), "autocorrect", 0)
		w.kl.record_hotstring("editor", "zz", "zzz", w.advance(100), "personal", 0, true)
		w.kl.stop()
		local rows = w.raw("roi")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq({ rows[1].kind, rows[1].app, rows[1].meta },
			{ "roi_snapshot", "editor", { session_saved = 5, session_fired = 2 } })
	end)

	World.it("names an expansion left unused for a month, from the periodic write", function(w)
		w.kl.record_hotstring("editor", "Oldie", "expansion", w.advance(100), "autocorrect", 0)
		w.advance(31 * 24 * 3600 * 1000)
		w.kl.flush()
		local found = {}
		for _, row in ipairs(w.raw("roi")) do
			if row.kind == "trigger_halflife" then found[#found + 1] = { row.meta.trigger, row.app } end
		end
		helpers.assert_eq(found, { { "oldie", "Unknown" } })
	end)
end)

helpers.describe("keystats live speed after generated text", function()
	--- The live speed after thirty typed keys and one call.
	local function speed_after(w, call)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), "editor") end
		local typed = w.kl.get_live_stats(w.now).wpm
		call(w)
		return w.kl.get_live_stats(w.now).wpm - typed
	end

	World.it("adds the replacement and the replayed delimiter, and removes what was erased", function(w)
		local change = speed_after(w, function()
			w.kl.record_hotstring("editor", "q", "aaaaaaaaaa", w.now, "autocorrect", 10, false, "")
		end)
		helpers.assert_true(math.abs(change) < 1e-6, "ten erased and ten produced leave the speed: " .. change)
		change = speed_after(w, function()
			w.kl.record_hotstring("editor", "q", "aaaaaaaaaa", w.now, "autocorrect", 0, false)
		end)
		local produced = change
		helpers.assert_true(produced > 0, "produced text raises the speed")
		change = speed_after(w, function()
			w.kl.record_hotstring("editor", "q", "aaaaaaaaaa", w.now, "autocorrect", 10, false, "bbbbbbbbbb")
		end)
		helpers.assert_true(change > 0, "the replayed delimiter comes back: " .. change)
	end)

	World.it("ends at a change of window", function(w)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), "editor") end
		helpers.assert_nil(w.kl.get_live_stats(w.now).last_break_time)
		w.advance(50)
		w.kl.end_typing_burst()
		helpers.assert_eq(w.kl.get_live_stats(w.now).last_break_time, w.now / 1000)
	end)

	World.it("starts again from nothing after a pause of the driver", function(w)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), "editor") end
		w.kl.set_script_paused(true)
		w.kl.set_script_paused(false)
		helpers.assert_eq(w.kl.get_live_stats(w.now).wpm, 0)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), "editor") end
		w.kl.set_enabled(false)
		w.kl.set_enabled(true)
		helpers.assert_eq(w.kl.get_live_stats(w.now).wpm, 0)
	end)
end)

helpers.describe("keystats typing burst shown by the readouts", function()
	local function burst(w) return w.kl.get_live_stats(w.now) end

	World.it("starts with text only, never with a line break, a Tab or a correction", function(w)
		for _, neutral in ipairs({ "\n", "\r", "\t" }) do w.kl.on_keydown(neutral, w.advance(100), "editor") end
		w.kl.record_correction("editor", w.advance(100))
		w.kl.record_marker("editor", "[LEFT]", w.advance(100), 105)
		helpers.assert_nil(burst(w).last_input_time)
		w.kl.on_keydown("a", w.advance(100), "editor")
		helpers.assert_eq(burst(w).last_input_time, w.now / 1000)
	end)

	World.it("goes on through a line break, a Tab or a correction", function(w)
		for _, neutral in ipairs({ "\n", "\r", "\t" }) do
			w.kl.on_keydown("a", w.advance(100), "editor")
			w.kl.on_keydown(neutral, w.advance(400), "editor")
			helpers.assert_eq(burst(w).last_input_time, w.now / 1000, "key " .. neutral:byte())
		end
		w.kl.record_correction("editor", w.advance(400))
		helpers.assert_eq(burst(w).last_input_time, w.now / 1000)
		local at = w.now
		w.kl.record_marker("editor", "[LEFT]", w.advance(400), 105)
		helpers.assert_eq(burst(w).last_input_time, at / 1000, "a key that types nothing adds nothing")
	end)

	World.it("ends at a shortcut and not at an ordinary key press", function(w)
		w.kl.on_keydown("a", w.advance(100), "editor")
		w.kl.record_physical_key("editor", 30, w.advance(10), false)
		helpers.assert_nil(burst(w).last_break_time)
		w.kl.record_physical_key("editor", 46, w.advance(10), true)
		helpers.assert_eq(burst(w).last_break_time, w.now / 1000)
	end)

	World.it("ends when a modifier is tapped alone, not when it types", function(w)
		w.kl.on_keydown("a", w.advance(100), "editor")
		w.kl.record_physical_key("editor", 29, w.advance(10), false, "shift")
		w.kl.record_physical_release(29)
		helpers.assert_nil(burst(w).last_break_time, "a Shift types text")
		w.kl.record_physical_key("editor", 29, w.advance(10), false, "ctrl")
		w.kl.record_physical_release(30)
		w.kl.record_physical_release(nil)
		helpers.assert_nil(burst(w).last_break_time)
		w.kl.record_physical_release(29)
		helpers.assert_eq(burst(w).last_break_time, w.now / 1000)
	end)

	World.it("counts a physical key per application, the unnamed one included", function(w)
		w.kl.record_physical_key(nil, 30, w.advance(10))
		w.kl.record_physical_key("", 30, w.advance(10))
		w.kl.record_physical_key("editor", 30.7, w.advance(10))
		w.kl.record_physical_key("editor", 0, w.advance(10))
		w.kl.record_physical_key("editor", -4, w.advance(10))
		w.kl.record_physical_key("editor", "30", w.advance(10))
		w.kl.record_physical_key("editor", 1, w.advance(10))
		w.kl.flush()
		local found = {}
		for _, args in ipairs(w.upserts("scancodes")) do found[args[2]] = args[3] end
		helpers.assert_eq(found, { Unknown = { [30] = 2 }, editor = { [30] = 1, [1] = 1 } })
	end)
end)
