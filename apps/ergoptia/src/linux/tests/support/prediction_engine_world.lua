--- tests/support/prediction_engine_world.lua

--- ==============================================================================
--- MODULE: Prediction Engine World
--- DESCRIPTION:
--- The scripted world the prediction engine tests share: the real prediction
--- engine, prompt builder, parser, settings and profile catalogue run; every
--- boundary is a recording double: the two backends, the overlay, the clock, the
--- timers, the notices, the focus and privacy probes, the selection, the screen
--- capture and the vision transport. It registers no case itself.
---
--- FEATURES & RATIONALE:
--- 1. Every boundary call is kept with its arguments, so a case asserts what the
---    engine asked for and not how it decided it.
--- 2. A boundary runs `world.on.<name>` first when a case sets it: native calls
---    can dispatch a cancellation, a shutdown or a newer request while they run.
--- 3. The log is captured by level, since a refusal the user never sees is only
---    explained there.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local PreferencesFixture = require("tests.support.ai.preferences_fixture")
local ProfilesFixture = require("tests.support.ai.profiles_fixture")

M.FOCUS = "x11:editor:1"
M.ORIGIN = "http://127.0.0.1:11435"
M.ENTRY = { id = "entry-1", provider = "cerebras", token = "k", model = "remote-model", base_url = "https://api" }

-- What ends a screen action before its next step, by what the action then did
M.SCREEN_ENDINGS = {
	["was dropped"] = function(world) world.engine.drop_vision("typing") end,
	["outlived the engine"] = function(world) world.close() end,
	["met a settings transaction"] = function(world) world.take_scope() end,
}

local ENGINE = "ai.engine.prediction.engine"
-- Loaded afresh for each case, so they bind the doubles and the case's preferences
local RELOADED = {
	ENGINE, "ai.engine.settings.settings", "ai.engine.settings.profile_settings",
	"ai.engine.settings.display_settings", "ai.engine.settings.trigger_settings",
	"ai.engine.settings.navigation_settings", "ai.engine.settings.agent_settings",
}
local LOG_LEVELS = { "debug", "info", "warn", "error", "success" }





-- ===============================
-- ===============================
-- ======== 1/ Boundaries ========
-- ===============================
-- ===============================

--- Runs the case's hook of a boundary, if any.
local function hook(world, name, ...)
	local fn = world.on[name]
	if fn then return fn(...) end
end

