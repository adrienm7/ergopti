--- tests/support/ai/bridge_refresh_fixture.lua

--- ==============================================================================
--- MODULE: Bridge Refresh Fixture
--- DESCRIPTION:
--- The real ai/engine/bridge.lua over ports that record what reaches them, for
--- the tests of one preview refresh: what it asks, what it draws, what it arms
--- and what it says when a port refuses.
---
--- FEATURES & RATIONALE:
--- 1. A clock the scenario moves: deadlines are compared to the microsecond,
---    so a test places the instant exactly on either side of a boundary.
--- 2. Every timer and deferral stays queued until the scenario runs it, as the
---    native runloop does after the eventtap callback has returned.
--- 3. The log is formatted for real, so a record whose arguments do not match
---    its format fails here as it would in production.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

-- Pure and heavy: kept across the scenarios instead of being read by each.
require("core.text.engine.utils_core")

local M = {}

-- Everything replaced by a double, plus the bridge under test itself.
local MODULES = {
	"ai.engine", "ai.engine.agent.runner", "ai.engine.bridge", "ai.engine.prediction.engine",
	"core.events.timer_scheduler", "core.timing.engine.timings", "core.logger.engine.logger", "core.ui.ui.tooltip",
	"core.ui.ui.tooltip.preview_requests", "diagnostics.engine.hid_diagnostic_mailbox",
	"dictionary.engine.dictionary_layer", "hotstrings.engine.catalogue.config",
	"hotstrings.engine.catalogue.personal_info_fields", "hotstrings.engine.expander.expander",
	"metrics.engine", "metrics.engine.perf.phase_stats", "platform.input.synthetic_input",
	-- Real, but they capture one of the doubles when they load.
	"ai.engine.prediction.screen_answer", "ai.engine.prediction.selection_translation",
	"ai.engine.prediction.tone_rewrite",
}

local function done() return true end

--- Answers a scripted port: a function is run, any other value is returned.
--- @param script any
--- @param ... any Arguments of the port call.
--- @return any
local function answer(script, ...)
	if type(script) == "function" then return script(...) end
	return script
end



-- ===========================
-- ===== 1) Port doubles =====
-- ===========================

