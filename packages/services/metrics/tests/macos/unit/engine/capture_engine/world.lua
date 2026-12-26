--- tests/unit/metrics/engine/capture_engine/world.lua

--- ==============================================================================
--- MODULE: Keystroke Capture World
--- DESCRIPTION:
--- Drives the real engine event tap with plain physical events on a controlled
--- clock, and keeps what reached the log manager: rows, modifier credits,
--- shortcuts, focus latencies, clipboard rows and direct log entries.
--- ==============================================================================

local helpers = require("tests.helpers")
local Provenance = require("tests.support.metrics.provenance_fixture")

local M = {}

local OWNERS = {
	"metrics.engine.init", "metrics.engine.journal.log_manager", "metrics.engine.context_tracker",
	"metrics.adapters.kc_bridge", "metrics.adapters.clipboard_telemetry",
	"metrics.engine.system.watchers", "core.process.adapters.lifecycle", "platform.input.keyboard_hook",
	"platform.input.synthetic_input", "diagnostics.adapters.event_provenance",
	"layouts.adapters.input_source_broker", "menu.engine.manifest_reader", "settings.engine.paths",
	"core.ui.engine.dialog_util", "core.logger.engine.logger",
}

local NS_PER_MS = 1000000

--- Copies the fields of the open row, as the real log manager snapshots them.
local function snapshot(state)
	local events = {}
	for index, event in ipairs(state.buffer_events) do events[index] = event end
	local chunks = {}
	for index, chunk in ipairs(state.rich_chunks) do chunks[index] = chunk end
	return { events = events, chunks = chunks, text = state.buffer_text,
		app = state.session_app_name, title = state.session_win_title, layout = state.session_layout,
		role = state.session_field_role, url = state.session_url, pause = state.current_session_pause }
end

--- Records every call the engine makes on the log manager.
local function install_log(world)
	local log = package.loaded["metrics.engine.journal.log_manager"]
	local state = world.state
	log.flush_buffer = function()
		if #state.buffer_events > 0 then world.rows[#world.rows + 1] = snapshot(state) end
		state.buffer_events, state.rich_chunks, state.buffer_text = {}, {}, ""
		state.last_time = 0
		return true
	end
	log.defer_flush_buffer = log.flush_buffer
	log.log_modifier_press = function(code, app) world.presses[#world.presses + 1] = { code, app } end
	log.log_modifier_hold = function(code, app, ms) world.holds[#world.holds + 1] = { code, app, ms } end
	log.log_shortcut = function(key, app) world.shortcuts[#world.shortcuts + 1] = { key, app } end
	log.log_focus_first_key = function(app, ms) world.focus[#world.focus + 1] = { app, ms } end
	log.log_clipboard_event = function(kind, app) world.clipboard[#world.clipboard + 1] = { kind, app } end
	log.append_log = function(entry) world.entries[#world.entries + 1] = entry; return true end
	log.increment_manifest_stat = function(app, name, count)
		world.stats[#world.stats + 1] = { app, name, count }
	end
end

--- Builds an untagged physical event.
local function physical(world, event_type, code, chars, flags)
	local properties = world.hs.eventtap.event.properties
	return {
		getType = function() return event_type end,
		getKeyCode = function() return code end,
		getFlags = function() return flags or {} end,
		getCharacters = function() return chars end,
		getProperty = function(_, property)
			if property == properties.eventSourceUserData then return 0 end
			return world.hs.processInfo.processID
		end,
	}
end

--- Adds the event helpers of a world. Each one returns what the tap answered.
local function install_input(world)
	local types = world.hs.eventtap.event.types
	function world.send(event_type, code, chars, flags)
		return world.dispatch(physical(world, event_type, code, chars, flags))
	end
	function world.key(code, chars, flags) return world.send(types.keyDown, code, chars, flags) end
	function world.type(chars) return world.key(0, chars) end
	function world.modifier(code, flags) return world.send(types.flagsChanged, code, nil, flags) end
	function world.click() return world.send(types.leftMouseDown) end
	function world.right_click() return world.send(types.rightMouseDown) end
	function world.middle_click() return world.send(types.otherMouseDown) end
	function world.scroll() return world.send(types.scrollWheel) end
	--- Moves the clock forward.
	function world.wait(ms) world.now = world.now + ms end
	--- Tokens of the open row, in order.
	function world.tokens()
		local out = {}
		for index, event in ipairs(world.state.buffer_events) do out[index] = event[1] end
		return out
	end
	--- Every token stored: closed rows then the open one.
	function world.stored()
		local out = {}
		for _, row in ipairs(world.rows) do
			for _, event in ipairs(row.events) do out[#out + 1] = event[1] end
		end
		for _, token in ipairs(world.tokens()) do out[#out + 1] = token end
		return out
	end
end

local function build()
	local fixture = Provenance.load_keystats()
	fixture.hs.caffeinate = { watcher = { new = function()
		return { start = function(self) return self end, stop = function(self) return self end }
	end } }
	local world = {
		engine = fixture.keystats, state = fixture.state, hs = fixture.hs, dispatch = fixture.dispatch,
		drain = fixture.drain, synthetic = fixture.synthetic_input, now = 100000, paused = false,
		rows = {}, presses = {}, holds = {}, shortcuts = {}, focus = {}, clipboard = {}, entries = {}, stats = {},
	}
	fixture.hs.timer.absoluteTime = function() return world.now * NS_PER_MS end
	fixture.start({ is_paused = function() return world.paused end })
	world.state.active_app_name = "Editor"
	world.state.active_win_title = "Draft"
	install_log(world)
	install_input(world)
	return world
end

--- Registers one scenario against a fresh running engine.
--- @param name string Scenario name.
--- @param scenario function Receives the world.
function M.it(name, scenario)
	helpers.it(name, function()
		return helpers.with_stub_scope(OWNERS, function() return scenario(build()) end)
	end)
end

return M
