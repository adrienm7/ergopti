--- tests/support/ai/bridge_ownership_fixture.lua

--- ==============================================================================
--- MODULE: Bridge Ownership Fixture
--- DESCRIPTION:
--- The real AI bridge over recording ports, for the tests of what it owns itself:
--- deferred timers, the promise of a visible row, the runtime gate and the
--- settings it forwards. The timer scheduler, the AI context and the word
--- boundary rule are the real ones.
---
--- Every port call is journalled with its exact arguments. world.on[port] sets an
--- answer; without one a port answers what the real one returns on success. A
--- port the real module does not have is refused when the double is built.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

-- Pure and heavy: read once instead of once per scenario.
require("core.text.engine.utils_core")
require("settings.engine.features.manifest_data")

local M = {}

local REGISTRY = "hotstrings.engine.expander.registry"

-- Port aliases, their module and the answer of a successful call.
local PORTS = {
	engine = { "ai.engine.prediction.engine", {
		init = true, reset = true, get_llm_enabled = false, get_llm_runtime_setting = false,
		has_pending_work = false, set_runtime_guard = false, start_timer = true, start_timer_word_end = true,
		stop_live_prompt = true, stop_timer = true, revoke_for_activity = false, settle_activity_cancel = true,
		is_visible = false, get_predictions = false, local_suggestion_visible = false, handle_chain_signal = false,
		get_navigation_mods = false, get_validation_mods = false, get_current_index = false, navigate = true,
		consume = false, shows_with_hotstring_rows = false,
	} },
	tooltip = { "core.ui.ui.tooltip", {
		glyph = false, has_visible_hotstring_lease = true, hide_forced = true, hide_forced_silent = true,
		is_hotstring_visible = false, is_visible = false, set_accept_callback = false,
		set_cancel_callback = false, set_on_show_callback = false, set_runtime_guard = false,
		set_timeout = false, show_stacked = true, tint = false, set_colorization_enabled = false,
		set_announcements_enabled = false, set_category_glyphs_enabled = false, set_accent_color = false,
	} },
	synthetic = { "platform.input.synthetic_input", { current_action_epoch = false, defer_after_callback = true } },
	expander = { "hotstrings.engine.expander.expander", { resolve_magic_action = false, sum_on_offer = false } },
	metrics = { "metrics.engine", { log_hotstring_dismissed = false, log_hotstring_suggested = false } },
	tone = { "ai.engine.prediction.tone_rewrite", {} },
	screen = { "ai.engine.prediction.screen_answer", {} },
	translation = { "ai.engine.prediction.selection_translation", {} },
	agent = { "ai.engine.agent.runner", { cancel_typing = false, observe_typing = false, get_runtime_setting = false } },
	utils = { "hotstrings.engine.expander.utils", { plain_text = false, tokens_from_repl = false } },
	provenance = { "diagnostics.adapters.event_provenance", { classify_with_fence = false } },
	sections = { "hotstrings.engine.catalogue.config", { resolve = false } },
	dictionary = { "dictionary.engine.dictionary_layer", { completion_wanted = false } },
}
M.PORTS = PORTS

-- Real modules reloaded with the bridge, so no earlier file's instance answers.
local RELOADED = {
	"ai.engine.bridge", "ai.engine.api.context", "core.events.timer_scheduler",
	"core.ui.ui.tooltip.preview_requests", "diagnostics.engine.hid_diagnostic_mailbox",
}

-- The bridge reads the AI module's defaults and modifier rule, both pure: loading
-- it with its backends for every scenario would cost more than the scenarios.
local core_llm = nil