--- A scheduler in the native order: a handle settles, then its callback runs.
local function install_scheduler(world)
	local scheduler = { hotstring_time = function() return world.now end }
	local function settle(handle)
		handle.timer = nil
		for index, armed in ipairs(world.timers) do
			if armed == handle then table.remove(world.timers, index); break end
		end
		local observers = handle.observers
		handle.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	function scheduler.after(delay, callback)
		if world.timer_refusal ~= nil then return answer(world.timer_refusal), false end
		local handle = { timer = {}, delay = delay, observers = {} }
		handle.run = function() settle(handle); callback() end
		world.timers[#world.timers + 1] = handle
		return handle, true
	end
	function scheduler.cancel(handle)
		if world.cancel_refused then return false end
		if handle.timer then settle(handle) end
		return true
	end
	function scheduler.onSettled(handle, observer)
		if handle.timer == nil then observer() else handle.observers[#handle.observers + 1] = observer end
		return true
	end
	package.loaded["core.events.timer_scheduler"] = scheduler
end

local function install_engine(world)
	local function record(name, fallback)
		return function(...)
			world.calls[#world.calls + 1] = { name = name, n = select("#", ...), ... }
			local script = world.engine[name]
			if script == nil then return fallback end
			return answer(script, ...)
		end
	end
	package.loaded["ai.engine.prediction.engine"] = {
		init = done, set_runtime_guard = done,
		get_llm_enabled = function() return world.llm_enabled end,
		stop_timer = record("stop_timer", true),
		start_timer = record("start_timer", true),
		start_timer_word_end = record("start_timer_word_end", true),
		reset = record("reset", true),
		show_local_suggestion = record("show_local_suggestion", true),
		shows_with_hotstring_rows = function() return answer(world.shown_together) end,
	}
	package.loaded["ai.engine"] = {
		DEFAULT_STATE = { llm_after_hotstring = world.chain ~= false, llm_reset_on_nav = true } }
	package.loaded["ai.engine.agent.runner"] = {
		observe_typing = function(text)
			world.observed[#world.observed + 1] = text or "<nil>"
			return answer(world.agent)
		end,
	}
end

local function install_tooltip(world)
	package.loaded["core.ui.ui.tooltip"] = {
		set_runtime_guard = done, set_accept_callback = done, set_cancel_callback = done,
		set_on_show_callback = function(callback) world.on_show = callback end,
		hide = done, hide_forced = done, hide_forced_silent = done,
		is_visible = function() return world.visible == true end,
		set_timeout = function(seconds) world.timeouts[#world.timeouts + 1] = seconds end,
		tint = function(key) return { key = key } end,
		glyph = function(key) return "glyph:" .. key, "name:" .. key end,
		has_visible_hotstring_lease = function(token)
			if token == nil then return false end
			for _, row in ipairs(world.on_screen or {}) do
				if row.lease_token == token then return true end
			end
			return false
		end,
		show_stacked = function(rows, enabled)
			world.draws[#world.draws + 1] = { rows = rows, enabled = enabled }
			local shown = true
			if world.paint ~= nil then shown = answer(world.paint, rows) end
			world.on_screen = shown == true and rows or nil
			return shown
		end,
	}
	package.loaded["core.ui.ui.tooltip.preview_requests"] = nil
end

local function install_hotstrings(world)
	package.loaded["hotstrings.engine.expander.expander"] = {
		resolve_magic_action = function(buffer, gate)
			world.resolved[#world.resolved + 1] = buffer
			return answer(world.resolution, buffer, gate)
		end,
		sum_on_offer = function() return world.sum end,
		apply_sum = function(sum)
			world.applied[#world.applied + 1] = { sum = sum }
			return world.apply_result
		end,
		apply_dictionary_completion = function(completion, shown_buffer)
			world.applied[#world.applied + 1] = { completion = completion, buffer = shown_buffer }
			return world.apply_result
		end,
	}
	package.loaded["hotstrings.engine.catalogue.config"] = {
		resolve = function(group, section) return answer(world.section_config, group, section) end,
	}
	package.loaded["dictionary.engine.dictionary_layer"] = {
		completion_wanted = function() return world.completion_wanted == true end,
		completion_for = function(buffer, at_word_start)
			world.completions[#world.completions + 1] = { buffer = buffer, at_word_start = at_word_start }
			return answer(world.completion)
		end,
	}
	package.loaded["diagnostics.engine.hid_diagnostic_mailbox"] = {
		report_preview_provider_failure = function(index)
			world.provider_failures[#world.provider_failures + 1] = index
			return true
		end,
	}
end

local function install_platform(world)
	package.loaded["platform.input.synthetic_input"] = {
		current_action_epoch = function()
			if world.epoch_error then error(world.epoch_error, 0) end
			return world.epoch
		end,
		defer_after_callback = function(label, callback)
			if world.deferral ~= nil then return answer(world.deferral) end
			world.deferred[#world.deferred + 1] = { label = label, run = callback }
			return true
		end,
	}
	local function telemetry(name)
		return function(app, trigger, replacement, kind)
			world.telemetry[#world.telemetry + 1] =
				{ name = name, app = app, trigger = trigger, replacement = replacement, kind = kind }
			if world.telemetry_error then error(world.telemetry_error, 0) end
		end
	end
	package.loaded["metrics.engine"] = {
		log_hotstring_suggested = telemetry("suggested"), log_hotstring_dismissed = telemetry("dismissed") }
	-- Each reading is a distinct stamp, so a phase closed with another phase's
	-- start is told apart.
	package.loaded["metrics.engine.perf.phase_stats"] = {
		now = function() world.stamp = world.stamp + 1; return world.stamp end,
		stop = function(name, started)
			world.phases[#world.phases + 1] = name .. "@" .. tostring(started)
			return 0
		end,
	}
end



-- ======================
-- ===== 2) Actions =====
-- ======================

--- One action of the expander's prospective ledger.
--- @param kind string "autocorrect", "literal_auto" or "star".
--- @param text string Replacement, which is also its plain text.
--- @param mapping table|nil Fields of the registry mapping.
--- @param fields table|nil Fields overriding the action's own.
--- @return table
function M.action(kind, text, mapping, fields)
	local action = { mapping = mapping or {}, kind = kind, eff_plain = text, eff_repl = text, typed = "typed" }
	for name, value in pairs(fields or {}) do action[name] = value end
	return action
end

--- The ledger resolve_magic_action answers, its first action winning by default.
--- @param candidates table[] Actions.
--- @param winner table|nil
--- @return table
function M.ledger(candidates, winner)
	return { winner = winner or candidates[1], candidates = candidates, attempts = candidates }
end



-- ====================
-- ===== 3) World =====
-- ====================

--- Gives the world the questions and the steps every scenario uses.
--- @param world table
--- @param lines table The recorded log.
local function add_steps(world, lines)
	--- How many times one engine call was made.
	function world.count(name)
		local count = 0
		for _, call in ipairs(world.calls) do if call.name == name then count = count + 1 end end
		return count
	end
	--- The engine calls that armed a timer, spelled "chain:<delay>/<arguments>" or "word_end/<arguments>".
	function world.armed()
		local armed = {}
		for _, call in ipairs(world.calls) do
			if call.name == "start_timer" then armed[#armed + 1] = string.format("chain:%.4f/%d", call[1], call.n) end
			if call.name == "start_timer_word_end" then armed[#armed + 1] = "word_end/" .. call.n end
		end
		return table.concat(armed, " ")
	end
	--- The bridge's records of one level whose text contains a fragment.
	function world.logged(level, fragment)
		local found = {}
		for _, line in ipairs(lines) do
			if line.level == level and line.tag == "keymap.llm_bridge" and line.text:find(fragment, 1, true) then
				found[#found + 1] = line.text
			end
		end
		return found
	end
	--- Drops everything recorded so far, so a scenario reads only its own.
	function world.forget()
		for index = #lines, 1, -1 do lines[index] = nil end
		world.phases, world.stamp = {}, 0
		world.telemetry, world.calls, world.draws, world.resolved, world.timeouts = {}, {}, {}, {}, {}
	end
	--- Refreshes the preview for a buffer the state holds too.
	function world.type(buffer)
		world.state.buffer = buffer
		world.bridge.update_preview(buffer)
	end
	--- Runs the timers armed so far, once each, in order.
	function world.tick()
		local due = {}
		for index, handle in ipairs(world.timers) do due[index] = handle end
		for _, handle in ipairs(due) do if handle.timer then handle.run() end end
	end
	--- Runs the work queued behind the eventtap callback.
	function world.drain_deferred()
		local due = world.deferred
		world.deferred = {}
		for _, item in ipairs(due) do item.run() end
	end
	--- The rows of the last draw.
	function world.rows() return world.draws[#world.draws].rows end
end

--- Loads a fresh bridge over the doubles and hands its world to the scenario.
local function run(options, scenario)
	local world = {
		now = 100, epoch = {}, llm_enabled = false, engine = {}, timers = {}, deferred = {},
		calls = {}, observed = {}, timeouts = {}, draws = {}, resolved = {}, applied = {}, completions = {},
		provider_failures = {}, telemetry = {}, phases = {}, stamp = 0, apply_result = true,
	}
	for name, value in pairs(options) do world[name] = value end
	helpers.provide_timings()
	local logger, lines = LogFixture.new()
	package.loaded["core.logger.engine.logger"] = logger
	for _, install in ipairs({ install_scheduler, install_engine, install_tooltip, install_hotstrings,
		install_platform }) do install(world) end
	world.bridge = helpers.load_with_stubs("ai.engine.bridge")
	world.state = {
		buffer = "word", mappings = {}, groups = {}, magic_key = "★", no_rescan_until = 0,
		preview_providers = {}, start_is_word_boundary = true,
	}
	for name, value in pairs(options.state or {}) do world.state[name] = value end
	require("ai.engine.api.context").seed(world.state, options.ai_text or "one word ", "")
	add_steps(world, lines)
	if not options.uninitialised then
		helpers.assert_true(world.bridge.init(world.state, options.keymap or {}), "the bridge must initialise")
		-- Loading and initialising left their own records behind.
		world.forget()
	end
	scenario(world)
end

--- Runs one scenario over a fresh bridge.
--- @param options table|nil World fields, `state` fields and `keymap` defaults;
---   `uninitialised` leaves M.init() to the scenario.
--- @param scenario function Receives the world.
function M.with(options, scenario)
	-- A module first loaded here captured the doubles: it must not outlive them.
	local before = {}
	for name in pairs(package.loaded) do before[name] = true end
	local ok, failure = xpcall(helpers.with_stub_scope, debug.traceback, MODULES,
		function() run(options or {}, scenario) end)
	for name in pairs(package.loaded) do
		if not before[name] then package.loaded[name] = nil end
	end
	if not ok then error(failure, 0) end
end

--- Runs a scenario after a committed suggestion, so a reset that ends the
--- preview for good is told from one that only makes room for the next: the
--- first records the dismissal of "earlier".
--- @param options table|nil As for M.with.
--- @param scenario function Receives the world, its records emptied.
function M.after_a_suggestion(options, scenario)
	M.with(options, function(world)
		world.resolution = M.ledger({ M.action("star", "earlier", { star_base = "earlier" }) })
		world.type("earlier")
		world.tick()
		world.tick()
		helpers.assert_eq(#world.telemetry, 1)
		world.forget()
		scenario(world)
	end)
end

--- The telemetry records, "<name>:<trigger>", once every queued write has run.
--- @param world table
--- @return string[]
function M.recorded(world)
	world.tick()
	local names = {}
	for index, record in ipairs(world.telemetry) do names[index] = record.name .. ":" .. record.trigger end
	return names
end

return M