--- A backend recording its chats; the case answers them through the record.
local function backend(world, name)
	return {
		chat = function(target, model, messages, opts, on_delta, on_done)
			local chat = { backend = name, target = target, model = model, messages = messages, opts = opts,
				delta = on_delta, done = on_done }
			world.chats[#world.chats + 1] = chat
			local answer = hook(world, "chat", chat)
			if answer ~= nil then return answer end
			return true
		end,
		cancel = function()
			world.cancels[#world.cancels + 1] = name
			local answer = hook(world, "cancel", name)
			if answer ~= nil then return answer end
			return true
		end,
	}
end

local function remote_backend(world)
	local remote = backend(world, "api")
	remote.provider = function(id) return id == "cerebras" and { default_model = "provider-model" } or nil end
	remote.serves = function() return true end
	remote.set_inference_client = function(client) world.http_client = client end
	remote.ollama_think = function(model) return "think-" .. model end
	return remote
end

local function detector(world)
	return {
		isSecureField = function()
			world.secure_probes = world.secure_probes + 1
			hook(world, "secure")
			return world.secure
		end,
		isUrlBar = function(app)
			world.url_probes[#world.url_probes + 1] = app
			hook(world, "url")
			return world.url_bar
		end,
	}
end

local function profiles(world)
	return ProfilesFixture.without_inventory({
		init = function(options)
			world.profiles_init = options
			local answer = hook(world, "profiles_init")
			if answer ~= nil then return answer end
			return true
		end,
		is_enabled = function() hook(world, "is_enabled"); return world.ai_on end,
		enable = function() return true end,
		disable = function() return true end,
		get_current_model = function() return world.model end,
		get_base_url = function() hook(world, "base_url"); return M.ORIGIN end,
	})
end

--- The vision transport, with the shipped vision.json.
local function vision_request(world)
	local real = require("ai.engine.prediction.vision_request")
	return {
		config = function() if world.vision_config == nil then return real.config() end; return world.vision_config or nil end,
		prepare_target = function(kind, model, on_target)
			world.targets[#world.targets + 1] = { backend = kind, model = model, settle = on_target }
			if not world.defer_target then on_target(world.vision_target, world.vision_target_error) end
		end,
		send = function(target, body, on_done)
			world.vision_sends[#world.vision_sends + 1] = { target = target, body = body, done = on_done }
			return true
		end,
		cancel = function()
			world.vision_cancels = world.vision_cancels + 1
			return world.vision_cancel_result
		end,
	}
end

local function doubles(world)
	return {
		["ai.engine.api.api_ollama"] = backend(world, "ollama"),
		["ai.engine.api.api_remote"] = remote_backend(world),
		["ai.engine.settings.api_entries"] = {
			active = function() return world.entry end, list = function() return { world.entry } end,
		},
		["ai.engine.settings.profiles"] = profiles(world),
		["platform.focus.secure_field_detector"] = detector(world),
		["core.process.adapters.lifecycle"] = {
			getForegroundApp = function() hook(world, "foreground"); return world.foreground end,
		},
		["ai.engine.prediction.vision_request"] = vision_request(world),
		["ai.engine.ollama.local_model_offer"] = {
			handle = function(failure, options)
				world.offers[#world.offers + 1] = { failure = failure, options = options }
				return hook(world, "model_offer", failure, options)
			end,
		},
		["ai.engine.prediction.display_budget"] = {
			production_ports = function() return "production" end,
			start = function(ports)
				world.display.started = ports
				return { shown = function() world.display.shown = world.display.shown + 1 end }
			end,
		},
		["ai.engine.local_servers.warmup"] = {
			schedule = function(reason) world.warmups[#world.warmups + 1] = reason end,
			stop = function() hook(world, "warmup_stop"); return world.warmup_stops end,
			status = function() return nil end,
		},
	}
end





-- =====================================
-- =====================================
-- ======= 2/ The Engine's Ports =======
-- =====================================
-- =====================================

local function overlay(world)
	return {
		show = function(candidates, meta)
			local rows = {}
			for index, candidate in ipairs(candidates) do rows[index] = candidate.to_type end
			world.shows[#world.shows + 1] = { rows = rows, loading = meta.loading, model = meta.model,
				profile = meta.profile, modifiers = meta.validation_modifiers }
			world.visible = true
			local answer = hook(world, "show", candidates, meta)
			if answer ~= nil then return answer end
			return true
		end,
		hide = function()
			world.hides = world.hides + 1
			world.visible = false
			hook(world, "hide")
			return true
		end,
		is_showing = function() return world.visible == true end,
	}
end

--- The ports init() receives; a case's `ports` replaces some, `false` removes one.
local function ports(world, overrides)
	local built = {
		scheduler = world.scheduler,
		clock_ms = function() hook(world, "clock"); return world.scheduler.now * 1000 end,
		engine = { reset = function(_, ...) world.resets[#world.resets + 1] = { ... } end,
			reset_after_text = function(_, deletes, text) world.retyped = { deletes, text } end },
		context = { text = function() return world.buffer end,
			replaced = function(_, deletes, text) world.replaced = { deletes, text } end },
		overlay = overlay(world),
		focus_id = function() world.focus_probes = world.focus_probes + 1; hook(world, "focus"); return world.focus end,
		is_paused = function() hook(world, "paused"); return world.paused end,
		notify = function(text)
			world.notices[#world.notices + 1] = text
			return world.notice_shown
		end,
		apply_prediction = function(candidate, context)
			world.typed[#world.typed + 1] = { deletes = candidate.deletes, text = candidate.to_type, context = context }
			return true
		end,
		on_output = function(text, context) world.outputs[#world.outputs + 1] = { text = text, context = context } end,
		on_offer = function(context, count) world.offered[#world.offered + 1] = { context = context, count = count } end,
		on_dismiss = function(context, shown) world.dismissed[#world.dismissed + 1] = { context = context, shown = shown } end,
		on_generation = function(context, info) world.generations[#world.generations + 1] = { context = context, info = info } end,
		on_live_change = function(live) world.live_changes[#world.live_changes + 1] = live or "off" end,
		cancel_selection = function() world.selection_cancels = world.selection_cancels + 1; return true end,
		read_selection = function(focus, authorized, callback)
			world.reads[#world.reads + 1] = { focus = focus, authorized = authorized, done = callback }
			return hook(world, "read") ~= false
		end,
		replace_selection = function(text, receipt, authorized, callback)
			world.replacements[#world.replacements + 1] = { text = text, receipt = receipt, authorized = authorized, done = callback }
			return hook(world, "replace") ~= false
		end,
	}
	for name, port in pairs(overrides or {}) do built[name] = port or nil end
	return built
end





-- ==================================
-- ==================================
-- ========== 3/ The World ==========
-- ==================================
-- ==================================

local function fresh_world(opts, preferences)
	local world = {
		on = {}, preferences = preferences, scheduler = Fakes.timer_scheduler(),
		chats = {}, cancels = {}, shows = {}, hides = 0, notices = {}, typed = {}, outputs = {}, offered = {},
		dismissed = {}, generations = {}, live_changes = {}, reads = {}, replacements = {}, resets = {},
		logs = {}, offers = {}, targets = {}, vision_sends = {}, vision_cancels = 0, vision_cancel_result = true,
		vision_target = { format = "ollama", url = "vision" }, warmups = {}, warmup_stops = true,
		secure = false, secure_probes = 0, url_bar = false, url_probes = {}, foreground = { appId = "editor" },
		selection_cancels = 0, focus_probes = 0, display = { shown = 0 },
		model = "local-model", entry = M.ENTRY, focus = M.FOCUS, buffer = "Bonjour à tous ", paused = false,
		notice_shown = true, ai_on = opts.disabled ~= true,
	}
	for key, value in pairs(opts.world or {}) do world[key] = value end
	return world
end

--- The questions a case asks its world.
local function equip(world)
	--- The last chat sent.
	function world.last() return world.chats[#world.chats] end

	--- The texts on offer, in order.
	function world.rows()
		local rows = {}
		for index, candidate in ipairs(world.engine.get_suggestions()) do rows[index] = candidate.to_type end
		return rows
	end

	--- How many captured log lines of a level hold a fragment.
	function world.logged(level, fragment)
		local count = 0
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(fragment, 1, true) then count = count + 1 end
		end
		return count
	end

	--- Asserts exactly `times` (one by default) log lines of a level hold a fragment.
	function world.assert_logged(level, fragment, times)
		local seen = {}
		for index, line in ipairs(world.logs) do seen[index] = line.level .. " " .. line.text end
		helpers.assert_eq(world.logged(level, fragment), times or 1,
			level .. " « " .. fragment .. " » in:\n" .. table.concat(seen, "\n"))
	end

	--- Takes the configuration gate, as a settings transaction does.
	function world.take_scope()
		world.scope = { pending = function() return false end }
		helpers.assert_true(world.engine.acquire_configuration(world.scope))
	end

	--- Runs fn while a module cannot be loaded, as when its file is missing.
	--- Returns how many times it was asked for.
	function world.without(name, fn)
		local loaded, preload = package.loaded[name], package.preload[name]
		local asked = 0
		package.loaded[name], package.preload[name] = nil, function() asked = asked + 1; error("absent in this case") end
		local ok, err = pcall(fn)
		package.loaded[name], package.preload[name] = loaded, preload
		if not ok then error(err, 0) end
		return asked
	end

	--- Closes the engine for good, as the daemon's shutdown does.
	function world.close() world.engine.shutdown_runtime() end

	--- The notice a locale key shows, from the real catalogue.
	function world.text(key) return require("core.i18n.engine.i18n").get(key) end
end

--- Records the driver's log lines; returns what puts the logger back.
local function capture_logs(world)
	local Logger = require("core.logger.engine.shim")
	local original = {}
	for _, level in ipairs(LOG_LEVELS) do
		original[level] = Logger[level]
		Logger[level] = function(tag, text, ...)
			if tag ~= ENGINE then return end
			world.logs[#world.logs + 1] = { level = level, text = select("#", ...) > 0 and string.format(text, ...) or text }
		end
	end
	return function() for level, fn in pairs(original) do Logger[level] = fn end end
end

--- Runs a case in a fresh world.
--- @param opts table { preferences?, disabled?, ports?, world?, modules?, no_init? }
--- @param body function Receives the world.
function M.run(opts, body)
	local stored = { ["llm.models.selected"] = "ollama", ["llm.profiles.active"] = "raw",
		["llm.profiles.auto_profile_for_model"] = false, ["llm.profiles.num_predictions"] = 1,
		["llm.trigger.min_request_interval_ms"] = 0 }
	for key, value in pairs(opts.preferences or {}) do stored[key] = value end
	PreferencesFixture.with(function(preferences)
		local world = fresh_world(opts, preferences)
		equip(world)
		local installed = doubles(world)
		for name, module in pairs(opts.modules or {}) do installed[name] = module end
		local names = {}
		for name in pairs(installed) do names[#names + 1] = name end
		for _, name in ipairs(RELOADED) do names[#names + 1] = name end
		local restore_modules, restore_logs = helpers.keep_loaded(names), capture_logs(world)
		for _, name in ipairs(RELOADED) do package.loaded[name] = nil end
		for name, module in pairs(installed) do package.loaded[name] = module end
		local ok, err = pcall(function()
			world.engine = require(ENGINE)
			world.profile_settings = require("ai.engine.settings.profile_settings")
			world.ports = ports(world, opts.ports)
			if not opts.no_init then world.engine.init(world.ports) end
			world.logs = {}
			body(world)
		end)
		restore_logs()
		restore_modules()
		if not ok then error(err, 0) end
	end, { initial = stored })
end

--- Registers one case in a fresh world.
--- @param name string The case.
--- @param opts table M.run() options.
--- @param body function Receives the world.
function M.it(name, opts, body)
	helpers.it(name, function() M.run(opts, body) end)
end

return M