local function journalled(world, name, default)
	return function(...)
		world.calls[#world.calls + 1] = { name = name, args = table.pack(...) }
		local answer = world.on[name]
		if answer then return answer(...) end
		if default then return true end
		return nil
	end
end

--- The answers of a quiet, healthy driver.
local function default_answers(world)
	return {
		["synthetic.current_action_epoch"] = function() return world.epoch end,
		["synthetic.defer_after_callback"] = function(label, callback)
			world.deferred[#world.deferred + 1] = { label = label, callback = callback }
			return true
		end,
		["engine.get_llm_enabled"] = function() return world.llm_enabled == true end,
		["engine.get_llm_runtime_setting"] = function() return false, nil end,
		["engine.has_pending_work"] = function() return false end,
		["engine.is_visible"] = function() return world.predictions ~= nil end,
		["engine.get_predictions"] = function() return world.predictions or {} end,
		["engine.local_suggestion_visible"] = function() return false end,
		["engine.handle_chain_signal"] = function() return false end,
		["engine.get_navigation_mods"] = function() return {} end,
		["engine.get_validation_mods"] = function() return {} end,
		["engine.shows_with_hotstring_rows"] = function() return false end,
		["agent.get_runtime_setting"] = function() return false, nil end,
		["tooltip.is_visible"] = function() return world.tooltip_visible == true end,
		["tooltip.is_hotstring_visible"] = function() return world.hotstring_visible == true end,
		["tooltip.set_on_show_callback"] = function(callback) world.show_tooltip = callback end,
		["tooltip.tint"] = function() return {} end,
		["utils.tokens_from_repl"] = function(raw) return { raw } end,
		["utils.plain_text"] = function(tokens) return tokens[1] end,
		["provenance.classify_with_fence"] = function() return nil, "foreign", nil, false end,
		["dictionary.completion_wanted"] = function() return false end,
	}
end

--- Adds the readings of what reached the ports and the log.
local function add_readings(world)
	--- The argument lists of every call of one port, oldest first.
	function world.calls_of(name)
		local found = {}
		for _, call in ipairs(world.calls) do if call.name == name then found[#found + 1] = call.args end end
		return found
	end
	function world.count(name) return #world.calls_of(name) end
	--- Forgets what happened so far, so a test reads one gesture alone.
	function world.clear()
		world.calls = {}
		for index = #world.lines, 1, -1 do world.lines[index] = nil end
	end
	--- The bridge's own log texts at one level; another module's lines are not its answer.
	function world.logged(level)
		local texts = {}
		for _, line in ipairs(world.lines) do
			if line.tag == "keymap.llm_bridge" and line.level == level then texts[#texts + 1] = line.text end
		end
		return texts
	end
	--- Fails unless the bridge logged one line at the level and it holds the text.
	function world.assert_logged(level, expected)
		local texts = world.logged(level)
		local all = table.concat(texts, " | ")
		helpers.assert_eq({ #texts, all:find(expected, 1, true) ~= nil }, { 1, true },
			string.format("one %s line with « %s » expected, got: %s", level, expected, all))
	end
end

--- Adds the control of the native timers.
local function add_timers(world)
	local timers = world.hs.timer.__timers
	--- The native timers armed now.
	function world.armed()
		local armed = {}
		for _, timer in ipairs(timers) do if timer.running then armed[#armed + 1] = timer end end
		return armed
	end
	--- Runs the native timers of this run-loop turn.
	function world.turn() for _, timer in ipairs(world.armed()) do timer:fire() end end
	--- Refuses every later timer while the callback runs.
	function world.without_timers(callback)
		local native = world.hs.timer.new
		world.hs.timer.new = function() return nil end
		callback()
		world.hs.timer.new = native
	end
	--- Makes the armed timers impossible to stop while the callback runs.
	function world.with_stuck_timers(callback)
		local stops = {}
		for _, timer in ipairs(world.armed()) do
			stops[timer] = timer.stop
			timer.stop = function() return false end
		end
		callback()
		for timer, stop in pairs(stops) do timer.stop = stop end
	end
end

--- Adds the gestures shared by the scenarios.
local function add_gestures(world)
	--- Closes the runtime the way a newer action does.
	function world.quarantine() world.epoch = { "newer action" } end
	--- Runs what was deferred behind the eventtap callback.
	function world.run_deferred()
		local queued = world.deferred
		world.deferred = {}
		for _, item in ipairs(queued) do item.callback() end
	end
	--- Makes the magic key resolve to one action.
	--- @param kind string "star", "autocorrect" or "literal_auto".
	--- @param fields table|nil Action fields to replace.
	--- @return table mapping The mapping, identity of the promised action.
	function world.resolve_to(kind, fields)
		local action = { kind = kind, typed = "btw", eff_repl = "by the way", eff_plain = "by the way",
			mapping = { group = "custom", star_base = "btw" } }
		for key, value in pairs(fields or {}) do action[key] = value end
		world.on["expander.resolve_magic_action"] = function()
			return { winner = action, candidates = { action }, attempts = { action } }
		end
		return action.mapping
	end
	--- Types a buffer: the state holds it and the preview is refreshed.
	function world.type(buffer)
		world.state.buffer = buffer
		world.bridge.update_preview(buffer)
	end
	--- Puts one hotstring row on screen, with its own telemetry settled.
	--- @return table mapping The mapping the row promises.
	function world.show_hotstring()
		local mapping = world.resolve_to("autocorrect")
		world.type("btw")
		world.turn()
		world.turn()
		world.on["expander.resolve_magic_action"] = nil
		helpers.assert_eq(world.count("tooltip.show_stacked"), 1, "the scenario needs a hotstring row on screen")
		world.clear()
		return mapping
	end
end

--- Installs the recording logger and every port double.
--- @param world table
--- @param without table|nil alias to the optional port functions to drop.
local function install_ports(world, without)
	for _, name in ipairs(RELOADED) do package.loaded[name] = nil end
	helpers.provide_timings()
	package.loaded["core.logger.engine.logger"], world.lines = LogFixture.new()
	for alias, port in pairs(PORTS) do
		local double = {}
		for key, default in pairs(port[2]) do double[key] = journalled(world, alias .. "." .. key, default) end
		for _, key in ipairs(without[alias] or {}) do double[key] = nil end
		world[alias], package.loaded[port[1]] = double, double
	end
	world.provenance.STATUS_UNREADABLE = "unreadable"
end

--- Builds the world of one scenario over a fresh bridge.
--- @param options table See M.with_world.
--- @return table world
local function build_world(options)
	local world = { calls = {}, deferred = {}, epoch = { "first action" }, clock_ms = 5000 }
	world.on = default_answers(world)
	install_ports(world, options.without or {})
	package.loaded["ai.engine"] = options.core or core_llm
	-- The bridge loads the registry but asks it nothing, and the harness reloads
	-- its files for each scenario: this stands in for the load alone.
	local preloaded = package.preload[REGISTRY]
	package.preload[REGISTRY] = function() return {} end
	local loaded, bridge = pcall(helpers.load_with_stubs, "ai.engine.bridge")
	package.preload[REGISTRY] = preloaded
	if not loaded then error(bridge, 0) end
	world.bridge = bridge
	if not options.core then core_llm = package.loaded["ai.engine"] end
	world.hs = rawget(_G, "hs")
	world.scheduler = package.loaded["core.events.timer_scheduler"]
	world.hs.timer.absoluteTime = function() return world.clock_ms * 1000000 end
	world.hs.timer.secondsSinceEpoch = function() return world.clock_ms / 1000 end
	world.state = { buffer = "text ", mappings = {}, preview_providers = {}, magic_key = "★",
		start_is_word_boundary = true, no_rescan_until = 0, lifecycle_generation = 1 }
	require("ai.engine.api.context").seed(world.state, options.context or "some text ", "")
	add_readings(world)
	add_timers(world)
	add_gestures(world)
	-- What the loaded modules armed for themselves is no part of a scenario.
	for index = #world.hs.timer.__timers, 1, -1 do world.hs.timer.__timers[index] = nil end
	return world
end

--- Runs a callback, then restores every module and the native global.
--- @param callback function
function M.isolated(callback)
	local loaded, native = {}, rawget(_G, "hs")
	for name, module in pairs(package.loaded) do loaded[name] = module end
	local ok, err = xpcall(callback, debug.traceback)
	for name in pairs(package.loaded) do if loaded[name] == nil then package.loaded[name] = nil end end
	for name, module in pairs(loaded) do package.loaded[name] = module end
	_G.hs = native
	if not ok then error(err, 0) end
end

--- Runs one scenario over a fresh bridge.
--- @param callback function Receives the world.
--- @param options table|nil init = false leaves the bridge uninitialised; without =
---   { alias = { keys } } drops optional port functions; context seeds the AI text;
---   core replaces the AI module.
function M.with_world(callback, options)
	options = options or {}
	M.isolated(function()
		local world = build_world(options)
		if options.init ~= false then
			helpers.assert_eq(world.bridge.init(world.state, {}), true, "the bridge must start")
		end
		world.clear()
		callback(world)
	end)
end

return M
