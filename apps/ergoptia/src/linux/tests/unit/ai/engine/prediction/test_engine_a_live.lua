--- tests/unit/ai/engine/prediction/test_engine_a_live.lua

--- ==============================================================================
--- MODULE: Live Mode Transitions And Requests
--- DESCRIPTION:
--- How live mode starts, refuses, stops and asks: its prompt, count, minimum and
--- debounce replace the menu's while it runs, a pause or the AI switch end it in
--- silence, and an unusable live.json keeps it off.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")

local WORD = "Bonjour à tous "
local EDITOR = { app_id = "kate" }
local ANSWER = "et à toutes"
local PREFERENCES = { ["llm.models.selected"] = "api", ["llm.trigger.debounce_ms"] = 300,
	["llm.trigger.instant_on_word_end"] = false, ["llm.profiles.num_predictions"] = 1,
	["llm.generation.min_words"] = 3 }
local BASE = { preferences = PREFERENCES }

--- The « live on » notice for a prompt's label.
local function on_notice(w, profile_id, count)
	local label = w.profile_settings.menu_label(w.profile_settings.resolve_id(profile_id), count)
	return (w.text("llm.live.on"):gsub("{1}", function() return label end))
end

--- Runs body with live.json reading as `text`.
local function with_live_file(text, body)
	local Writer = require("core.text.engine.toml_codec.writer")
	local real = Writer.read_classified
	Writer.read_classified = function(path, ...)
		if path:match("ai/data/live%.json$") then
			if text == nil then return "{}", "missing" end
			return text, "ok"
		end
		return real(path, ...)
	end
	local ok, err = pcall(body)
	Writer.read_classified = real
	if not ok then error(err, 0) end
end





-- =====================================
-- =====================================
-- ============ 1/ Starting ============
-- =====================================
-- =====================================

World.it("starts with a binding's prompt and count, and tells the user and the tray", BASE, function(w)
	helpers.assert_nil(w.engine.get_live())
	helpers.assert_eq(w.engine.toggle_live("basic|2"), true)
	helpers.assert_eq(w.engine.get_live(), { profile_id = "basic", num_predictions = 2 })
	helpers.assert_eq(w.notices, { on_notice(w, "basic", 2) })
	helpers.assert_eq(w.live_changes, { { profile_id = "basic", num_predictions = 2 } })
	w.assert_logged("info", "Live mode on from a binding (prompt basic, count 2).")
end)

World.it("starts from the menu with the menu's count", { preferences = PREFERENCES, world = { buffer = "" } }, function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true, "live mode needs no text yet")
	helpers.assert_eq(w.engine.get_live(), { profile_id = "basic" })
	helpers.assert_eq(w.notices, { on_notice(w, "basic", 1) })
	w.assert_logged("info", "Live mode on from the menu (prompt basic, count from the menu).")
	helpers.assert_eq(w.engine.set_live("basic"), true)
	helpers.assert_eq(#w.notices, 1, "the same choice changes nothing")
	helpers.assert_eq(w.engine.set_live("raw"), true)
	helpers.assert_eq(w.engine.get_live().profile_id, "raw")
end)

World.it("restarts from the menu when a binding had set its own count", BASE, function(w)
	w.engine.toggle_live("basic|2")
	helpers.assert_eq(w.engine.set_live("basic"), true)
	helpers.assert_eq(w.engine.get_live(), { profile_id = "basic" })
end)

World.it("remembers the language of a live translation", BASE, function(w)
	helpers.assert_eq(w.engine.toggle_live("translate|1|Klingon"), true)
	helpers.assert_eq(w.engine.get_live(), { profile_id = "translate", num_predictions = 1, translation_target = "Klingon" })
end)

World.it("withdraws the pending timer, the request and the offer it replaces", BASE, function(w)
	w.engine.on_char(" ", WORD, EDITOR)
	w.engine.set_live("basic")
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.engine.set_live(nil)
	w.engine.predict(WORD)
	w.engine.set_live("basic")
	helpers.assert_eq(w.cancels, { "api" })
	w.engine.set_live(nil)
	w.engine.predict(WORD)
	w.last().done(ANSWER)
	w.engine.set_live("basic")
	helpers.assert_eq(w.rows(), {})
end)

for reason, opts in pairs({ paused = { world = { paused = true } }, disabled = { disabled = true },
	backend_not_ready = { world = { model = false } } }) do
	World.it("refuses to start: " .. reason, opts, function(w)
		helpers.assert_eq(w.engine.toggle_live("basic"), false)
		helpers.assert_nil(w.engine.get_live())
		helpers.assert_eq(w.notices, { w.text("llm.manual_prediction." .. reason) })
		helpers.assert_eq(w.live_changes, {})
		w.assert_logged("info", "Live mode refused (" .. reason .. ").")
	end)
