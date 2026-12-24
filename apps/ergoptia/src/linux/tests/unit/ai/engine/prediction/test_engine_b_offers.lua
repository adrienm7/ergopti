--- tests/unit/ai/engine/prediction/test_engine_b_offers.lua

--- ==============================================================================
--- MODULE: Offers Of The Prediction Engine, From Translation To Acceptance
--- DESCRIPTION:
--- The real engine with every neighbour scripted: the text backend, the
--- translation files, the navigation chords, the selection reader and writer,
--- the focus, the tooltip and the timers. Covers the translation action, the
--- menu's test prediction, dismissal, acceptance, the tooltip's keys and the
--- inventory of the keys it may claim.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local PreferencesFixture = require("tests.support.ai.preferences_fixture")
local EvdevCodes = require("platform.input.evdev_codes")

local ENGINE = "ai.engine.prediction.engine"
local NAVIGATION = "ai.engine.settings.navigation_settings"
local RELOADED = {
	ENGINE, "ai.engine.settings.settings", "ai.engine.settings.trigger_settings", "ai.engine.settings.display_settings",
	"ai.engine.settings.profile_settings",
}
local FAKED = {
	"ai.engine.preferences", NAVIGATION, "core.logger.engine.shim", "core.i18n.engine.i18n",
	"ai.engine.settings.profiles", "ai.engine.api.api_ollama", "ai.engine.api.api_remote", "ai.engine.settings.api_entries",
	"ai.engine.agent.learning", "platform.focus.secure_field_detector", "ai.engine.local_servers.warmup",
	"ai.engine.prediction.vision_request", "ai.engine.prediction.translation", "ai.engine.prediction.test_prediction",
}

local TRANSLATE_CONFIG = { ui_value = "ui", tag = "OUT:", user_prefix = "IN: ", prompt = "Into {language}",
	prediction_prompt = "Live {language}", max_tokens = 321, max_language_bytes = 20 }
local NAMES = { locales = { de = { name = "Deutsch", flag = "D" }, fr = { name = "Français", flag = "F" } } }
local WORDS = { "est bien faite", "va très bien", "reste très simple" }

--- @return table owner A settled configuration owner.
local function settled_owner() return { pending = function() return false end } end

