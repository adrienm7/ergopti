--- tests/support/ai/engine/output/offers_world.lua

--- ==============================================================================
--- MODULE: Offers World Of The Prediction Engine
--- DESCRIPTION:
--- The real engine over a scripted text backend, translation files, navigation
--- chords, selection reader and writer, focus, tooltip and timers: what a test
--- needs to open, dismiss, navigate and accept an offer.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Core = require("tests.support.ai.engine.output.engine_core")

--- The navigation settings' module, replaced by scripted chords.
M.NAVIGATION = "ai.engine.settings.navigation_settings"
--- The predictions offer() makes, in order.
M.WORDS = { "est bien faite", "va très bien", "reste très simple" }

local TRANSLATE_CONFIG = { ui_value = "ui", tag = "OUT:", user_prefix = "IN: ", prompt = "Into {language}",
	prediction_prompt = "Live {language}", max_tokens = 321, max_language_bytes = 20 }
local NAMES = { locales = { de = { name = "Deutsch", flag = "D" }, fr = { name = "Français", flag = "F" } } }

--- @return table world
local function new_state()
	return { notify_result = true, focus = "win-1", buffer = "", paused = false, selection = "Hallo Welt", reads = {},
		replaces = {}, applied = {}, outputs = {}, chats = {}, cancels = 0, cancel_result = true, hides = 0, moves = {},
		active = 1, resets = {}, replaced = {}, dismissed = {}, text_resets = {}, model = "text-model", locale = "fr",
		data = { config = TRANSLATE_CONFIG, names = NAMES }, learned = {}, nav_current = true, nav_sealed = true,
		chord = { validation = { "ctrl" }, navigation = { "alt" } } }
end

--- Installs the navigation chords and the configuration frame they were read from.
local function install_navigation(world, opts)
	package.loaded[M.NAVIGATION] = {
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
end

--- Installs the local text backend, the only one selected.
local function install_backend(world, opts)
	package.loaded["core.i18n.engine.i18n"] = { get_locale = function() return world.locale end,
		get = function(key) return "<" .. key .. ">" end }
	package.loaded["ai.engine.settings.profiles"] = {
		init = function() return true end, is_enabled = function() return opts.enabled ~= false end,
		get_current_model = function() return world.model end, get_base_url = function() return "http://ollama" end,
		disable = function() return true end,
		cancel_model_inventory = function() return true end, model_inventory_pending = function() return false end,
	}
	package.loaded["ai.engine.api.api_ollama"] = {
		chat = function(target, model, messages, request, _, on_done)
			world.chats[#world.chats + 1] = { target = target, model = model, messages = messages, opts = request,
				on_done = on_done }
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
	package.loaded["ai.engine.local_servers.warmup"] = { schedule = function() end, stop = function() return true end }
	package.loaded["ai.engine.prediction.vision_request"] = { cancel = function() return true end }
	package.loaded["ai.engine.prediction.translation"] = { data = function() return world.data end,
		is_valid = function() return world.data ~= nil end }
	package.loaded["ai.engine.prediction.test_prediction"] = nil
end

--- The tooltip double.
local function overlay_of(world)
	return {
		show = function(candidates, meta)
			world.shown, world.meta = { candidates = candidates, meta = meta }, meta
			return true
		end,
		hide = function() world.hides = world.hides + 1; world.shown = nil; return true end,
		is_showing = function() return world.shown ~= nil end,
		move = function(delta) world.moves[#world.moves + 1] = delta; return true end,
		active_index = function() return world.active end,
	}
end

--- The init options that read and write the user's text.
local function text_ports(world)
	return {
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
	}
end

--- @return table options The engine's init options.
local function options_of(world)
	local options = text_ports(world)
	world.overlay = overlay_of(world)
	options.overlay = world.overlay
	options.is_paused = function()
		if world.on_pause_check then world.on_pause_check() end
		return world.paused
	end
	options.engine = {
		reset = function(...) world.resets[#world.resets + 1] = { ... } end,
		reset_after_text = function(_, ...) world.text_resets[#world.text_resets + 1] = { ... } end,
	}
	options.context = { text = function() return world.buffer end,
		replaced = function(_, deletes, text) world.replaced[#world.replaced + 1] = { deletes, text } end }
	options.notify = function(text) world.notices[#world.notices + 1] = text; return world.notify_result end
	options.focus_id = function() if world.on_focus then world.on_focus() end return world.focus end
	options.privacy_guard = function() if world.on_guard then world.on_guard() end return world.private == true end
	return options
end

--- Adds the ways a test opens an offer.
local function add_offers(world)
	--- Offers predictions after the text "Bonjour //".
	function world.offer(count, live)
		local index = 0
		world.on_chat = function(on_done) index = index + 1; on_done(" " .. M.WORDS[index]); return true end
		world.engine.predict("Bonjour //", { app_id = "editor", input_chars = 2 }, { num_predictions = count, live = live })
		for _ = 1, 20 do
			if #world.engine.get_suggestions() < count then world.scheduler.test.advance(0.5) end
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
end

local SPEC = {
	state = new_state,
	preferences = function() return { ["llm.models.selected"] = "ollama", ["llm.trigger.min_request_interval_ms"] = 0,
		["llm.trigger.debounce_ms"] = 100, ["llm.profiles.active"] = "basic",
		["llm.profiles.auto_profile_for_model"] = false } end,
	reloaded = {},
	faked = { M.NAVIGATION, "ai.engine.settings.profiles", "ai.engine.api.api_ollama", "ai.engine.api.api_remote",
		"ai.engine.settings.api_entries", "ai.engine.agent.learning", "ai.engine.local_servers.warmup",
		"ai.engine.prediction.vision_request", "ai.engine.prediction.translation", "ai.engine.prediction.test_prediction" },
	installers = { install_navigation, install_backend },
	options = options_of,
	finish = add_offers,
}

--- Runs body with a fresh engine over a scripted text backend.
--- @param opts table|nil { enabled?, prefs?, init? (extra or false init options) }
--- @param body function Receives the world.
function M.with_engine(opts, body) Core.run(SPEC, opts, body) end

--- Accepts one candidate and records its completion.
--- @param world table
--- @param index any
--- @return boolean accepted
function M.accept(world, index)
	world.completed = {}
	return world.engine.accept(index, function(...) world.completed[#world.completed + 1] = { ... } end)
end

return M