end

World.it("refuses an unknown prompt and an unreadable binding", BASE, function(w)
	helpers.assert_eq(w.engine.toggle_live("user_gone"), false)
	helpers.assert_eq(w.notices, { w.text("llm.prompt_prediction.unknown_prompt") })
	w.assert_logged("warn", "Live mode refused: the prompt 'user_gone' no longer exists.")
	helpers.assert_eq(w.engine.toggle_live(""), false)
	helpers.assert_eq(#w.notices, 1)
	helpers.assert_nil(w.engine.get_live())
	w.assert_logged("warn", "Live mode refused: invalid parameter '' (empty profile id).")
end)





-- =====================================
-- =====================================
-- ============ 2/ Stopping ============
-- =====================================
-- =====================================

World.it("stops at the second press, whatever the binding says", BASE, function(w)
	w.engine.toggle_live("basic")
	helpers.assert_eq(w.engine.toggle_live(nil), true)
	helpers.assert_nil(w.engine.get_live())
	helpers.assert_eq(w.notices[2], w.text("llm.live.off"))
	helpers.assert_eq(w.live_changes[2], "off")
	w.assert_logged("info", "Live mode off (toggled off; prompt basic).")
end)

World.it("stops from the menu, which may ask twice", BASE, function(w)
	helpers.assert_eq(w.engine.set_live(nil), true)
	helpers.assert_eq(w.notices, {})
	w.engine.set_live("basic")
	helpers.assert_eq(w.engine.set_live(nil), true)
	helpers.assert_nil(w.engine.get_live())
	helpers.assert_eq(w.notices[2], w.text("llm.live.off"))
	w.assert_logged("info", "Live mode off (menu; prompt basic).")
	helpers.assert_eq(w.engine.stop_live("again", true), false)
	helpers.assert_eq(#w.notices, 2)
end)

World.it("stops in silence at a pause, and warms the model up at the resume", BASE, function(w)
	w.engine.set_live("basic")
	local revision = w.engine.streaming_revision()
	helpers.assert_eq(w.engine.on_pause_change(true), true)
	helpers.assert_nil(w.engine.get_live())
	helpers.assert_eq(#w.notices, 1)
	helpers.assert_eq(w.live_changes[2], "off")
	helpers.assert_eq(w.warmups, {})
	helpers.assert_eq(w.engine.streaming_revision(), revision + 1)
	w.assert_logged("info", "Live mode off (Ergoptia paused; prompt basic).")
	w.engine.set_live("basic")
	helpers.assert_eq(w.engine.on_pause_change(false), true)
	helpers.assert_eq(w.warmups, { "resume" })
	helpers.assert_eq(w.engine.get_live().profile_id, "basic")
end)

World.it("reports a pause whose service did not stop", { world = { warmup_stops = false } }, function(w)
	helpers.assert_eq(w.engine.on_pause_change(true), false)
	helpers.assert_eq(w.engine.on_pause_change(false), true, "a resume stops nothing")
end)

World.it("withdraws its own offer when it stops, and the menu's it leaves", BASE, function(w)
	w.engine.set_live("basic")
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.08)
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER })
	w.engine.set_live(nil)
	helpers.assert_eq(w.rows(), {})
	w.engine.set_live("basic")
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.scheduler.activeCount(), 1)
	w.engine.trigger_now()
	w.last().done(ANSWER)
	w.engine.set_live(nil)
	helpers.assert_eq(w.rows(), { ANSWER }, "an offer the user asked for stays")
	helpers.assert_eq(w.scheduler.activeCount(), 0)
end)

World.it("ends whatever the notice surface and the tray do", { preferences = PREFERENCES,
	ports = { notify = false, on_live_change = function() error("no tray") end } }, function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	w.assert_logged("error", "No notice surface injected — the 'live on' notice is only logged.")
	w.assert_logged("warn", "Live mode observer failed: ")
	helpers.assert_eq(w.engine.set_live(nil), true)
	w.assert_logged("error", "No notice surface injected — the 'live off' notice is only logged.")
end)

World.it("needs no tray, and logs a notice that was not shown",
	{ preferences = PREFERENCES, ports = { on_live_change = false }, world = { notice_shown = false } }, function(w)
		helpers.assert_eq(w.engine.set_live("basic"), true)
		w.assert_logged("warn", "The 'live on' notice was not shown.")
		w.assert_logged("warn", "observer", 0)
	end)





-- ===================================
-- ===================================
-- ========= 3/ Its Requests =========
-- ===================================
-- ===================================

--- Types a word and lets live mode's debounce pass.
local function live_word(w)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.08)
end

