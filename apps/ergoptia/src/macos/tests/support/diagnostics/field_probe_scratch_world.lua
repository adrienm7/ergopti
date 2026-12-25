--- tests/support/diagnostics/field_probe_scratch_world.lua

--- ==============================================================================
--- MODULE: Field Probe Scratch Typing Test World
--- DESCRIPTION:
--- Runs the scratch typing port of diagnostics/adapters/field_probe_ports.lua
--- over scripted system pieces and a virtual clock, and records what it did.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "diagnostics.adapters.field_probe_ports"

local MODULES = {
	"core.logger.engine.logger", MODULE, "core.events.timer_scheduler", "core.ui.adapters.own_window",
	"platform.input.synthetic_input", "core.ui.ui.builder", "hotstrings.engine.expander",
	"diagnostics.engine.field_run.selftest", "hotstrings.engine.expander.utils", "core.i18n.engine.i18n",
	"core.ui.adapters.webview_channel", "hotstrings.engine.expander.selftest_gate",
	"ai.engine.prediction.engine",
}

local OWN_PID, OTHER_PID, WINDOW = 1234, 555, 99
M.OWN_PID, M.WINDOW = OWN_PID, WINDOW

--- A scheduler over a virtual clock; drain() fires the earliest timer until none is left.
local function virtual_clock(result)
	local queue, clock = {}, { now = 0 }
	clock.scheduler = {
		after = function(seconds, fn)
			local entry = { at = clock.now + seconds, seconds = seconds, fn = fn, order = #result.delays + 1 }
			queue[#queue + 1] = entry
			result.delays[#result.delays + 1] = seconds
			return entry
		end,
		cancel = function(entry)
			entry.cancelled = true
			result.cancelled = result.cancelled or {}
			result.cancelled[#result.cancelled + 1] = entry.seconds
		end,
	}
	function clock.drain()
		while #queue > 0 do
			table.sort(queue, function(a, b)
				if a.at ~= b.at then return a.at < b.at end
				return a.order < b.order
			end)
			local entry = table.remove(queue, 1)
			clock.now = entry.at
			if not entry.cancelled then entry.fn() end
		end
	end
	return clock
end

--- Doubles of the logger, translations and selftest publication.
local function install_driver(world, result)
	local logger = helpers.make_logger_stub()
	logger.error = function(...) result.errors[#result.errors + 1] = { ... } end
	logger.info = function(...) result.infos[#result.infos + 1] = { ... } end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["hotstrings.engine.expander.selftest_gate"] = world.gate
	package.loaded["diagnostics.engine.field_run.selftest"] = {
		publish = function(window_id)
			if world.publish_error then error("another window is published", 0) end
			result.published = window_id
			return 7
		end,
		retract = function(generation)
			result.retracted = generation
			if world.retract_error then error("not yours", 0) end
		end,
	}
end

--- Doubles of the keymap taps, its classification and the key injection.
local function install_keymap(world, result, clock)
	if world.context then
		result.polls = 0
		package.loaded["hotstrings.engine.expander.utils"] = { selftest_window_context = function()
			result.polls = result.polls + 1
			return world.context(result.polls)
		end }
	end
	package.loaded["hotstrings.engine.expander"] = { tap_states = function()
		if world.tap_states then return world.tap_states(#result.emitted) end
		return { started = true, taps = { { name = "keyDown", state = "enabled" },
			{ name = "loopbackKeyUp", state = "enabled" } } }
	end }
	package.loaded["platform.input.synthetic_input"] = { emit_selftest_key_stroke = function(modifiers, key)
		result.modifiers = modifiers
		result.emitted[#result.emitted + 1] = key
		result.key_times[#result.key_times + 1] = clock.now
		if world.on_key then world.on_key(#result.emitted, result) end
		if world.emit then return world.emit(#result.emitted) end
		return true
	end }
end

--- The web view double, which records what the port asks of it.
local function web_view(world, result, clock)
	local view = {}
	result.view = view
	view.windowCallback = function(self, fn) result.window_callback = fn; return self end
	view.windowTitle = function(self) return self end
	view.allowTextEntry = function(self, allowed) result.text_entry = allowed; return self end
	view.html = function(self, html) result.html = html; return self end
	view.show = function(self) result.shown_at = clock.now; return self end
	view.delete = function() result.deleted = (result.deleted or 0) + 1 end
	view.evaluateJavaScript = function(_, script, fn)
		result.reads[#result.reads + 1] = script
		if world.field_text then return fn(world.field_text(#result.reads, result)) end
		return fn(table.concat(result.emitted))
	end
	return view
end

--- Doubles of the window owners: own window, chrome, focus and page channel.
local function install_window(world, result, clock)
	package.loaded["core.ui.adapters.own_window"] = { for_webview = function()
		if world.no_own_window then return nil end
		return { id = function() return WINDOW end }
	end }
	package.loaded["core.ui.ui.builder"] = {
		force_focus = function(view, activate)
			result.forced[#result.forced + 1] = { view == result.view, activate, clock.now }
			if not world.silent_focus then result.window_callback("focusChange", nil, true) end
		end,
		window_chrome_steps = function()
			return { { apply = function() result.steps = result.steps + 1 end },
				{ apply = function() result.steps = result.steps + 10 end } }
		end,
	}
	package.loaded["core.ui.adapters.webview_channel"] = { new = function(name)
		result.bridge = name
		if world.no_channel then return nil end
		return { setCallback = function(_, fn)
			if fn == nil then result.channel_released = true else result.page_message = fn end
		end }
	end }
end

--- The application, screen and clock readings of the hs table.
local function system(world, result, clock)
	local function app(pid, name)
		return { pid = function() return pid end, activate = function() result.activated = name end }
	end
	local own = app(OWN_PID, "own")
	local previous = world.previous ~= false and app(OTHER_PID, "previous") or nil
	local asked, focus_reads = 0, 0
	local view = web_view(world, result, clock)
	return {
		processInfo = { processID = OWN_PID },
		application = { frontmostApplication = function()
			asked = asked + 1
			if asked == 1 then return previous end
			if result.deleted then
				if world.after_close ~= nil then return world.after_close and app(world.after_close, "x") or nil end
				return previous
			end
			if world.front_is_other and world.front_is_other(result) then return previous end
			return own
		end },
		window = { focusedWindow = function()
			focus_reads = focus_reads + 1
			local id = WINDOW
			if world.focused then id = world.focused(focus_reads) end
			return id and { id = function() return id end } or nil
		end },
		screen = { mainScreen = function()
			return { frame = function() return { x = 100, y = 50, w = 800, h = 600 } end }
		end },
		webview = { new = function(frame, preferences)
			if world.open_error then error("no web view", 0) end
			result.frame, result.preferences = frame, preferences
			return view
		end },
		timer = { absoluteTime = function() return math.floor(clock.now * 1e9 + 0.5) end },
	}
end

--- Runs scratch_typing until no timer is left.
--- @param world table Script: keys, options, context, focused, emit, publish_error,
---   retract_error, open_error, no_channel, previous, after_close, tap_states,
---   on_key, field_text, gate.
--- @return table result What the port did.
function M.run(world)
	local result = { errors = {}, infos = {}, delays = {}, key_times = {}, emitted = {}, reads = {},
		forced = {}, steps = 0, outcomes = 0 }
	helpers.with_stub_scope(MODULES, function()
		local clock = virtual_clock(result)
		package.loaded["core.events.timer_scheduler"] = clock.scheduler
		result.scheduler = clock.scheduler
		install_driver(world, result)
		install_keymap(world, result, clock)
		install_window(world, result, clock)
		_G.hs = system(world, result, clock)
		package.loaded[MODULE] = nil
		require(MODULE).new().scratch_typing(world.keys or { "a" }, function(outcome)
			result.outcome = outcome
			result.outcomes = result.outcomes + 1
			result.answered_at = clock.now
		end, world.options)
		clock.drain()
	end)
	return result
end

--- Asserts two times within a microsecond.
function M.near(actual, expected, message)
	helpers.assert_true(type(actual) == "number" and math.abs(actual - expected) < 1e-3,
		(message or "time") .. ": expected " .. expected .. ", got " .. tostring(actual))
end

return M