--- Runs body with a fresh engine over scripted neighbours.
--- @param opts table|nil { enabled?, prefs?, init? (extra or false init options) }
--- @param body function Receives the world.
local function with_engine(opts, body)
	opts = opts or {}
	local names = {}
	for _, list in ipairs({ RELOADED, FAKED }) do for _, name in ipairs(list) do names[#names + 1] = name end end
	local restore = helpers.keep_loaded(names)
	local world = { logs = {}, notices = {}, notify_result = true, focus = "win-1", buffer = "", paused = false,
		selection = "Hallo Welt", reads = {}, replaces = {}, applied = {}, outputs = {}, chats = {}, cancels = 0,
		cancel_result = true, hides = 0, moves = {}, active = 1, resets = {}, replaced = {}, dismissed = {},
		text_resets = {}, data = { config = TRANSLATE_CONFIG, names = NAMES }, model = "text-model", locale = "fr",
		learned = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			local ok, text = pcall(string.format, format, ...)
			world.logs[#world.logs + 1] = level .. ": " .. (ok and text or "UNFORMATTABLE " .. format)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get_locale = function() return world.locale end,
		get = function(key) return "<" .. key .. ">" end }
	local stored = { ["llm.models.selected"] = "ollama", ["llm.trigger.min_request_interval_ms"] = 0,
		["llm.trigger.debounce_ms"] = 100, ["llm.profiles.active"] = "basic", ["llm.profiles.auto_profile_for_model"] = false }
	for key, value in pairs(opts.prefs or {}) do stored[key] = value end
	package.loaded["ai.engine.preferences"] = PreferencesFixture.new({ initial = stored })
	world.chord = { validation = { "ctrl" }, navigation = { "alt" } }
	world.nav_current, world.nav_sealed = true, true
	package.loaded[NAVIGATION] = {
		get = function() return world.chord.validation end,
		get_navigation = function() return world.chord.navigation end,
		matches = function(mods) return type(mods) == "table" and mods.ctrl == true end,
		matches_navigation = function(mods) return type(mods) == "table" and mods.alt == true end,
		capture_collision_configuration = function()
			if world.frame_fails then error("no frame") end
			if world.frame ~= nil then return world.frame end
			return { validation = world.chord.validation, navigation = world.chord.navigation, enabled = opts.enabled ~= false,
				path = "/config.toml", content = "text", status = "ok",
				current = function() return world.nav_current end, sealed = function() return world.nav_sealed end }
		end,
	}
	package.loaded["ai.engine.settings.profiles"] = {
		init = function() return true end, is_enabled = function() return opts.enabled ~= false end,
		get_current_model = function() return world.model end, get_base_url = function() return "http://ollama" end,
		disable = function() return true end,
		cancel_model_inventory = function() return true end, model_inventory_pending = function() return false end,
	}
	package.loaded["ai.engine.api.api_ollama"] = {
		chat = function(target, model, messages, request, on_chunk, on_done)
			world.chats[#world.chats + 1] = { target = target, model = model, messages = messages, opts = request,
				on_chunk = on_chunk, on_done = on_done }
			if world.on_chat then return world.on_chat(on_done) end
		end,
		cancel = function()
			world.cancels = world.cancels + 1
			if world.on_cancel then world.on_cancel() end
			return world.cancel_result
		end,
	}
	package.loaded["ai.engine.api.api_remote"] = { cancel = function() return true end }
	package.loaded["ai.engine.settings.api_entries"] = { active = function() return nil end }
	package.loaded["ai.engine.agent.learning"] = { record = function(...) world.learned[#world.learned + 1] = { ... } end }
	package.loaded["platform.focus.secure_field_detector"] = {
		isSecureField = function() return world.secure == true end,
		isSecureApp = function() return false end, isUrlBar = function() return false end,
	}
	package.loaded["ai.engine.local_servers.warmup"] = { schedule = function() end, stop = function() return true end }
	package.loaded["ai.engine.prediction.vision_request"] = { cancel = function() return true end }
	package.loaded["ai.engine.prediction.translation"] = { data = function() return world.data end,
		is_valid = function() return world.data ~= nil end }
	package.loaded["ai.engine.prediction.test_prediction"] = nil
	for _, name in ipairs(RELOADED) do package.loaded[name] = nil end
	local scheduler = Fakes.timer_scheduler()
	world.scheduler = scheduler
	world.overlay = {
		show = function(candidates, meta)
			world.shown, world.meta = { candidates = candidates, meta = meta }, meta
			return true
		end,
		hide = function() world.hides = world.hides + 1; world.shown = nil; return true end,
		is_showing = function() return world.shown ~= nil end,
		move = function(delta) world.moves[#world.moves + 1] = delta; return true end,
		active_index = function() return world.active end,
	}
	local options = {
		scheduler = scheduler, clock_ms = function() return scheduler.now * 1000 end,
		is_paused = function()
			if world.on_pause_check then world.on_pause_check() end
			return world.paused
		end,
		engine = {
			reset = function(...) world.resets[#world.resets + 1] = { ... } end,
			reset_after_text = function(_, ...) world.text_resets[#world.text_resets + 1] = { ... } end,
		},
		context = { text = function() return world.buffer end,
			replaced = function(_, deletes, text) world.replaced[#world.replaced + 1] = { deletes, text } end },
		notify = function(text) world.notices[#world.notices + 1] = text; return world.notify_result end,
		focus_id = function() if world.on_focus then world.on_focus() end return world.focus end,
		read_selection = function(focus, authorized, callback)
			world.reads[#world.reads + 1] = { focus = focus, authorized = authorized, callback = callback }
			if world.on_read then world.on_read() end
			if not world.defer_read then callback(world.read_ok ~= false, world.selection, world.read_err, "receipt") end
			return world.read_result ~= false
		end,
		replace_selection = function(text, receipt, authorized, callback)
			world.replaces[#world.replaces + 1] = { text = text, receipt = receipt, authorized = authorized, callback = callback }
			if world.on_replace then return world.on_replace(callback) end
			callback(true)
			return true
		end,
		apply_prediction = function(candidate, context, current)
			world.applied[#world.applied + 1] = { candidate = candidate, context = context, current = current }
			if world.on_apply then return world.on_apply(candidate) end
			return true
		end,
		on_output = function(text, context)
			world.outputs[#world.outputs + 1] = { text = text, context = context, acceptance = context.acceptance }
			if world.on_output then world.on_output() end
		end,
		on_dismiss = function(_, shown) world.dismissed[#world.dismissed + 1] = table.concat(shown, "|") end,
		overlay = world.overlay,
		privacy_guard = function() if world.on_guard then world.on_guard() end return world.private == true end,
	}
	for key, value in pairs(opts.init or {}) do options[key] = value or nil end
	world.options = options
	world.engine = require(ENGINE)
	world.engine.init(options)

	--- Whether one log line contains every given text.
	function world.logged(...)
		for _, line in ipairs(world.logs) do
			local found = true
			for _, text in ipairs({ ... }) do if not line:find(text, 1, true) then found = false end end
			if found then return true end
		end
		return false
	end

	--- The texts on offer.
	function world.offered()
		local texts = {}
		for index, candidate in ipairs(world.engine.get_suggestions()) do texts[index] = candidate.to_type end
		return table.concat(texts, "|")
	end

	--- Offers predictions after the text "Bonjour //".
	function world.offer(count, live)
		local index = 0
		world.on_chat = function(on_done) index = index + 1; on_done(" " .. WORDS[index]); return true end
		world.engine.predict("Bonjour //", { app_id = "editor", input_chars = 2 }, { num_predictions = count, live = live })
		for _ = 1, 20 do
			if #world.engine.get_suggestions() < count then scheduler.test.advance(0.5) end
		end
		world.on_chat = nil
		helpers.assert_eq(#world.engine.get_suggestions(), count, "the fixture's offer")
	end

	--- Offers the translation of the selection.
	function world.offer_translation()
		helpers.assert_eq(world.engine.translate_selection("de"), true)
		world.chats[#world.chats].on_done("OUT: Übersetzt")
		helpers.assert_eq(world.offered(), "Übersetzt")
	end

	local ok, err = pcall(body, world)
	restore()
	if not ok then error(err, 0) end
end

--- The events that end every request's authority.
local CLOSINGS = {
	function(world) world.engine.acquire_configuration(settled_owner()) end,
	function(world) world.engine.shutdown_runtime() end,
}





-- ======================================================
-- ======================================================
-- =================== 1/ Translation ===================
-- ======================================================
-- ======================================================

helpers.describe("engine offers: asking for a translation", function()
	helpers.it("sends the selection to the text backend and offers its replacement", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.translate_selection("de"), true)
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_eq(world.reads[1].focus, "win-1")
			local chat = world.chats[1]
			helpers.assert_eq(chat.target, "http://ollama")
			helpers.assert_eq(chat.model, "text-model")
			helpers.assert_eq(#chat.messages, 2)
			helpers.assert_eq(chat.messages[1].role, "system")
			helpers.assert_eq(chat.messages[1].content, "Into Deutsch")
			helpers.assert_eq(chat.messages[2].role, "user")
			helpers.assert_eq(chat.messages[2].content, "IN: Hallo Welt")
			helpers.assert_eq(chat.opts.max_tokens, 321)
			helpers.assert_eq(chat.opts.verify_local_model, false)
			helpers.assert_eq(type(chat.opts.runtime_response), "table")
			helpers.assert_eq(world.shown.meta.profile, "<sg_actions.llm_translate_selection>")
			helpers.assert_eq(world.shown.meta.model, "text-model")
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(world.engine.is_predicting(), true)
			helpers.assert_true(world.logged("Sending translation", "target=de"))
			chat.on_done("OUT: Übersetzt")
			local candidate = world.engine.get_suggestions()[1]
			helpers.assert_eq(candidate.to_type, "Übersetzt")
			helpers.assert_eq(candidate.deletes, 0)
			helpers.assert_eq(candidate.replaces_selection, true)
			helpers.assert_eq(world.shown.meta.loading, false)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 0, "a finished request is not cancelled")
		end)
	end)

	helpers.it("the interface language names its own locale", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("ui")
			helpers.assert_eq(world.chats[1].messages[1].content, "Into Français")
			helpers.assert_true(world.logged("Sending translation", "target=fr"))
			world.locale = "xx"
			helpers.assert_eq(world.engine.translate_selection("ui"), false)
			helpers.assert_true(world.logged("error: Translation refused: the locale 'xx' has no native name."))
			helpers.assert_eq(#world.chats, 1)
		end)
	end)

	helpers.it("each refusal reads no selection and shows its own notice, or none", function()
		local cases = {
			{ change = function(world) world.paused = true end, notice = "llm.manual_prediction.paused", reason = "paused" },
			{ opts = { enabled = false }, notice = "llm.manual_prediction.disabled", reason = "disabled" },
			{ change = function(world) world.model = nil end, notice = "llm.manual_prediction.backend_not_ready",
				reason = "backend_not_ready" },
			{ change = function(world) world.data = nil end },
			{ change = function(world) world.secure = true end, notice = "llm.text_target_unavailable",
				reason = "text_target_unavailable" },
			{ change = function(world) world.focus = "" end, notice = "llm.text_target_unavailable",
				reason = "text_target_unavailable" },
			{ value = "a|b" }, { value = "" },
			{ opts = { init = { read_selection = false } } }, { opts = { init = { replace_selection = false } } },
		}
		for index, case in ipairs(cases) do
			with_engine(case.opts, function(world)
				world.notify_result = false
				if case.change then case.change(world) end
				helpers.assert_eq(world.engine.translate_selection(case.value or "de"), false, "case " .. index)
				helpers.assert_eq(#world.reads + #world.chats, 0, "case " .. index)
				helpers.assert_eq(world.notices[1], case.notice and "<" .. case.notice .. ">" or nil, "case " .. index)
				helpers.assert_eq(#world.notices, case.notice and 1 or 0, "case " .. index)
				if case.reason then helpers.assert_true(world.logged("The '" .. case.reason .. "' refusal notice")) end
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				helpers.assert_eq(world.engine.translate_selection("de"), false, "closing " .. index)
				helpers.assert_eq(#world.reads + #world.notices, 0)
				helpers.assert_eq(world.logged("Translation refused"), false)
			end)
		end
	end)

	helpers.it("an empty selection is told, a failed read is only logged", function()
		local cases = {
			{ selection = " \t", told = true }, { told = true }, { selection = 5, told = true },
			{ read_ok = false, read_err = "no_selection", told = true },
			{ read_ok = false, read_err = "timeout", selection = "text" },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.notify_result = false
				world.selection, world.read_ok, world.read_err = case.selection, case.read_ok, case.read_err
				helpers.assert_eq(world.engine.translate_selection("de"), false, "case " .. index)
				helpers.assert_eq(#world.chats, 0)
				helpers.assert_eq(world.notices[1], case.told and "<llm.translate.no_selection>" or nil, "case " .. index)
				helpers.assert_eq(world.logged("The 'no_selection' refusal notice"), case.told == true)
				helpers.assert_eq(world.logged("warn: Translation ignored", "(timeout)"), not case.told)
			end)
		end
	end)

	helpers.it("a selection still being read is accepted, a reader that refuses is not", function()
		with_engine(nil, function(world)
			world.defer_read = true
			helpers.assert_eq(world.engine.translate_selection("de"), true)
			helpers.assert_eq(world.reads[1].authorized(), true)
			world.reads[1].callback(true, "Hallo", nil, "receipt")
			helpers.assert_eq(#world.chats, 1)
			world.read_result = false
			helpers.assert_eq(world.engine.translate_selection("de"), false)
		end)
	end)

	helpers.it("typing or another field while the selection is read refuses the action", function()
		for index, change in ipairs({ function(world) world.engine.withdraw() end, function(world) world.focus = "win-2" end }) do
			with_engine(nil, function(world)
				world.on_read = function() change(world) end
				helpers.assert_eq(world.engine.translate_selection("de"), false, "case " .. index)
				helpers.assert_eq(#world.chats, 0)
			end)
		end
	end)

	helpers.it("an excluded application is refused silently, before its selection is read", function()
		for app, refused in pairs({ banned = true, editor = false }) do
			with_engine({ prefs = { ["llm.trigger.disabled_apps"] = { "banned" } }, init = {
				privacy_context = function() return { app_id = app, title = "t", native_identity = "n" } end,
			} }, function(world)
				helpers.assert_eq(world.engine.translate_selection("de"), not refused, app)
				helpers.assert_eq(#world.reads, refused and 0 or 1)
				helpers.assert_eq(#world.notices, 0)
			end)
		end
	end)

	helpers.it("a repeated shortcut supersedes its own request, and only a repeated one", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			helpers.assert_eq(world.logged("pressed again"), false)
			world.engine.translate_selection("fr")
			helpers.assert_true(world.logged("Shortcut 'llm_translate_selection' pressed again"))
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("a request that lost its authority while its field was read is never sent", function()
		for index, close in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.dismiss() end }) do
			with_engine(nil, function(world)
				world.on_guard = function()
					if #world.reads == 0 then return end
					-- The next read of the focus is the request's own
					world.on_focus = function() world.on_focus = nil; close(world) end
				end
				world.engine.translate_selection("de")
				helpers.assert_eq(#world.chats, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("a selection read in another field or for a superseded action goes nowhere", function()
		with_engine(nil, function(world)
			world.notify_result, world.defer_read = false, true
			world.engine.translate_selection("de")
			world.focus = "win-2"
			world.reads[1].callback(true, "Hallo")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_eq(world.notices[1], "<llm.text_target_unavailable>")
			helpers.assert_true(world.logged("The 'text_target_unavailable' refusal notice"))
			world.focus = "win-1"
			world.engine.translate_selection("de")
			world.engine.withdraw()
			helpers.assert_eq(world.reads[2].authorized(), false)
			world.reads[2].callback(true, "Hallo")
			world.reads[2].callback(true, "")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_eq(#world.notices, 1, "a superseded read tells nothing")
		end)
	end)

	helpers.it("a backend lost while the selection was read is told", function()
		with_engine(nil, function(world)
			world.notify_result, world.defer_read = false, true
			world.engine.translate_selection("de")
			world.model = nil
			world.reads[1].callback(true, "Hallo")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_eq(world.notices[1], "<llm.manual_prediction.backend_not_ready>")
			helpers.assert_true(world.logged("The 'backend_not_ready' refusal notice"))
			world.defer_read = false
			world.on_focus = function() if #world.reads > 1 then world.model = nil end end
			world.model = "text-model"
			helpers.assert_eq(world.engine.translate_selection("de"), false)
			helpers.assert_eq(#world.notices, 2)
		end)
	end)

	helpers.it("a request withdraws the screen reading and the tone step in flight", function()
		with_engine(nil, function(world)
			local reasons = {}
			world.engine.drop_vision = function(reason) reasons[#reasons + 1] = "vision:" .. reason end
			world.engine.drop_tone = function(reason) reasons[#reasons + 1] = "tone:" .. reason end
			world.engine.translate_selection("de")
			helpers.assert_eq(table.concat(reasons, "|"), "vision:superseded|tone:superseded")
		end)
	end)

	helpers.it("a field that changed before the request leaves drops it", function()
		with_engine(nil, function(world)
			local reads = 0
			world.on_guard = function() reads = reads + 1; if #world.reads == 1 then world.focus = "win-2" end end
			world.engine.translate_selection("de")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_nil(world.shown, "the loading tooltip goes")
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_true(world.logged("Translation request dropped"))
		end)
		with_engine(nil, function(world)
			world.on_guard = function() world.private = #world.reads == 1 end
			world.engine.translate_selection("de")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_true(world.logged("info: Translation dropped: global text privacy"))
		end)
	end)

	helpers.it("a refused dispatch closes the loading offer, unless it was already answered", function()
		with_engine(nil, function(world)
			world.on_chat = function() return false end
			world.engine.translate_selection("de")
			helpers.assert_nil(world.shown)
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_true(world.logged("Translation could not be dispatched"))
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 0, "nothing was sent, nothing is cancelled")
			helpers.assert_eq(world.meta.loading, false)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner), "no request is left in flight")
		end)
		with_engine(nil, function(world)
			world.on_chat = function(on_done) on_done("OUT: Schon da"); return false end
			world.engine.translate_selection("de")
			helpers.assert_eq(world.offered(), "Schon da")
			helpers.assert_eq(world.logged("could not be dispatched"), false)
		end)
		with_engine(nil, function(world)
			world.on_chat = function() return nil end
			world.engine.translate_selection("de")
			helpers.assert_eq(world.engine.is_predicting(), true, "only a refusal closes it")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				world.on_chat = function() close(world); return false end
				world.engine.translate_selection("de")
				helpers.assert_eq(world.logged("could not be dispatched"), false, "closing " .. index)
			end)
		end
		with_engine(nil, function(world)
			world.on_chat = function()
				world.on_chat = nil
				world.engine.translate_selection("fr")
				return false
			end
			world.engine.translate_selection("de")
			helpers.assert_eq(world.engine.is_predicting(), true, "the newer request keeps its offer")
			helpers.assert_eq(world.shown.meta.loading, true)
		end)
	end)
end)

helpers.describe("engine offers: the answer of a translation", function()
	helpers.it("a failure or an answer without its block is told", function()
		for index, answer in ipairs({ { nil, "HTTP 503: secret" }, { "no tag" }, { nil }, { "OUT: " } }) do
			with_engine(nil, function(world)
				world.notify_result = false
				world.engine.translate_selection("de")
				world.chats[1].on_done(answer[1], answer[2])
				helpers.assert_eq(#world.notices, 1, "case " .. index)
				helpers.assert_eq(world.notices[1], "<llm.translate.failed>")
				helpers.assert_true(world.logged("The 'failed' refusal notice"))
				helpers.assert_nil(world.shown)
				helpers.assert_eq(#world.engine.get_suggestions(), 0)
				helpers.assert_eq(world.logged("Translation on offer"), false)
				helpers.assert_eq(world.logged("no OUT: block"), answer[2] == nil)
			end)
		end
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.chats[1].on_done("no tag")
			helpers.assert_true(world.logged("no OUT: block (6 chars)"))
			world.engine.translate_selection("de")
			world.chats[2].on_done(nil)
			helpers.assert_true(world.logged("no OUT: block (0 chars)"))
		end)
	end)

	helpers.it("a model's thinking is not part of the translation", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.chats[1].on_done("<think>OUT: Entwurf</think>OUT: Fertig")
			helpers.assert_eq(world.offered(), "Fertig")
		end)
	end)

	helpers.it("a pause or the AI switched off while it ran drops the answer silently", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.paused = true
			world.chats[1].on_done("OUT: Übersetzt")
			helpers.assert_nil(world.shown)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_true(world.logged("Translation dropped: the AI was paused"))
			helpers.assert_eq(world.logged("Translation on offer"), false)
		end)
	end)

	helpers.it("a field that changed, or a private one, drops it and withdraws the offer", function()
		for index, change in ipairs({
			function(world) world.focus = "win-2" end, function(world) world.focus = "" end,
			function(world) world.private = true end,
		}) do
			with_engine(nil, function(world)
				world.engine.translate_selection("de")
				change(world)
				world.chats[1].on_done("OUT: Übersetzt")
				helpers.assert_nil(world.shown, "case " .. index)
				helpers.assert_eq(world.engine.has_suggestions(), false)
				helpers.assert_eq(world.engine.is_predicting(), false)
				helpers.assert_eq(#world.notices, 0)
				helpers.assert_eq(world.cancels, 0, "its own answered request is not cancelled")
				helpers.assert_eq(world.logged("Translation on offer"), false)
			end)
		end
	end)

	helpers.it("a superseded or closed request changes nothing", function()
		for index, close in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.dismiss() end }) do
			with_engine(nil, function(world)
				world.engine.translate_selection("de")
				close(world)
				local shown, hides = world.shown, world.hides
				world.chats[1].on_done("OUT: Übersetzt")
				world.chats[1].on_done(nil, "late")
				helpers.assert_eq(#world.engine.get_suggestions() + #world.notices, 0, "case " .. index)
				helpers.assert_eq(world.shown, shown)
				helpers.assert_eq(world.hides, hides)
				helpers.assert_eq(world.logged("Translation ignored"), index == 3)
			end)
		end
	end)

	helpers.it("a request that replaced it while privacy was checked keeps its tooltip", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.on_guard = function()
				world.on_guard = nil
				world.engine.translate_selection("fr")
				world.private = true
			end
			world.chats[1].on_done("OUT: Übersetzt")
			helpers.assert_eq(world.engine.is_predicting(), true)
			helpers.assert_eq(world.shown.meta.loading, true)
		end)
	end)

	helpers.it("authority lost while the field is checked again changes nothing more", function()
		for _, port in ipairs({ "on_guard", "on_focus" }) do
			for index, close in ipairs(CLOSINGS) do
				with_engine(nil, function(world)
					world.engine.translate_selection("de")
					world[port] = function()
						world[port] = nil
						close(world)
						world.focus, world.private = "win-2", port == "on_guard"
					end
					local hides = world.hides
					world.chats[1].on_done("OUT: Übersetzt")
					helpers.assert_eq(#world.engine.get_suggestions(), 0, port .. index)
					helpers.assert_eq(world.hides, hides, port .. index)
					helpers.assert_eq(world.logged("the active text field changed"), false)
				end)
			end
		end
	end)
end)





-- ==================================================
-- ==================================================
-- =============== 2/ The menu's test ===============
-- ==================================================
-- ==================================================

helpers.describe("engine offers: the menu's test prediction", function()
	helpers.it("sends one hot, unstreamed request and hands back the answer without its thinking", function()
		with_engine({ prefs = { ["llm.generation.max_words"] = 7, ["llm.generation.min_words"] = 3 } }, function(world)
			local answers, failures = {}, {}
			local Bridge = require("ai.engine.bridge")
			world.engine._send_test_prediction("Exemple", function(text) answers[#answers + 1] = text end,
				function(reason) failures[#failures + 1] = reason end)
			local chat = world.chats[1]
			helpers.assert_eq(chat.target, "http://ollama")
			helpers.assert_eq(chat.model, "text-model")
			helpers.assert_eq(chat.opts.temperature, Bridge.TEST_PREDICTION_TEMPERATURE)
			helpers.assert_eq(chat.opts.stream, false)
			helpers.assert_eq(chat.opts.verify_local_model, false)
			helpers.assert_eq(type(chat.opts.runtime_response), "table")
			local system = chat.messages[1].content
			helpers.assert_contains(chat.messages[#chat.messages].content, "Exemple")
			helpers.assert_eq(system:find("{", 1, true), nil, "every placeholder is filled")
			chat.on_done("<think>hmm</think>Bien")
			chat.on_done(nil)
			helpers.assert_eq(table.concat(answers, "|"), "Bien|")
			chat.on_done("text", "HTTP 500")
			helpers.assert_eq(#answers, 2, "a failure hands back no text")
			helpers.assert_eq(failures[1], "HTTP 500")
		end)
	end)

	helpers.it("asks for one prediction at the test's temperature, with the user's own limits", function()
		with_engine({ prefs = { ["llm.generation.max_words"] = 7, ["llm.generation.min_words"] = 3,
			["llm.generation.context_length"] = 450 } }, function(world)
			local Builder = require("ai.engine.prediction.prompt_builder_core")
			local Selector = require("ai.engine.settings.profile_selector")
			local build, resolve = Builder.build_params, Selector.resolve_system_prompt
			local sample, given, count
			Builder.build_params = function(text, options) sample, given = text, options; return build(text, options) end
			Selector.resolve_system_prompt = function(profile, values) count = values.n; return resolve(profile, values) end
			local ok, err = pcall(world.engine._send_test_prediction, "Exemple", function() end, function() end)
			Builder.build_params, Selector.resolve_system_prompt = build, resolve
			helpers.assert_eq(ok, true, tostring(err))
			helpers.assert_eq(sample, "Exemple")
			helpers.assert_eq(given.num_predictions, 1)
			helpers.assert_eq(count, 1)
			helpers.assert_eq(given.temperature, require("ai.engine.bridge").TEST_PREDICTION_TEMPERATURE)
			helpers.assert_eq(given.auto_raise_temp, false)
			helpers.assert_eq(given.max_words, 7)
			helpers.assert_eq(given.min_words, 3)
			helpers.assert_eq(given.language, "fr")
			helpers.assert_eq(given.context_window_chars, 450)
			helpers.assert_eq(world.chats[1].opts.max_tokens, build("Exemple", given).max_tokens)
		end)
	end)

	helpers.it("raises, sending nothing, without a backend or a profile", function()
		with_engine(nil, function(world)
			world.model = nil
			local ok, err = pcall(world.engine._send_test_prediction, "Exemple")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "the backend is not ready")
			world.model = "text-model"
			local Profiles = require("ai.engine.settings.profile_settings")
			local resolve = Profiles.resolve
			local asked
			Profiles.resolve = function(model) asked = model; return nil end
			ok, err = pcall(world.engine._send_test_prediction, "Exemple")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "the prediction profile catalogue is unavailable")
			helpers.assert_eq(asked, "text-model")
			Profiles.resolve = function() return { id = "broken" } end
			ok, err = pcall(world.engine._send_test_prediction, "Exemple")
			Profiles.resolve = resolve
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "the active prompt has no usable system prompt")
			helpers.assert_eq(#world.chats, 0)
		end)
	end)

	helpers.it("builds its owner once, over the engine's own ports", function()
		with_engine(nil, function(world)
			local ports, runs, built = nil, 0, 0
			package.loaded["ai.engine.prediction.test_prediction"] = { new = function(given)
				ports, built = given, built + 1
				return { run = function() runs = runs + 1; return "sent" end }
			end }
			helpers.assert_eq(world.engine.test_prediction(), "sent")
			helpers.assert_eq(world.engine.test_prediction(), "sent")
			helpers.assert_eq(built, 1)
			helpers.assert_eq(runs, 2)
			helpers.assert_eq(ports.text("some.key"), "<some.key>")
			helpers.assert_eq(ports.send, world.engine._send_test_prediction)
			world.scheduler.now = 3
			helpers.assert_eq(ports.now_ms(), 3000)
			helpers.assert_nil(ports.refusal(), "an empty typing buffer refuses nothing")
			world.paused = true
			helpers.assert_eq(ports.refusal(), "llm.manual_prediction.paused")
			helpers.assert_eq(ports.may_publish(), false)
			world.paused = false
			helpers.assert_eq(ports.may_publish(), true)
			world.model = nil
			helpers.assert_eq(ports.refusal(), "llm.manual_prediction.backend_not_ready")
			world.model = "text-model"
			local resolve = world.engine.resolve_backend
			world.engine.resolve_backend = function() return nil end
			helpers.assert_eq(ports.refusal(), "llm.manual_prediction.backend_not_ready")
			world.engine.resolve_backend = resolve
			ports.show("text")
			helpers.assert_eq(world.notices[1], "text")
			helpers.assert_eq(world.logged("A test prediction notice was not shown."), false)
			world.notify_result = false
			ports.show("text")
			helpers.assert_true(world.logged("warn: A test prediction notice was not shown."))
			ports.info("info %d", 4)
			helpers.assert_true(world.logged("info: info 4"))
			ports.warn("test %d: %s", 5, "HTTP 401: key")
			helpers.assert_true(world.logged("warn: test 5: HTTP 401"))
			helpers.assert_eq(world.logged("key"), false)
			for _, close in ipairs(CLOSINGS) do
				with_engine(nil, function(other)
					package.loaded["ai.engine.prediction.test_prediction"] = { new = function(given)
						return { run = function() return given.may_publish() end }
					end }
					helpers.assert_eq(other.engine.test_prediction(), true)
					close(other)
					helpers.assert_eq(other.engine.test_prediction(), false, "nothing is shown once closed")
				end)
			end
		end)
		with_engine({ enabled = false, init = { notify = false } }, function(world)
			local ports
			package.loaded["ai.engine.prediction.test_prediction"] = { new = function(given)
				ports = given
				return { run = function() return given.may_publish() end }
			end }
			helpers.assert_eq(world.engine.test_prediction(), false, "the AI is off")
			ports.show("text")
			helpers.assert_true(world.logged("error: No notice surface injected: the test prediction is only logged."))
			helpers.assert_eq(world.logged("was not shown"), false)
		end)
	end)
end)





-- ========================================================
-- ========================================================
-- ===================== 3/ Dismissal =====================
-- ========================================================
-- ========================================================

helpers.describe("engine offers: withdrawing and dismissing", function()
	helpers.it("a dismissal hides the offer and cancels the request in flight only", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			local hides = world.hides
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 1)
			helpers.assert_eq(world.hides, hides + 1)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 1)
			world.cancel_result = false
			world.engine.translate_selection("de")
			world.engine.dismiss()
			helpers.assert_true(world.logged("error: Dismissed prediction transport", "termination refused"))
			world.on_cancel = function() error("broken pipe") end
			world.engine.translate_selection("de")
			world.engine.dismiss()
			helpers.assert_true(world.logged("error: Dismissed prediction transport", "broken pipe"))
		end)
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.engine.dismiss()
			helpers.assert_eq(world.logged("Dismissed prediction transport"), false)
		end)
	end)

	helpers.it("a request the cancellation itself started keeps its tooltip", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.on_cancel = function()
				world.on_cancel = nil
				world.engine.translate_selection("fr")
			end
			world.engine.dismiss()
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(world.engine.is_predicting(), true)
		end)
	end)

	helpers.it("a dismissed offer is reported to the metrics, and teaches the agent nothing", function()
		with_engine(nil, function(world)
			world.offer(2)
			world.engine.dismiss()
			helpers.assert_eq(world.dismissed[1], WORDS[1] .. "|" .. WORDS[2])
			helpers.assert_eq(#world.dismissed, 1)
			helpers.assert_eq(#world.learned, 0)
		end)
	end)

	helpers.it("withdrawing drops every kind of work with its cause, and the pending trigger", function()
		with_engine(nil, function(world)
			local reasons = {}
			world.buffer = "Bonjour "
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			for _, name in ipairs({ "tone", "vision", "agent_triage" }) do
				world.engine["drop_" .. name] = function(reason) reasons[#reasons + 1] = name .. ":" .. reason end
			end
			world.engine.withdraw()
			helpers.assert_eq(table.concat(reasons, "|"), "tone:withdrawn|vision:withdrawn|agent_triage:withdrawn")
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.engine.is_predicting(), false)
		end)
	end)

	helpers.it("withdrawing and cancelling both take the offer off the screen", function()
		for _, name in ipairs({ "withdraw", "cancel" }) do
			with_engine(nil, function(world)
				world.offer(1)
				world.engine[name]()
				helpers.assert_eq(world.engine.has_suggestions(), false, name)
				helpers.assert_nil(world.shown)
			end)
		end
	end)

	helpers.it("an emptied text forgets its field, a kept one keeps it", function()
		for _, kept in ipairs({ true, false }) do
			with_engine(nil, function(world)
				world.engine.on_char("a", "a", { focus = "win-1" })
				world.buffer = kept and "a" or ""
				world.engine.withdraw()
				world.focus = "win-2"
				world.engine.predict("Bonjour ", nil, { num_predictions = 1 })
				helpers.assert_eq(#world.chats, kept and 0 or 1, tostring(kept))
			end)
		end
	end)

	helpers.it("cancelling resets the typing buffer, forgets its field and moves the revision", function()
		with_engine(nil, function(world)
			world.engine.on_char("a", "a", { focus = "win-1" })
			world.buffer = "a"
			local revision = world.engine.streaming_revision()
			world.engine.cancel()
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(#world.resets, 1)
			world.focus = "win-2"
			world.engine.predict("Bonjour ", nil, { num_predictions = 1 })
			helpers.assert_eq(#world.chats, 1, "the new field is read afresh")
		end)
		with_engine({ init = { engine = {} } }, function(world)
			world.engine.cancel()
			helpers.assert_eq(world.engine.is_predicting(), false)
		end)
		with_engine({ init = { engine = false } }, function(world)
			local revision = world.engine.streaming_revision()
			world.engine.cancel()
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
		end)
	end)

	helpers.it("a configuration change refuses to withdraw, cancel or dismiss", function()
		with_engine(nil, function(world)
			world.offer(1)
			world.engine.acquire_configuration(settled_owner())
			local revision = world.engine.streaming_revision()
			helpers.assert_eq(world.engine.withdraw(), false)
			helpers.assert_eq(world.engine.cancel(), false)
			helpers.assert_eq(world.engine.dismiss(), false)
			helpers.assert_eq(world.offered(), WORDS[1])
			helpers.assert_eq(world.engine.streaming_revision(), revision)
			helpers.assert_eq(#world.resets, 0)
		end)
	end)

	helpers.it("user activity cancels each kind of pending work, and costs nothing when idle", function()
		with_engine(nil, function(world)
			local hides = world.hides
			helpers.assert_eq(world.engine.note_user_activity("scroll"), false)
			helpers.assert_eq(world.hides, hides)
			world.offer(1)
			helpers.assert_eq(world.engine.note_user_activity("scroll"), true)
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_true(world.logged("User activity (scroll)"))
			world.engine.translate_selection("de")
			helpers.assert_eq(world.engine.note_user_activity("click"), true, "a request in flight")
			helpers.assert_eq(world.cancels, 1)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_eq(world.engine.note_user_activity("click"), true, "a pending trigger")
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.offer(1)
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_eq(world.engine.note_user_activity("click"), false)
			helpers.assert_eq(world.offered(), WORDS[1])
		end)
		with_engine(nil, function(world)
			world.offer(1)
			world.engine.shutdown_runtime()
			local hides = world.hides
			helpers.assert_eq(world.engine.note_user_activity("click"), false)
			helpers.assert_eq(world.hides, hides)
		end)
		with_engine({ prefs = { ["llm.trigger.min_request_interval_ms"] = 5000 } }, function(world)
			world.offer(1)
			world.engine.dismiss()
			world.engine.predict("Bonjour ")
			helpers.assert_eq(world.scheduler.activeCount(), 1, "a request waiting its interval")
			helpers.assert_eq(world.engine.note_user_activity("click"), true)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.scheduler.test.advance(10)
			helpers.assert_eq(#world.chats, 1)
		end)
	end)
end)





-- =======================================================
-- =======================================================
-- ==================== 4/ Acceptance ====================
-- =======================================================
-- =======================================================

--- Accepts one candidate and records its completion.
--- @param world table
--- @param index any
--- @return boolean accepted
local function accept(world, index)
	world.completed = {}
	return world.engine.accept(index, function(...) world.completed[#world.completed + 1] = { ... } end)
end

helpers.describe("engine offers: accepting a prediction", function()
	helpers.it("types the chosen candidate, reports it and starts the next text after it", function()
		with_engine(nil, function(world)
			world.offer(3)
			local hides = world.hides
			helpers.assert_eq(accept(world, "2"), true)
			helpers.assert_eq(#world.applied, 1)
			local applied = world.applied[1]
			helpers.assert_eq(applied.candidate.to_type, WORDS[2])
			helpers.assert_eq(applied.context.app_id, "editor")
			helpers.assert_eq(#world.completed, 1)
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(#world.outputs, 1)
			helpers.assert_eq(world.outputs[1].text, WORDS[2])
			local acceptance = world.outputs[1].acceptance
			helpers.assert_eq(acceptance.chosen_index, 2)
			helpers.assert_eq(table.concat(acceptance.all_predictions, "|"), table.concat(WORDS, "|"))
			helpers.assert_eq(acceptance.deletes, 2, "the typed trigger")
			helpers.assert_eq(world.replaced[1][1], 2)
			helpers.assert_eq(world.replaced[1][2], WORDS[2])
			helpers.assert_eq(world.text_resets[1][1], 2)
			helpers.assert_eq(world.text_resets[1][2], WORDS[2])
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_eq(world.hides, hides + 1)
			helpers.assert_eq(#world.dismissed, 0, "a taken offer is no dismissal")
			helpers.assert_eq(applied.current(), false, "its authority ended with it")
			helpers.assert_eq(accept(world, 1), false)
			helpers.assert_eq(world.completed[1][1], false)
		end)
	end)

	helpers.it("an index that numbers no candidate accepts nothing", function()
		with_engine(nil, function(world)
			world.offer(1)
			for _, index in ipairs({ 0, 2, "x" }) do
				helpers.assert_eq(accept(world, index), false)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
			end
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_eq(world.engine.accept(9), false, "without a completion callback")
			helpers.assert_eq(world.offered(), WORDS[1])
		end)
	end)

	helpers.it("a refused insertion keeps the offer and says why", function()
		local cases = {
			{ function() return false end, log = "error: Prediction acceptance failed: commit refused" },
			{ function() return nil end, log = "error: Prediction acceptance failed: commit refused" },
			{ function() error("no device") end, log = "no device" },
			{ function() return false, "dry_run" end, log = "debug: Prediction not inserted: dry-run mode.", quiet = true },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.offer(1)
				world.on_apply = case[1]
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
				helpers.assert_true(world.logged(case.log), "case " .. index)
				helpers.assert_eq(world.logged("Prediction acceptance failed"), not case.quiet)
				helpers.assert_eq(world.offered(), WORDS[1])
				helpers.assert_eq(#world.outputs + #world.replaced, 0)
			end)
		end
		with_engine({ init = { apply_prediction = false } }, function(world)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), false)
			helpers.assert_eq(world.offered(), WORDS[1])
			helpers.assert_eq(world.logged("acceptance failed"), false)
		end)
	end)

	helpers.it("a pause or an unreadable pause state refuses before any check", function()
		for index, change in ipairs({
			function(world) world.paused = true end, function(world) world.paused = nil end,
			function(world) world.on_pause_check = function() error("unreadable") end end,
		}) do
			with_engine(nil, function(world)
				world.offer(1)
				change(world)
				local checks = 0
				world.on_guard = function() checks = checks + 1 end
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(checks + #world.applied, 0)
				helpers.assert_eq(world.offered(), WORDS[1])
			end)
		end
	end)

	helpers.it("a private or changed field withdraws the offer instead of typing it", function()
		for index, change in ipairs({ function(world) world.private = true end, function(world) world.focus = "win-2" end,
			function(world) world.focus = "" end }) do
			with_engine(nil, function(world)
				world.offer(1)
				change(world)
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.applied, 0)
				helpers.assert_eq(world.engine.has_suggestions(), false)
				helpers.assert_eq(world.dismissed[1], WORDS[1])
				helpers.assert_eq(#world.outputs, 0)
			end)
		end
	end)

	helpers.it("authority lost during a check types nothing and leaves the successor alone", function()
		local losses = {
			function(world) world.paused = true end,
			function(world) world.engine.dismiss() end,
			CLOSINGS[1], CLOSINGS[2],
		}
		for _, port in ipairs({ "on_guard", "on_focus", "on_pause_check" }) do
			for index, lose in ipairs(losses) do
				with_engine(nil, function(world)
					world.offer(1)
					world[port] = function()
						world[port] = nil
						lose(world)
						-- What a check reads after the loss must not matter
						world.private = port == "on_guard"
						if port == "on_focus" then world.focus = "win-2" end
					end
					helpers.assert_eq(accept(world, 1), false, port .. index)
					helpers.assert_eq(#world.applied + #world.outputs, 0, port .. index)
					helpers.assert_eq(world.completed[1][1], false)
					helpers.assert_eq(#world.dismissed, index == 2 and 1 or 0, port .. index)
				end)
			end
		end
	end)

	helpers.it("the insertion is handed the offer's own authority", function()
		with_engine(nil, function(world)
			world.offer(1)
			local seen = {}
			world.on_apply = function()
				local current = world.applied[1].current
				seen[1] = current()
				world.paused = true
				seen[2] = current()
				world.paused = false
				seen[3] = current()
				world.engine.dismiss()
				seen[4] = current()
				return false
			end
			accept(world, 1)
			world.offer(1)
			world.on_apply = function()
				world.engine.acquire_configuration(settled_owner())
				seen[5] = world.applied[2].current()
				return false
			end
			accept(world, 1)
			helpers.assert_eq(seen[5], false, "a configuration change ends it, the offer still shown")
			helpers.assert_eq(seen[1], true)
			helpers.assert_eq(seen[2], false)
			helpers.assert_eq(seen[3], true)
			helpers.assert_eq(seen[4], false)
		end)
	end)

	helpers.it("authority lost after the insertion still reports the commit, once", function()
		for index, lose in ipairs({ function(world) world.engine.dismiss() end, function(world) world.paused = true end,
			CLOSINGS[1], CLOSINGS[2] }) do
			with_engine(nil, function(world)
				world.offer(1)
				world.on_output = function() lose(world) end
				helpers.assert_eq(accept(world, 1), true, "case " .. index)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], true)
				helpers.assert_eq(#world.replaced + #world.text_resets, 0, "the text is no longer its own")
			end)
		end
	end)

	helpers.it("a failing observer or a missing one does not undo the insertion", function()
		with_engine(nil, function(world)
			world.offer(1)
			world.on_output = function() error("HTTP 500: private") end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_true(world.logged("warn: Prediction output observer failed"))
			helpers.assert_eq(world.logged("private"), false)
			helpers.assert_eq(#world.replaced, 1)
		end)
		with_engine({ init = { on_output = false, context = false, engine = {} } }, function(world)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.logged("observer failed"), false)
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
		with_engine({ init = { engine = false } }, function(world)
			world.offer(1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(#world.replaced, 1)
		end)
	end)

	helpers.it("accepting while the next variant is still coming cancels it", function()
		for _, mode in ipairs({ "accepted", "refused", "raised" }) do
			with_engine({ prefs = { ["llm.generation.sequential_mode"] = true } }, function(world)
				world.engine.predict("Bonjour //", { input_chars = 2 }, { num_predictions = 2 })
				world.chats[1].on_done(" " .. WORDS[1])
				helpers.assert_eq(world.offered(), WORDS[1])
				helpers.assert_eq(world.engine.is_predicting(), true)
				world.cancel_result = mode ~= "refused"
				if mode == "raised" then world.on_cancel = function() error("broken pipe") end end
				helpers.assert_eq(accept(world, 1), true)
				helpers.assert_eq(world.cancels, 1)
				helpers.assert_eq(world.engine.is_predicting(), false)
				helpers.assert_eq(world.logged("Accepted prediction transport cancellation failed"), mode ~= "accepted")
				if mode == "refused" then helpers.assert_true(world.logged("termination refused")) end
				if mode == "raised" then helpers.assert_true(world.logged("broken pipe")) end
				world.chats[2].on_done(" " .. WORDS[2])
				helpers.assert_eq(world.engine.has_suggestions(), false)
			end)
		end
		with_engine(nil, function(world)
			world.offer(1)
			accept(world, 1)
			helpers.assert_eq(world.cancels, 0, "a finished request is not cancelled")
		end)
	end)

	helpers.it("a request started by that cancellation keeps its tooltip and its text", function()
		with_engine({ prefs = { ["llm.generation.sequential_mode"] = true } }, function(world)
			world.engine.predict("Bonjour //", { input_chars = 2 }, { num_predictions = 2 })
			world.chats[1].on_done(" " .. WORDS[1])
			world.on_cancel = function()
				world.on_cancel = nil
				world.engine.translate_selection("fr")
			end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(#world.replaced + #world.text_resets, 0)
		end)
	end)

	helpers.it("accepting withdraws the trigger armed meanwhile", function()
		with_engine(nil, function(world)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			world.offer(1)
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
		end)
	end)

	helpers.it("the accepted text's field is forgotten", function()
		with_engine(nil, function(world)
			world.engine.on_char("x", "x", { focus = "win-1" })
			world.offer_translation()
			accept(world, 1)
			world.focus = "win-2"
			world.offer(1)
			helpers.assert_eq(world.offered(), WORDS[1], "after a translation too")
		end)
		with_engine(nil, function(world)
			world.engine.on_char("x", "x", { focus = "win-1" })
			world.offer(1)
			accept(world, 1)
			world.focus = "win-2"
			world.offer(1)
			helpers.assert_eq(world.offered(), WORDS[1], "the next text starts in its own field")
		end)
	end)

	helpers.it("a closed engine is refused before privacy is even asked", function()
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				world.offer_translation()
				close(world)
				local checks = 0
				world.on_guard = function() checks = checks + 1 end
				helpers.assert_eq(accept(world, 1), false, "closing " .. index)
				helpers.assert_eq(checks, 0)
			end)
		end
	end)

	helpers.it("nothing is accepted or selected once closed", function()
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				world.overlay.select = function() return true end
				world.offer(1)
				helpers.assert_eq(world.engine.select(1), true)
				close(world)
				helpers.assert_eq(accept(world, 1), false, "closing " .. index)
				helpers.assert_eq(world.engine.select(1), false)
				helpers.assert_eq(world.engine.handle_shortcut({ code = 2, mods = { ctrl = true } }), false)
				helpers.assert_eq(#world.applied, 0)
			end)
		end
	end)
end)

helpers.describe("engine offers: accepting a translation", function()
	helpers.it("replaces the selection, reports it and drops the word buffer", function()
		with_engine(nil, function(world)
			world.offer_translation()
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(#world.replaces, 1)
			helpers.assert_eq(world.replaces[1].text, "Übersetzt")
			helpers.assert_eq(world.replaces[1].receipt, "receipt")
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(#world.completed, 1)
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_eq(world.outputs[1].text, "Übersetzt")
			local acceptance = world.outputs[1].acceptance
			helpers.assert_eq(acceptance.chosen_index, 1)
			helpers.assert_eq(acceptance.all_predictions[1], "Übersetzt")
			helpers.assert_eq(acceptance.deletes, 0)
			helpers.assert_eq(#world.resets, 1)
			helpers.assert_eq(world.resets[1][5], "gone")
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_eq(#world.replaced, 0)
			helpers.assert_eq(#world.dismissed, 0)
		end)
		with_engine({ init = { on_output = false, engine = false } }, function(world)
			world.offer_translation()
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
		with_engine({ init = { engine = {} } }, function(world)
			world.offer_translation()
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.completed[1][1], true)
		end)
	end)

	helpers.it("waits for the physical commit and accepts it once meanwhile", function()
		with_engine(nil, function(world)
			world.offer_translation()
			world.on_replace = function() return true end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(#world.completed, 0, "not committed yet")
			helpers.assert_eq(world.replaces[1].authorized(), true)
			helpers.assert_eq(world.offered(), "Übersetzt")
			helpers.assert_eq(world.engine.accept(1), false, "one acceptance at a time")
			helpers.assert_eq(#world.replaces, 1)
			world.replaces[1].callback(true)
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
	end)

	helpers.it("a refused replacement keeps the offer, which can be accepted again", function()
		for index, refuse in ipairs({
			function(callback) callback(false); return true end, function() return false end,
			function() return nil end, function() error("no selection") end,
			function(callback) callback(nil); return true end,
		}) do
			with_engine(nil, function(world)
				world.offer_translation()
				world.on_replace = refuse
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
				helpers.assert_eq(world.offered(), "Übersetzt")
				helpers.assert_eq(#world.outputs, 0)
				world.on_replace = nil
				helpers.assert_eq(accept(world, 1), true, "case " .. index)
			end)
		end
	end)

	helpers.it("an offer superseded before the commit is not reported as taken", function()
		for index, supersede in ipairs({ function(world) world.engine.dismiss() end, function(world) world.engine.drop_tone() end,
			function(world) world.paused = true end, CLOSINGS[1], CLOSINGS[2] }) do
			with_engine(nil, function(world)
				world.offer_translation()
				world.on_replace = function() return true end
				accept(world, 1)
				supersede(world)
				helpers.assert_eq(world.replaces[1].authorized(), false, "case " .. index)
				world.replaces[1].callback(true)
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1][1], false)
				helpers.assert_eq(#world.outputs, 0)
			end)
		end
	end)

	helpers.it("an observer that opens a new offer keeps it", function()
		with_engine(nil, function(world)
			world.offer_translation()
			world.on_output = function() world.engine.translate_selection("fr") end
			helpers.assert_eq(accept(world, 1), true)
			helpers.assert_eq(world.completed[1][1], true)
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(#world.resets, 0)
		end)
	end)

	helpers.it("authority lost during a check replaces nothing", function()
		for _, port in ipairs({ "on_guard", "on_focus" }) do
			for index, lose in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.dismiss() end }) do
				with_engine(nil, function(world)
					world.offer_translation()
					world[port] = function() world[port] = nil; lose(world) end
					helpers.assert_eq(accept(world, 1), false, port .. index)
					helpers.assert_eq(#world.replaces, 0, port .. index)
				end)
			end
		end
	end)

	helpers.it("another window or a lost field inserts nothing", function()
		for index, change in ipairs({ function(world) world.focus = "win-2" end, function(world) world.focus = "" end,
			function(world) world.on_focus = function() world.on_focus = nil; world.engine.dismiss() end end }) do
			with_engine(nil, function(world)
				world.offer_translation()
				change(world)
				helpers.assert_eq(accept(world, 1), false, "case " .. index)
				helpers.assert_eq(#world.replaces, 0)
				helpers.assert_true(world.logged("Translation not inserted"))
				helpers.assert_eq(world.engine.has_suggestions(), index ~= 3, "case " .. index)
			end)
		end
		with_engine(nil, function(world)
			world.offer_translation()
			world.private = true
			helpers.assert_eq(accept(world, 1), false)
			helpers.assert_eq(world.engine.has_suggestions(), false)
			helpers.assert_eq(#world.replaces, 0)
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ============ 5/ The tooltip's keys ============
-- ===============================================
-- ===============================================

helpers.describe("engine offers: selecting and reading the offer", function()
	helpers.it("selects only an offered candidate, through the tooltip when it can", function()
		with_engine(nil, function(world)
			local selected = {}
			world.overlay.select = function(index) selected[#selected + 1] = index; return world.select_result end
			helpers.assert_eq(world.engine.select(1), false)
			world.offer(2)
			world.select_result = true
			helpers.assert_eq(world.engine.select("2"), true)
			helpers.assert_eq(selected[1], 2)
			world.select_result = false
			helpers.assert_eq(world.engine.select(1), false)
			helpers.assert_eq(world.engine.select(3), false)
			helpers.assert_eq(#selected, 2)
			world.overlay.select = nil
			helpers.assert_eq(world.engine.select(1), true)
		end)
		with_engine({ init = { overlay = false } }, function(world)
			world.offer(1)
			helpers.assert_eq(world.engine.select(1), true)
			helpers.assert_eq(world.engine.select(2), false)
		end)
	end)

	helpers.it("hands out a copy of the suggestions", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.has_suggestions(), false)
			world.offer(2)
			helpers.assert_eq(world.engine.has_suggestions(), true)
			world.engine.get_suggestions()[1] = nil
			helpers.assert_eq(world.offered(), WORDS[1] .. "|" .. WORDS[2])
		end)
	end)
end)

helpers.describe("engine offers: the keys of the tooltip", function()
	helpers.it("arrows with the navigation chord move among several predictions", function()
		with_engine(nil, function(world)
			world.offer(2)
			for code, delta in pairs({ [EvdevCodes.KEY_UP] = -1, [EvdevCodes.KEY_LEFT] = -1,
				[EvdevCodes.KEY_DOWN] = 1, [EvdevCodes.KEY_RIGHT] = 1 }) do
				helpers.assert_eq(world.engine.handle_shortcut({ code = code, mods = { alt = true } }), true)
				helpers.assert_eq(world.moves[#world.moves], delta)
			end
			helpers.assert_eq(#world.moves, 4)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { ctrl = true } }), false)
			world.overlay.move = nil
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { shift = true },
				shift_side = "left" }), false)
			helpers.assert_eq(#world.moves, 4)
		end)
		with_engine(nil, function(world)
			world.offer(1)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { shift = true },
				shift_side = "left" }), false)
			helpers.assert_eq(#world.moves, 0)
		end)
		with_engine({ init = { overlay = false } }, function(world)
			world.offer(2)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { shift = true },
				shift_side = "left" }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = 3, mods = { ctrl = true } }), true,
				"a digit needs no tooltip")
			helpers.assert_eq(world.applied[1].candidate.to_type, WORDS[2])
		end)
	end)

	helpers.it("Shift+Tab moves by the side of its Shift, without any other modifier", function()
		with_engine(nil, function(world)
			world.offer(2)
			local tab = EvdevCodes.KEY_TAB
			helpers.assert_eq(world.engine.handle_shortcut({ code = tab, mods = { shift = true, alt = false }, shift_side = "left" }), true)
			helpers.assert_eq(world.moves[1], -1)
			helpers.assert_eq(world.engine.handle_shortcut({ code = tab, mods = { shift = true }, shift_side = "right" }), true)
			helpers.assert_eq(world.moves[2], 1)
			for _, detail in ipairs({
				{ code = tab, mods = { shift = true, alt = true }, shift_side = "left" },
				{ code = tab, mods = { shift = true } }, { code = tab, mods = {}, shift_side = "left" },
				{ code = tab, shift_side = "left" }, { code = 99, mods = { shift = true }, shift_side = "left" },
			}) do
				helpers.assert_eq(world.engine.handle_shortcut(detail), false)
			end
			helpers.assert_eq(#world.moves, 2)
		end)
	end)

	helpers.it("a digit with the validation chord inserts its prediction", function()
		local cases = {
			{ { code = 2 }, 1 }, { { code = 4 }, 3 }, { { key = "2" }, 2 }, { { char = "3" }, 3 },
			{ { key = "KP1" }, 1 }, { { key = "kp_2" }, 2 }, { { key = "4" } }, { { code = 5 } },
			{ { key = "12" } }, { { key = "a" } }, { {} }, { { code = 2, mods = { alt = true } } }, { { key = "kp-1" } },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.offer(3)
				case[1].mods = case[1].mods or { ctrl = true }
				helpers.assert_eq(world.engine.handle_shortcut(case[1]), case[2] ~= nil, "case " .. index)
				helpers.assert_eq(#world.applied, case[2] and 1 or 0, "case " .. index)
				if case[2] then helpers.assert_eq(world.applied[1].candidate.to_type, WORDS[case[2]]) end
			end)
		end
	end)

	helpers.it("the digit 0 is slot 10", function()
		for _, detail in ipairs({ { key = "0" }, { code = 11 } }) do
			with_engine(nil, function(world)
				world.offer(1)
				local list = {}
				for index = 1, 10 do list[index] = { to_type = "n" .. index, deletes = 0 } end
				-- Ten shown candidates: the overlay holds the engine's own list
				local shown = world.shown.candidates
				for index = 1, 10 do shown[index] = list[index] end
				detail.mods = { ctrl = true }
				helpers.assert_eq(world.engine.handle_shortcut(detail), true)
				helpers.assert_eq(world.applied[1].candidate.to_type, "n10")
			end)
		end
	end)

	helpers.it("a digit whose insertion fails is swallowed all the same", function()
		with_engine(nil, function(world)
			world.offer(1)
			world.on_apply = function() return false end
			helpers.assert_eq(world.engine.handle_shortcut({ code = 2, mods = { ctrl = true } }), true)
			helpers.assert_true(world.logged("warn: Prediction 1 could not be inserted"))
		end)
		with_engine(nil, function(world)
			world.offer(1)
			world.engine.handle_shortcut({ code = 2, mods = { ctrl = true } })
			helpers.assert_eq(world.logged("could not be inserted"), false)
		end)
	end)

	helpers.it("a loading rewrite leaves Tab to the application", function()
		with_engine(nil, function(world)
			world.engine.predict("Bonjour ", nil, { num_predictions = 1, live = true })
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = {} }), false)
		end)
	end)

	helpers.it("nothing is claimed without an offer on screen or a key", function()
		with_engine(nil, function(world)
			local digit = { code = 2, mods = { ctrl = true } }
			helpers.assert_eq(world.engine.handle_shortcut(digit), false)
			world.offer(1)
			helpers.assert_eq(world.engine.handle_shortcut("x"), false)
			world.shown = nil
			helpers.assert_eq(world.engine.handle_shortcut(digit), false, "a hidden tooltip owns no key")
			world.overlay.is_showing = nil
			helpers.assert_eq(world.engine.handle_shortcut(digit), true, "a tooltip that cannot tell is on screen")
		end)
	end)

	helpers.it("a bare Tab takes live mode's rewrite, and only that", function()
		with_engine(nil, function(world)
			world.offer(2)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = {} }), false,
				"an ordinary prediction leaves Tab to the application")
			world.engine.dismiss()
			world.active = 2
			world.offer(2, true)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { alt = false } }), true)
			helpers.assert_eq(world.applied[1].candidate.to_type, WORDS[1], "the first rewrite")
			world.offer(1, true)
			world.on_apply = function() return false end
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB }), true)
			helpers.assert_true(world.logged("warn: The offer could not be accepted"))
		end)
		with_engine(nil, function(world)
			world.offer(1, true)
			world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB })
			helpers.assert_eq(world.logged("The offer could not be accepted"), false)
		end)
	end)
end)





-- ============================================
-- ============================================
-- ========= 6/ The keys it may claim =========
-- ============================================
-- ============================================

--- One claim written as text.
--- @param claim table
--- @return string
local function claim_text(claim)
	local mods = {}
	for name, held in pairs(claim.mods) do mods[#mods + 1] = name .. "=" .. tostring(held) end
	table.sort(mods)
	return table.concat({ claim.kind, claim.binding, tostring(claim.code or claim.key), table.concat(mods, "+") }, " ")
end

--- The claims of an inventory as sorted text.
--- @param inventory table
--- @return string
local function claims_text(inventory)
	local lines = {}
	for index, claim in ipairs(inventory.claims) do lines[index] = claim_text(claim) end
	table.sort(lines)
	return table.concat(lines, "\n")
end

helpers.describe("engine offers: the inventory of the tooltip's keys", function()
	helpers.it("lists every configured chord, with its modifiers", function()
		with_engine(nil, function(world)
			world.chord = { validation = { "ctrl", "shift" }, navigation = { "cmd" } }
			local inventory = world.engine.capture_collision_inventory()
			local expected = {}
			for _, code in ipairs({ EvdevCodes.KEY_UP, EvdevCodes.KEY_DOWN, EvdevCodes.KEY_LEFT, EvdevCodes.KEY_RIGHT }) do
				expected[#expected + 1] = "chord prediction__navigation " .. code .. " super=true"
			end
			expected[#expected + 1] = "chord prediction__shift_tab 15 shift=true"
			expected[#expected + 1] = "chord prediction__live_agent_tab 15 "
			for slot = 1, 10 do
				expected[#expected + 1] = "chord prediction__digit_" .. slot .. " " .. (slot + 1) .. " ctrl=true+shift=true"
			end
			for digit = 0, 9 do
				for _, prefix in ipairs({ "", "kp", "kp_" }) do
					expected[#expected + 1] = "logical prediction__logical_digit_" .. digit .. " " .. prefix .. digit
						.. " ctrl=true+shift=true"
				end
			end
			table.sort(expected)
			helpers.assert_eq(claims_text(inventory), table.concat(expected, "\n"))
			helpers.assert_eq(inventory.path, "/config.toml")
			helpers.assert_eq(inventory.content, "text")
			helpers.assert_eq(inventory.status, "ok")
			helpers.assert_eq(inventory.current(), true)
			helpers.assert_eq(inventory.sealed(), true)
		end)
	end)

	helpers.it("a tooltip that cannot move claims no navigation key", function()
		for _, overlay in ipairs({ false, { show = function() return true end, hide = function() return true end } }) do
			with_engine({ init = { overlay = overlay } }, function(world)
				local text = claims_text(world.engine.capture_collision_inventory())
				helpers.assert_eq(text:find("navigation", 1, true), nil)
				helpers.assert_eq(text:find("shift_tab", 1, true), nil)
				helpers.assert_contains(text, "prediction__digit_1 2 ctrl=true")
				helpers.assert_contains(text, "prediction__live_agent_tab")
			end)
		end
	end)

	helpers.it("nothing can be captured from a disabled, reconfiguring or unreadable engine", function()
		with_engine({ enabled = false }, function(world)
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
		with_engine(nil, function(world)
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
		local function frame(change)
			local result = { validation = {}, navigation = {}, enabled = true, current = function() return true end,
				sealed = function() return true end }
			change(result)
			return result
		end
		for index, broken in ipairs({
			false, "x", frame(function(result) result.current = nil end), frame(function(result) result.sealed = nil end),
			frame(function(result) result.current = function() return false end end),
			frame(function(result) result.enabled = false end),
			frame(function(result) result.sealed = function() return false end end),
			frame(function(result)
				local reads = 0
				result.current = function() reads = reads + 1; return reads < 2 end
			end),
			frame(function(result)
				local reads = 0
				result.current = function() reads = reads + 1; return reads < 3 end
			end),
		}) do
			with_engine(nil, function(world)
				world.frame = broken
				helpers.assert_nil(world.engine.capture_collision_inventory(), "case " .. index)
			end)
		end
		with_engine(nil, function(world)
			world.frame_fails = true
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
		with_engine({ init = { overlay = setmetatable({ show = function() end, hide = function() return true end }, {}) } },
			function(world)
				helpers.assert_nil(world.engine.capture_collision_inventory(), "an overlay with hidden behaviour")
			end)
	end)

	helpers.it("a closed engine has an inventory without a claim", function()
		with_engine({ enabled = true }, function(world)
			world.engine.shutdown_runtime()
			local inventory = world.engine.capture_collision_inventory()
			helpers.assert_eq(#inventory.claims, 0)
			helpers.assert_eq(inventory.current(), true)
		end)
		with_engine({ enabled = false }, function(world)
			world.engine.shutdown_runtime()
			helpers.assert_eq(#world.engine.capture_collision_inventory().claims, 0)
		end)
	end)

	helpers.it("every later change of the engine, its tooltip, its keys or its settings makes it stale", function()
		local codes = package.loaded["platform.input.evdev_codes"]
		local changes = {
			reconfigured = function(world) world.engine.acquire_configuration(settled_owner()) end,
			closed = function(world) world.engine.shutdown_runtime() end,
			requested = function(world) world.engine.dismiss() end,
			revised = function(world) world.engine.cancel() end,
			stopped = function(world) world.engine.stop_runtime() end,
			disabled = function(world) world.engine.disable() end,
			reinitialised = function(world) world.engine.init(world.options) end,
			unloaded = function() package.loaded[ENGINE] = {} end,
			wrapped = function(world) setmetatable(world.engine, {}) end,
			init = function(world) world.engine.init = function() end end,
			keys = function(world) world.engine.handle_shortcut = function() end end,
			accept = function(world) world.engine.accept = function() end end,
			capture = function(world) world.engine.capture_collision_inventory = function() end end,
			settings = function() package.loaded[NAVIGATION] = {} end,
			reader = function() package.loaded[NAVIGATION].capture_collision_configuration = function() end end,
			sealed = function(world) world.nav_sealed = false end,
			overlay = function(world) setmetatable(world.overlay, {}) end,
			move = function(world) world.overlay.move = nil end,
			showing = function(world) world.overlay.is_showing = nil end,
			active = function(world) world.overlay.active_index = nil end,
			codes = function() package.loaded["platform.input.evdev_codes"] = {} end,
			tab = function() codes.KEY_TAB = 16 end,
			table = function() codes.DIGIT_ROW_SLOT = {} end,
			digits = function() setmetatable(codes.DIGIT_ROW_SLOT, {}) end,
			slot = function() codes.DIGIT_ROW_SLOT[2] = 3 end,
			extra = function() codes.DIGIT_ROW_SLOT[99] = 3 end,
			missing = function() codes.DIGIT_ROW_SLOT[2] = nil end,
		}
		local tab, row = codes.KEY_TAB, codes.DIGIT_ROW_SLOT
		local slots = {}
		for code, slot in pairs(row) do slots[code] = slot end
		for name, change in pairs(changes) do
			with_engine(nil, function(world)
				local inventory = world.engine.capture_collision_inventory()
				helpers.assert_eq(inventory.sealed(), true, name)
				local ok, err = pcall(change, world)
				local sealed, current = inventory.sealed(), inventory.current()
				package.loaded["platform.input.evdev_codes"] = codes
				codes.KEY_TAB, codes.DIGIT_ROW_SLOT = tab, row
				setmetatable(row, nil)
				row[99] = nil
				for code, slot in pairs(slots) do row[code] = slot end
				if not ok then error(err, 0) end
				helpers.assert_eq(sealed, false, name)
				helpers.assert_eq(current, false, name)
			end)
		end
		with_engine(nil, function(world)
			local inventory = world.engine.capture_collision_inventory()
			world.nav_current = false
			helpers.assert_eq(inventory.current(), false, "a rewritten configuration")
			helpers.assert_eq(inventory.sealed(), true)
		end)
	end)
end)
