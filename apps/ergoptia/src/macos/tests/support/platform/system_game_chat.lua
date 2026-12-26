--- tests/support/platform/system_game_chat.lua

--- ==============================================================================
--- MODULE: Game Chat Port World
--- DESCRIPTION:
--- The collaborators game chat mode's ports call, each recording what it was
--- asked, over a scheduler whose turns the test runs.
--- ==============================================================================

local M = {}

local World = require("tests.support.platform.focus_world")

local MODULE = "platform.system.game_chat_ports"

--- A scheduler that keeps its callbacks until the test runs them.
local function scheduler(state)
	return {
		after = function(delay, fn)
			state.delays[#state.delays + 1] = delay
			if state.refuse_timers then return nil, false end
			state.turns[#state.turns + 1] = fn
			return "timer " .. #state.turns, true
		end,
		cancel = function(handle) state.cancelled = handle end,
		now_ns = function() return 2500000 end,
	}
end

--- A function that records its arguments under a name and answers one value.
local function recorder(state, name, answer)
	return function(...)
		state.calls[#state.calls + 1] = { name, ... }
		return answer
	end
end

--- The doubles of every module the ports load at their first use.
local function collaborators(state)
	local banner = { show = recorder(state, "badge.show"), close = recorder(state, "badge.close") }
	local vision = { capture_region = recorder(state, "capture_region"), match = recorder(state, "match"),
		capture_window = recorder(state, "capture_window") }
	return {
		["core.events.timer_scheduler"] = scheduler(state),
		["core.fs.adapters.file_system"] = {
			read = function(path) return state.files[path] end,
			write = function(path, bytes) state.files[path] = bytes; return state.write_answer end,
			remove_exact = recorder(state, "remove"),
		},
		["core.fs.engine.paths"] = { shared = function(path) return "/shared/" .. path end },
		["core.i18n.engine.i18n"] = { get = function(key) return "text of " .. key end },
		["core.timing.engine.timings"] = World.real_timings(),
		["core.ui.engine.notifications"] = { notify = function(...)
			state.calls[#state.calls + 1] = { "notify", ... }
			if state.notify_raises then World.raises() end
		end },
		["diagnostics.adapters.progress_banner"] = { new = function() state.badges = state.badges + 1; return banner end },
		["hotstrings.adapters.front_application"] = { watch = function(fn) state.on_front = fn; return "watch" end },
		["layouts.adapters.keyboard_source_probe"] = { current_source_id = function() return "com.example.layout" end,
			enabled_layouts = function() return state.layouts, "probe refused" end },
		["layouts.engine.input_sources"] = { set_input_source_async = function(name, id, on_done)
			state.calls[#state.calls + 1] = { "select", name, id }
			state.selected = on_done
			return state.select_answer
		end },
		["layouts.engine.registry.emulation"] = { code_of = function() end, keycode_of = function() end },
		["menu.engine.manifest_reader"] = { default_for = function() end },
		["platform.focus.window_info"] = { frontmost_application = function() return state.front end },
		["platform.system.game_chat_native"] = { front_window_frame = function() return state.frame end,
			front_window_id = function() return state.window end },
		["platform.system.vision.session"] = { service = function() return vision end },
		["settings.engine.migration.outdated"] = { report = recorder(state, "outdated") },
		["settings.engine.paths"] = { get_config_dir = function() return state.config_dir end,
			ensure_dir = function(path) state.ensured = path; return state.ensure_answer end },
		["shortcuts.engine.actions.ocr_capture"] = { select_region = recorder(state, "select_region") },
	}
end

--- Runs body over the ports module and the state its collaborators share.
--- @param body function (ports_module, state, reported, native)
function M.with_ports(body)
	local state = { calls = {}, delays = {}, turns = {}, files = {}, badges = 0, config_dir = "/config",
		write_answer = true, select_answer = true }
	--- Runs the callbacks scheduled so far.
	function state.run_turns()
		local due = state.turns
		state.turns = {}
		for _, fn in ipairs(due) do fn() end
	end
	--- Takes the calls recorded so far.
	function state.taken()
		local calls = state.calls
		state.calls = {}
		return calls
	end
	World.with_adapter(MODULE, { modules = collaborators(state) }, function(module, reported, native)
		body(module, state, reported, native)
	end)
end

return M
