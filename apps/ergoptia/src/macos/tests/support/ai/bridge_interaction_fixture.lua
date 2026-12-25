--- tests/support/ai/bridge_interaction_fixture.lua

--- ==============================================================================
--- MODULE: Bridge Interaction Fixture
--- DESCRIPTION:
--- The real AI bridge over recording ports, for the tests of what a key, an
--- acceptance, a reset or a request makes it do. The timer scheduler, the
--- independent AI context, the text splice, the overlap rule and the modifier
--- rule are the real ones; only the surfaces around the bridge (engine, tooltip,
--- synthetic input, expander, telemetry, agent, answers) are doubles.
---
--- Every call reaching a double is appended to one journal, so a test reads the
--- exact arguments and the order across ports. The answer of a port is set by
--- world.on[port] and defaults to what the real port returns on success.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local M = {}

-- The runner is Lua 5.4; the packed argument lists keep their nils.
local pack, unpack_list = table.pack, table.unpack

-- What each double stands for. The name of a journal entry is "<alias>.<key>".
local PORTS = {
	engine = { module = "ai.engine.prediction.engine", keys = {
		init = true, reset = true, consume = false, arm_chain = true, handle_chain_signal = false,
		is_visible = false, get_predictions = false, local_suggestion_visible = false,
		get_navigation_mods = false, get_validation_mods = false, get_current_index = false, navigate = true,
		perform_check = false, request_manual_prediction = true, test_prediction = true,
		request_prompt_prediction = true, toggle_live_prompt = true, start_live_prompt = true,
		stop_live_prompt = true, get_live_prompt = false, start_timer = true, start_timer_word_end = true,
		stop_timer = true, get_llm_enabled = false, get_llm_runtime_setting = false, set_runtime_guard = false,
		has_pending_work = false,
	} },
	tooltip = { module = "core.ui.ui.tooltip", keys = {
		is_visible = false, is_hotstring_visible = false, hide_forced = true, hide_forced_silent = true,
		set_runtime_guard = false, set_accept_callback = false, set_cancel_callback = false,
		set_on_show_callback = false, set_timeout = false, show_stacked = true, tint = false, glyph = false,
		has_visible_hotstring_lease = false,
	} },
	synthetic = { module = "platform.input.synthetic_input", keys = {
		current_action_epoch = false, defer_after_callback = true, on_complete = false,
		emit_loopback_key_stroke = true,
	} },
	expander = { module = "hotstrings.engine.expander.expander", keys = {
		perform_text_replacement = true, resolve_magic_action = false,
	} },
	metrics = { module = "metrics.engine", keys = {
		log_hotstring_dismissed = false, log_hotstring_suggested = false, log_llm_accepted = false,
	} },
	tone = { module = "ai.engine.prediction.tone_rewrite", keys = { step = true } },
	screen = { module = "ai.engine.prediction.screen_answer", keys = { run = true } },
	translation = { module = "ai.engine.prediction.selection_translation", keys = { run = true } },
	agent = { module = "ai.engine.agent.runner", keys = {
		cancel_typing = false, observe_typing = false, run_selection = true, run_command = true, toggle_auto = true,
	} },
	utils = { module = "hotstrings.engine.expander.utils", keys = {
		emit_text = false, resolve_prediction_overlap = false, plain_text = false, tokens_from_repl = false,
	} },
	provenance = { module = "diagnostics.adapters.event_provenance", keys = { classify_with_fence = false } },
	dictionary = { module = "dictionary.engine.dictionary_layer", keys = { completion_wanted = false } },
}
M.PORTS = PORTS

-- Read by the bridge as constants; the real values, checked by the contract case.
M.PROVENANCE_STATUSES = {
	STATUS_OWNED = "owned", STATUS_FOREIGN = "foreign", STATUS_UNREADABLE = "unreadable",
}