World.it("asks with its own prompt, debounce, count and minimum", BASE, function(w)
	w.engine.toggle_live("basic|2")
	w.engine.on_char(" ", WORD, EDITOR)
	w.assert_logged("debug", "Live prediction scheduled in 80 ms.")
	w.scheduler.test.advance(0.08)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_contains(w.last().messages[1].content, "AT LEAST 0 words")
	w.last().done("oui")
	helpers.assert_eq(#w.chats, 2, "its own count")
	w.last().done(ANSWER)
	local context = w.offered[1].context
	helpers.assert_eq({ context.profile, context.live, context.app_id, context.automatic }, { "basic", true, "kate", false })
	w.engine.toggle_live("")
	w.engine.on_char(" ", WORD, EDITOR)
	w.assert_logged("debug", "Inactivity prediction scheduled in 300 ms.")
end)

World.it("asks with the menu's count when it has none", {
	preferences = { ["llm.models.selected"] = "api", ["llm.profiles.num_predictions"] = 2 },
}, function(w)
	w.engine.set_live("basic")
	live_word(w)
	w.last().done("oui bien sûr")
	helpers.assert_eq(#w.chats, 2)
end)

World.it("asks for one when no count can be read", BASE, function(w)
	w.profile_settings.get = function() end
	helpers.assert_eq(w.engine.set_live("basic"), true)
	helpers.assert_eq(w.notices, { on_notice(w, "basic", 1) })
	live_word(w)
	w.last().done("oui bien sûr")
	helpers.assert_eq(#w.chats, 1)
	w.engine.set_live(nil)
	w.engine.predict(WORD)
	w.last().done(ANSWER)
	helpers.assert_eq(#w.chats, 2)
end)

World.it("stops in silence when its prompt was deleted", BASE, function(w)
	w.engine.set_live("basic")
	w.profile_settings.resolve_id = function() end
	live_word(w)
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_nil(w.engine.get_live())
	helpers.assert_eq(#w.notices, 1)
	w.assert_logged("warn", "Live mode stopped: the prompt 'basic' no longer exists.")
	w.assert_logged("info", "Live mode off (prompt deleted; prompt basic).")
end)

for name, change in pairs({
	["paused"] = function(w) w.paused = true end,
	["switched off"] = function(w) w.engine.set_live(nil) end,
}) do
	World.it("sends nothing once " .. name .. " during the debounce", BASE, function(w)
		w.engine.set_live("basic")
		w.engine.on_char(" ", WORD, EDITOR)
		local timer = select(2, next(w.scheduler.pending))
		change(w)
		timer.fn()
		helpers.assert_eq(#w.chats, 0)
	end)
end

World.it("waits for any hotstring preview, even one shown beside the menu's predictions", {
	preferences = { ["llm.models.selected"] = "api", ["llm.trigger.while_hotstring_tooltip"] = "both",
		["llm.trigger.after_hotstring"] = false },
}, function(w)
	w.ports.hotstring_preview_showing = function() return w.preview end
	w.engine.init(w.ports)
	w.engine.set_live("basic")
	w.engine.on_char(" ", WORD, { hotstring_preview_visible = true })
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.assert_logged("debug", "Live prediction held for this keystroke: a hotstring preview is shown.")
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
	w.assert_logged("debug", "Live hotstring-expiry prediction scheduled in 0 ms.")
	w.preview = true
	w.scheduler.test.advance(0)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("debug", "Live prediction deferred: a hotstring tooltip is shown.")
	w.preview = false
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
	w.scheduler.test.advance(0)
	helpers.assert_eq(#w.chats, 1)
end)





-- ======================================
-- ======================================
-- ============ 4/ live.json ============
-- ======================================
-- ======================================

World.it("reads live.json, and says what is wrong with it", {}, function(w)
	helpers.assert_eq(w.engine.parse_live_config('{"debounce_ms": 80, "min_words": 0}'), { debounce_ms = 80, min_words = 0 })
	for _, broken in ipairs({ "{", '"text"' }) do
		local config, reason = w.engine.parse_live_config(broken)
		helpers.assert_nil(config)
		helpers.assert_eq(reason, "live.json is missing or not JSON")
	end
	helpers.assert_nil((w.engine.parse_live_config(nil)))
end)

for name, text in pairs({ ["missing"] = false, ["broken"] = "{" }) do
	World.it("does not start while live.json is " .. name .. ", and starts once it is repaired", BASE, function(w)
		with_live_file(text or nil, function() helpers.assert_eq(w.engine.set_live("basic"), false) end)
		helpers.assert_nil(w.engine.get_live())
		helpers.assert_eq(w.notices, {})
		w.assert_logged("error", "Live mode unavailable: live.json is missing or not JSON.")
		helpers.assert_eq(w.engine.set_live("basic"), true)
		with_live_file("{", function()
			w.engine.set_live(nil)
			helpers.assert_eq(w.engine.set_live("basic"), true, "the file is read once")
		end)
	end)
end
