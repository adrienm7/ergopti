--- tests/unit/metrics/engine/capture_engine/test_public_writers.lua

--- ==============================================================================
--- MODULE: Public Writer Content Tests
--- DESCRIPTION:
--- The entry each public writer stores, the application it names, and what
--- synthetic text adds to the rows and to the live WPM.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

--- Calls every public writer once.
local function call_every_writer(e)
	e.log_llm("context", { { to_type = "x" } }, "App", {})
	e.log_llm_failed("context", "App", {})
	e.log_shortcut("Cmd+S", "App")
	e.log_hotstring_suggested("App", "t", "r", "g")
	e.log_hotstring_dismissed("App", "t", "r", "g")
	e.log_llm_suggested("App", 2)
	e.log_llm_dismissed("App", { "x" })
	e.log_llm_accepted("x", "App", { "x" }, 1, 0, "")
	e.log_hotstring("t", "replacement", "g")
	e.notify_synthetic("abc", "llm", 1)
end

helpers.describe("writers: refused context", function()
	World.it("store nothing from a password field", function(w)
		w.type("a")
		w.entries = {}
		w.state.is_secure_field = true
		call_every_writer(w.engine)
		helpers.assert_eq(w.engine.log_private_hotstring("t", "r"), false)
		w.drain()
		helpers.assert_eq({ #w.entries, #w.shortcuts, #w.stats, #w.rows }, { 0, 0, 0, 0 })
		helpers.assert_eq(w.tokens(), { "a" })
		helpers.assert_eq(w.engine.get_live_stats().source, "none")
	end)
end)

helpers.describe("writers: stored entries", function()
	World.it("keeps the generation, its provenance and its usage", function(w)
		local extras = { backend = "b", model = "m", system_prompt = "s", user_prompt = "u",
			prompt_tokens = 1, completion_tokens = 2, total_tokens = 3, est_cost_usd = 0.5, elapsed_ms = 7 }
		w.type("a")
		w.engine.log_llm("ctx", { { to_type = "one" }, { to_type = "two" } }, "Mail", extras)
		local entry = w.entries[#w.entries]
		local expected = { type = "llm_generation", app = "Mail", context = "ctx",
			predictions = { "one", "two" }, tag = "<llm_generated>one</llm_generated>" }
		for key, value in pairs(extras) do expected[key] = value end
		helpers.assert_eq(entry, expected)
		helpers.assert_eq(#w.rows, 1, "the typed run is closed first")
		helpers.assert_eq(w.state.last_flush_time, w.now)
	end)

	World.it("drops extras of the wrong type and names the session app", function(w)
		w.state.session_app_name = "Term"
		local bad = { backend = 1, model = 2, system_prompt = 3, user_prompt = 4, prompt_tokens = "1",
			completion_tokens = "2", total_tokens = "3", est_cost_usd = "4", elapsed_ms = "5", failure_reason = 6 }
		w.engine.log_llm("ctx", nil, "", bad)
		helpers.assert_eq(w.entries[#w.entries], { type = "llm_generation", app = "Term", context = "ctx",
			predictions = {}, tag = "<llm_generated></llm_generated>" })
		w.engine.log_llm_failed("ctx", nil, bad)
		helpers.assert_eq(w.entries[#w.entries], { type = "llm_generation_failed", app = "Term",
			context = "ctx", predictions = {}, tag = "<llm_failed/>" })
	end)

	World.it("keeps why a generation failed", function(w)
		local extras = { backend = "b", model = "m", system_prompt = "s", user_prompt = "u",
			failure_reason = "timeout", elapsed_ms = 9 }
		w.wait(5)
		w.engine.log_llm_failed("ctx", "Mail", extras)
		local entry = w.entries[#w.entries]
		for key, value in pairs(extras) do helpers.assert_eq(entry[key], value, key) end
		helpers.assert_eq({ entry.app, w.state.last_flush_time }, { "Mail", w.now })
	end)

	World.it("keeps suggestions, dismissals and their counters", function(w)
		w.state.session_app_name = "Term"
		w.engine.log_hotstring_suggested("Mail", "t", "r", nil)
		w.engine.log_hotstring_dismissed("", "t2", "r2", nil)
		w.engine.log_llm_suggested(nil, "3")
		w.engine.log_llm_suggested("Mail", nil)
		w.engine.log_llm_dismissed("Mail", nil)
		local Family = require("metrics.engine.privacy.hotstring_family")
		helpers.assert_eq(w.entries[1], { type = "hotstring_suggested", app = "Mail", trigger = "t",
			replacement = "r", h_type = Family.of(nil) })
		helpers.assert_eq({ w.entries[2].type, w.entries[2].app, w.entries[2].trigger, w.entries[2].replacement },
			{ "hotstring_dismissed", "Term", "t2", "r2" })
		helpers.assert_eq(w.entries[3], { type = "llm_suggested", app = "Term", count = 3 })
		helpers.assert_eq(w.entries[4], { type = "llm_suggested", app = "Mail", count = 1 })
		helpers.assert_eq(w.entries[5], { type = "llm_dismissed", app = "Mail", all_predictions = {} })
		helpers.assert_eq(w.stats, { { "Mail", "hs_suggested" }, { "Term", "llm_suggested", 3 },
			{ "Mail", "llm_suggested", 1 } })
	end)

	World.it("names the shortcut's application", function(w)
		w.state.session_app_name = "Term"
		w.engine.log_shortcut("Cmd+A", "Mail")
		w.engine.log_shortcut("Cmd+B", nil)
		helpers.assert_eq(w.shortcuts, { { "Cmd+A", "Mail" }, { "Cmd+B", "Term" } })
	end)
end)

--- Events of the deferred synthetic row.
local function synthetic_row(w, ...)
	local log = package.loaded["metrics.engine.journal.log_manager"]
	local builders = {}
	log.defer_typing_builder = function(builder) builders[#builders + 1] = builder; return true end
	local accepted = w.engine.notify_synthetic(...)
	return accepted, builders[1] and builders[1]()
end

helpers.describe("writers: synthetic text", function()
	World.it("stores deletions then characters, tagged with the source", function(w)
		local accepted, row = synthetic_row(w, "é\n", "hotstring", 2.9)
		helpers.assert_eq(accepted, true)
		local tokens = {}
		for index, event in ipairs(row.buffer_events) do tokens[index] = event[1] end
		helpers.assert_eq(tokens, { "[BS]", "[BS]", "é", "[ENTER]" })
		helpers.assert_eq(row.buffer_events[1][3], { s = 1, st = "hotstring" })
		helpers.assert_eq(row.rich_chunks, { { type = "hotstring", text = "é" }, { type = "hotstring", text = "\n" } })
		helpers.assert_eq(row.buffer_text, "")
	end)

	World.it("redacts private text but not its deletions", function(w)
		local _, row = synthetic_row(w, "pw", "hotstring", 1, nil, nil, true)
		local tokens = {}
		for index, event in ipairs(row.buffer_events) do tokens[index] = event[1] end
		helpers.assert_eq(tokens, { "[BS]", "•", "•" })
		helpers.assert_eq(row.rich_chunks[1].text, "•")
	end)

	World.it("refuses a text or a delete count of the wrong type", function(w)
		helpers.assert_eq(w.engine.notify_synthetic(12, "llm", 0), false)
		helpers.assert_eq(w.engine.notify_synthetic("a", "llm", "1"), false)
		helpers.assert_eq(w.engine.get_live_stats().source, "none")
	end)

	World.it("queues no row for an empty action or a negative delete count", function(w)
		local accepted, row = synthetic_row(w, nil, "llm", -3)
		helpers.assert_eq({ accepted, row }, { true })
		helpers.assert_eq(w.engine.get_live_stats().source_holds, {})
	end)

	World.it("reports the source, its variant and when", function(w)
		synthetic_row(w, "ab", "hotstring", 0, "math")
		local stats = w.engine.get_live_stats()
		helpers.assert_eq({ stats.source, stats.source_variant, stats.source_time },
			{ "hotstring", "math", w.now / 1000 })
		synthetic_row(w, "ab", "llm", 0)
		helpers.assert_eq(w.engine.get_live_stats().source_variant, "llm")
	end)
end)

helpers.describe("writers: deferred accounting and refusals", function()
	World.it("moves the live character count by its net output, at its own time", function(w)
		for _ = 1, 3 do w.wait(100); w.type("a") end
		local at = w.now
		local log = package.loaded["metrics.engine.journal.log_manager"]
		local builder
		log.defer_typing_builder = function(deferred) builder = deferred; return true end
		w.engine.notify_synthetic("xy", "llm", 1)
		w.wait(50)
		w.type("b")
		builder()
		helpers.assert_eq(w.state.recent_typing_eff, { at - 200, at - 100, at, at, at + 50 })
		helpers.assert_eq(#w.state.recent_typing_phys, 4)
		helpers.assert_eq(w.state.typing_last_active, at + 50)
	end)

	World.it("leaves the live count of a later session alone", function(w)
		local log = package.loaded["metrics.engine.journal.log_manager"]
		local builder
		log.defer_typing_builder = function(deferred) builder = deferred; return true end
		w.engine.notify_synthetic("xy", "llm", 0)
		w.state.session_generation = w.state.session_generation + 1
		builder()
		helpers.assert_eq(w.state.recent_typing_eff, {})
	end)

	World.it("reports a refusal of the outbox", function(w)
		local log = package.loaded["metrics.engine.journal.log_manager"]
		log.defer_typing_builder = function() return false end
		log.defer_entry_builder = function() return false end
		helpers.assert_eq(w.engine.notify_synthetic("a", "llm", 0), false)
		helpers.assert_eq(w.engine.log_hotstring("t", "r", "g"), false)
		helpers.assert_eq(w.engine.log_llm_accepted("x"), false)
		log.defer_flush_buffer = function() return false end
		helpers.assert_eq(w.engine.notify_synthetic("a", "llm", 0), false)
		helpers.assert_eq(w.engine.log_hotstring("t", "r", "g"), false)
		helpers.assert_eq(w.engine.get_live_stats().source, "none")
	end)
end)

helpers.describe("writers: live WPM", function()
	World.it("reads zero with one character, then the shared formula, then idle", function(w)
		local Metrics = require("metrics.engine.metrics")
		local Timings = require("core.timing.engine.timings")
		w.type("a")
		helpers.assert_eq(w.engine.get_live_stats().wpm, 0)
		for _ = 1, 9 do w.wait(50); w.type("a") end
		local floor = Timings.ms("keystats", "wpm_min_duration_ms")
		local expected = math.floor(Metrics.compute_wpm_from_events(10, floor) + 0.5)
		local stats = w.engine.get_live_stats()
		helpers.assert_eq({ stats.wpm, stats.wpm_physical }, { expected, expected })
		w.wait(Timings.ms("keystats", "wpm_idle_reset_ms"))
		helpers.assert_true(w.engine.get_live_stats().wpm > 0, "still typing at the limit")
		w.wait(1)
		stats = w.engine.get_live_stats()
		helpers.assert_eq({ stats.wpm, stats.wpm_physical }, { 0, 0 })
		w.wait(Timings.ms("keystats", "wpm_window_ms"))
		w.engine.get_live_stats()
		helpers.assert_eq({ #w.state.recent_typing_eff, #w.state.recent_typing_phys }, { 0, 0 })
	end)
end)

-- MET-17: the live speed counts the text produced. The clock of this world stands
-- for hs.timer.absoluteTime, so the shared vectors replay at their own times.
helpers.describe("writers: the shared produced-text vectors (met-17)", function()
	local Json = require("core.text.engine.json")
	local handle = assert(io.open(helpers.shared("tests/corpus/metrics/live_wpm_produced_text_vectors.json"), "rb"))
	local corpus = assert(Json.decode(handle:read("a")))
	handle:close()

	helpers.it("holds cases to replay", function() helpers.assert_true(#corpus.cases > 0) end)

	for _, source in ipairs({ "hotstring", "llm" }) do
		for _, case in ipairs(corpus.cases) do
			World.it(source .. ": " .. case.id, function(w)
				package.loaded["metrics.engine.journal.log_manager"].defer_typing_builder = function(builder)
					builder()
					return true
				end
				local started = w.now
				local function at(time) w.wait(started + time - w.now) end
				for _, step in ipairs(case.steps) do
					at(step.at)
					if step.typed then
						for _ = 1, step.typed do w.type("a") end
					else
						helpers.assert_true(w.engine.notify_synthetic(string.rep("x", step.produced), source, step.deletes))
					end
				end
				at(case.read_at)
				helpers.assert_eq(#w.state.recent_typing_eff, case.count, "characters left")
				helpers.assert_eq(w.engine.get_live_stats().wpm, case.wpm, "live speed")
			end)
		end
	end
end)