-- The modules reloaded with the bridge, so no earlier file's instance answers.
local RELOADED = {
	"ai.engine.bridge", "ai.engine.api.context", "ai.engine.context_limit", "ai.engine.policy.context_buffer",
	"core.events.timer_scheduler", "core.text.engine.utils_core", "core.lifecycle.engine.init_guard",
	"core.ui.ui.tooltip.preview_requests", "hotstrings.engine.catalogue.config", "layouts.engine.utils",
	"platform.input.keycodes",
}

-- The bridge reads two pure things of the AI module: its default state and its
-- modifier rule. One private instance serves every world; loading it and its
-- backends again for each scenario costs more than the scenarios themselves.
local core_llm = nil

--- Runs a function, then gives every global it changed back: the package cache
--- slot by slot, modules it loaded included, and the hs global.
--- @param fn function
--- @return ... What fn returned; its error is raised again.
local function restoring_globals(fn)
	local native, cached = rawget(_G, "hs"), {}
	for name, module in pairs(package.loaded) do cached[name] = module end
	local outcome = pack(xpcall(fn, debug.traceback))
	local touched = {}
	for name in pairs(package.loaded) do touched[name] = true end
	for name in pairs(cached) do touched[name] = true end
	for name in pairs(touched) do package.loaded[name] = cached[name] end
	_G.hs = native
	if outcome[1] then return unpack_list(outcome, 2, outcome.n) end
	error(outcome[2], 0)
end

--- Builds one double: each key journals its call, then answers world.on's
--- function or the default of a successful call.
local function make_double(world, alias, port)
	local double = {}
	for key, default in pairs(port.keys) do
		local name = alias .. "." .. key
		double[key] = function(...)
			local arguments = pack(...)
			world.calls[#world.calls + 1] = { name = name, args = arguments }
			local answer = world.on[name]
			if answer then return answer(...) end
			if default == true then return true end
			return nil
		end
	end
	for _, key in ipairs(world.options.without and world.options.without[alias] or {}) do double[key] = nil end
	return double
end

--- The answers a quiet, healthy driver gives before a scenario changes them.
local function default_answers(world)
	local shared_utils = require("layouts.engine.utils")
	return {
		["synthetic.current_action_epoch"] = function() return world.epoch end,
		["engine.is_visible"] = function() return world.predictions ~= nil end,
		["engine.get_predictions"] = function() return world.predictions or {} end,
		["engine.local_suggestion_visible"] = function() return false end,
		["engine.handle_chain_signal"] = function() return false end,
		["engine.get_navigation_mods"] = function() return world.navigation_mods end,
		["engine.get_validation_mods"] = function() return world.validation_mods end,
		["engine.get_current_index"] = function() return world.current_index end,
		["engine.consume"] = function(index)
			local list = world.predictions or {}
			return list[index], list[index] and list or nil
		end,
		["engine.get_llm_enabled"] = function() return false end,
		["engine.get_llm_runtime_setting"] = function() return false, nil end,
		["engine.has_pending_work"] = function() return false end,
		["tooltip.is_visible"] = function() return world.tooltip_visible == true end,
		["tooltip.is_hotstring_visible"] = function() return world.hotstring_visible == true end,
		["tooltip.set_on_show_callback"] = function(callback) world.show_tooltip = callback end,
		["tooltip.set_accept_callback"] = function(callback) world.accept_from_tooltip = callback end,
		["tooltip.set_cancel_callback"] = function(callback) world.cancel_from_tooltip = callback end,
		["tooltip.tint"] = function() return {} end,
		["tooltip.has_visible_hotstring_lease"] = function() return true end,
		["synthetic.defer_after_callback"] = function(label, callback)
			world.deferred[#world.deferred + 1] = { label = label, callback = callback }
			return true
		end,
		["synthetic.on_complete"] = function(_, callback) world.complete = callback end,
		["expander.perform_text_replacement"] = function(_, emit_action, buffer_action)
			emit_action()
			buffer_action()
			return true, world.transaction
		end,
		["utils.emit_text"] = function(text) return utf8.len(text), text, text end,
		["utils.resolve_prediction_overlap"] = shared_utils.resolve_prediction_overlap,
		["utils.plain_text"] = shared_utils.plain_text,
		["utils.tokens_from_repl"] = shared_utils.tokens_from_repl,
		["provenance.classify_with_fence"] = function() return nil, "foreign", nil, false end,
		["dictionary.completion_wanted"] = function() return false end,
	}
end

--- The state a started keymap shares with the bridge.
local function make_state(context, buffer)
	local state = {
		buffer = buffer, mappings = {}, groups = {}, preview_providers = {}, magic_key = "★",
		start_is_word_boundary = true, no_rescan_until = 0, lifecycle_generation = 1,
		is_repeat_feature_enabled = function() return false end,
	}
	require("ai.engine.api.context").seed(state, context, "")
	return state
end

--- Adds the readings of what the bridge did.
local function add_readings(world)
	--- The argument lists of every call of one port, oldest first.
	function world.calls_of(name)
		local found = {}
		for _, call in ipairs(world.calls) do
			if call.name == name then found[#found + 1] = call.args end
		end
		return found
	end
	function world.count(name) return #world.calls_of(name) end
	--- The names of the listed ports' calls, in the order they arrived.
	function world.order(...)
		local wanted, names = {}, {}
		for _, name in ipairs({ ... }) do wanted[name] = true end
		for _, call in ipairs(world.calls) do
			if wanted[call.name] then names[#names + 1] = call.name end
		end
		return names
	end
	--- Forgets what happened so far, so a test reads one gesture alone.
	function world.clear()
		for index = #world.calls, 1, -1 do world.calls[index] = nil end
		for index = #world.lines, 1, -1 do world.lines[index] = nil end
	end
	--- The texts the bridge itself logged at one level.
	function world.logged(level)
		local texts = {}
		for _, line in ipairs(world.lines) do
			if line.level == level and line.tag == "keymap.llm_bridge" then texts[#texts + 1] = line.text end
		end
		return texts
	end
	--- Asserts exactly one line of the level, holding the text.
	function world.assert_logged(level, expected)
		local texts = world.logged(level)
		helpers.assert_eq(#texts, 1, "expected one " .. level .. " line, got: " .. table.concat(texts, " | "))
		helpers.assert_true(texts[1]:find(expected, 1, true) ~= nil,
			"expected '" .. expected .. "' in: " .. texts[1])
	end
	--- Asserts the one dismissal row a shown hotstring leaves.
	function world.assert_dismissal_recorded()
		local rows = world.calls_of("metrics.log_hotstring_dismissed")
		helpers.assert_eq(#rows, 1, "one shown hotstring is dismissed once")
		helpers.assert_eq({ rows[1].n, rows[1][1], rows[1][2], rows[1][3], rows[1][4] },
			{ 4, nil, "btw", "by the way", "autocorrect" })
	end
end

--- Adds the native timers a scenario fires, counts or refuses.
local function add_timers(world)
	--- Runs the armed native timers of this run-loop turn.
	function world.turn()
		local due = {}
		for _, timer in ipairs(world.hs.timer.__timers) do
			if timer.running then due[#due + 1] = timer end
		end
		for _, timer in ipairs(due) do timer:fire() end
	end
	--- How many native timers are armed.
	function world.armed_timers()
		local count = 0
		for _, timer in ipairs(world.hs.timer.__timers) do
			if timer.running then count = count + 1 end
		end
		return count
	end
	--- Every later timer is refused by the system, as hs.timer.new returning nil.
	--- @return function restore Gives the native constructor back.
	function world.refuse_timers()
		local native = world.hs.timer.new
		world.hs.timer.new = function() return nil end
		return function() world.hs.timer.new = native end
	end
	--- The armed timers can no longer be stopped by the system.
	--- @return function release Lets them stop again.
	function world.refuse_timer_stops()
		local held = {}
		for _, timer in ipairs(world.hs.timer.__timers) do
			if timer.running then held[#held + 1] = { timer = timer, stop = timer.stop }; timer.stop = function() return false end end
		end
		return function()
			for _, entry in ipairs(held) do entry.timer.stop = entry.stop end
		end
	end
end

--- Adds the gestures: a newer action, a run-loop turn, a hotstring on screen.
local function add_gestures(world)
	--- Closes the runtime the way a newer action does: another epoch is current.
	function world.quarantine() world.epoch = { "newer action" } end
	--- Runs what was deferred behind the eventtap callback.
	function world.run_deferred()
		local queued = world.deferred
		world.deferred = {}
		for _, item in ipairs(queued) do item.callback() end
	end
	--- Puts one hotstring row on screen, so the bridge owns a dismissal record.
	--- @param mapping table|nil Fields of the winning mapping (is_private…).
	--- @return table winner The mapping, which is also the identity of the promised action.
	function world.show_hotstring(mapping)
		local winner = { group = "custom" }
		for key, value in pairs(mapping or {}) do winner[key] = value end
		world.on["expander.resolve_magic_action"] = function()
			local action = { kind = "autocorrect", typed = "btw", eff_repl = "by the way",
				eff_plain = "by the way", mapping = winner }
			return { winner = action, candidates = { action } }
		end
		world.state.buffer = "btw"
		world.bridge.update_preview("btw")
		world.turn()
		-- The suggestion's own telemetry waits one more turn.
		world.turn()
		world.on["expander.resolve_magic_action"] = nil
		helpers.assert_eq(world.count("tooltip.show_stacked"), 1, "the scenario needs a hotstring row on screen")
		world.clear()
		return winner
	end
end

--- Runs one scenario over a fresh bridge, then restores every global.
--- @param callback function Receives the world.
--- @param options table|nil { init = false to leave the bridge uninitialised;
---   without = { alias = { keys } } drops optional port functions; buffer; context; }.
function M.with_world(callback, options)
	options = options or {}
	return restoring_globals(function()
		local world = {
			options = options, calls = {}, on = {}, deferred = {}, epoch = { "first action" },
			transaction = { "transaction" }, navigation_mods = {}, validation_mods = {}, current_index = 1,
		}
		for _, name in ipairs(RELOADED) do package.loaded[name] = nil end
		package.loaded["core.logger.engine.logger"], world.lines = LogFixture.new()
		world.on = default_answers(world)
		for alias, port in pairs(PORTS) do
			world[alias] = make_double(world, alias, port)
			package.loaded[port.module] = world[alias]
		end
		for key, value in pairs(M.PROVENANCE_STATUSES) do world.provenance[key] = value end
		package.loaded["ai.engine"] = core_llm
		world.bridge = helpers.load_with_stubs("ai.engine.bridge")
		core_llm = package.loaded["ai.engine"]
		world.hs = rawget(_G, "hs")
		world.scheduler = package.loaded["core.events.timer_scheduler"]
		world.hs.timer.absoluteTime = function() return 0 end
		world.hs.timer.secondsSinceEpoch = function() return 0 end
		world.state = make_state(options.context or "some text ", options.buffer or "text ")
		world.defaults = { preview_star_enabled = true, preview_autocorrect_enabled = true }
		add_readings(world)
		add_timers(world)
		add_gestures(world)
		-- What the loaded modules armed for themselves is no part of a scenario.
		for index = #world.hs.timer.__timers, 1, -1 do world.hs.timer.__timers[index] = nil end
		if options.init ~= false then
			helpers.assert_eq(world.bridge.init(world.state, world.defaults), true, "the bridge must start")
			world.clear()
		end
		return callback(world)
	end)
end

return M
